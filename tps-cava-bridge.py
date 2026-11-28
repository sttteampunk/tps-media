#!/usr/bin/env python3
import array
import collections
import ctypes
import json
import math
import os
import shutil
import signal
import statistics
import subprocess
import sys
import tempfile
import threading
import time

PR_SET_PDEATHSIG = 1
SAMPLE_RATE = 44100
CHUNK_FRAMES = 1024
CHUNK_BYTES = CHUNK_FRAMES * 4  # s16le stereo
ENV_FPS = SAMPLE_RATE / CHUNK_FRAMES  # ~43.066 Hz
LAG_MIN = int(round(ENV_FPS * 60.0 / 165.0))  # 165 BPM
LAG_MAX = int(round(ENV_FPS * 60.0 / 75.0))   # 75 BPM


def set_pdeathsig():
    try:
        ctypes.CDLL("libc.so.6").prctl(PR_SET_PDEATHSIG, signal.SIGTERM)
    except Exception:
        pass


def write_all(fd, data):
    view = memoryview(data)
    while view:
        written = os.write(fd, view)
        if written <= 0:
            raise OSError("short write to fifo")
        view = view[written:]


def pw_dump():
    try:
        out = subprocess.check_output(
            ["pw-dump"], stderr=subprocess.DEVNULL, text=True, timeout=2
        )
        return json.loads(out)
    except Exception:
        return []


def channel_rank(port_obj):
    props = (port_obj.get("info") or {}).get("props") or {}
    ch = str(props.get("audio.channel") or "").upper()
    if ch in ("FL", "FRONT_LEFT", "MONO"):
        return (0, int(props.get("port.id") or 0))
    if ch in ("FR", "FRONT_RIGHT"):
        return (1, int(props.get("port.id") or 0))
    return (2, int(props.get("port.id") or 0))


def link_streams(capture_name, target_ids):
    objs = pw_dump()
    if not objs:
        return False

    capture_node_id = None
    for o in objs:
        if o.get("type") != "PipeWire:Interface:Node":
            continue
        props = (o.get("info") or {}).get("props") or {}
        if props.get("node.name") == capture_name:
            capture_node_id = o.get("id")
            break

    if capture_node_id is None:
        return False

    in_ports = []
    out_by_node = {}
    for o in objs:
        if o.get("type") != "PipeWire:Interface:Port":
            continue
        info = o.get("info") or {}
        props = info.get("props") or {}
        nid = props.get("node.id")
        direction = info.get("direction")
        if nid == capture_node_id and direction == "input":
            in_ports.append(o)
        elif nid in target_ids and direction == "output":
            out_by_node.setdefault(nid, []).append(o)

    if not in_ports or not out_by_node:
        return False

    in_ports.sort(key=channel_rank)
    linked = 0
    for nid, outs in out_by_node.items():
        outs.sort(key=channel_rank)
        if len(outs) == 1 and len(in_ports) >= 2:
            pairs = [(outs[0], in_ports[0]), (outs[0], in_ports[1])]
        else:
            pairs = list(zip(outs, in_ports))
        for src, dst in pairs:
            res = subprocess.run(
                ["pw-link", str(src["id"]), str(dst["id"])],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
            if res.returncode == 0:
                linked += 1

    return linked > 0


class BpmEstimator:
    def __init__(self):
        self.lock = threading.Lock()
        self.onsets = collections.deque(maxlen=344)  # ~8.0s window
        self.energies = collections.deque(maxlen=43)  # ~1.0s loudness gate
        self.history = collections.deque(maxlen=5)
        self.prev_energy = 0.0
        self.lp = 0.0
        self.frame_count = 0
        self.silent_ticks = 0
        self.last_emitted = -1.0

    def reset(self):
        with self.lock:
            self.onsets.clear()
            self.energies.clear()
            self.history.clear()
            self.prev_energy = 0.0
            self.lp = 0.0
            self.frame_count = 0
            self.silent_ticks = 0
            self._emit(0.0)

    def _emit(self, bpm):
        rounded = round(bpm, 1)
        if abs(rounded - self.last_emitted) >= 0.4 or (rounded == 0.0 and self.last_emitted != 0.0):
            self.last_emitted = rounded
            try:
                sys.stderr.write(f"BPM:{rounded:.1f}\n")
                sys.stderr.flush()
            except Exception:
                pass

    def feed(self, chunk):
        n = len(chunk) - (len(chunk) % 4)
        if n < 8:
            return
        samples = array.array("h")
        samples.frombytes(chunk[:n])

        # Low-pass + strided mono energy to emphasize kick/snare transients cheaply.
        lp = self.lp
        acc = 0.0
        count = 0
        for i in range(0, len(samples) - 1, 8):
            mono = (samples[i] + samples[i + 1]) * (0.5 / 32768.0)
            lp += 0.22 * (mono - lp)
            acc += lp * lp
            count += 1

        if count == 0:
            return
        energy = math.sqrt(acc / count)

        with self.lock:
            self.lp = lp
            flux = energy - self.prev_energy
            self.prev_energy = energy
            self.onsets.append(flux if flux > 0.0 else 0.0)
            self.energies.append(energy)
            self.frame_count += 1

            if self.frame_count % 35 == 0:  # ~0.81s update cadence
                self._estimate_locked()

    def _estimate_locked(self):
        if len(self.energies) < 20:
            return
        if (sum(self.energies) / len(self.energies)) < 0.008:
            self.silent_ticks += 1
            if self.silent_ticks >= 8 and self.last_emitted > 0.0:
                self.onsets.clear()
                self.history.clear()
                self._emit(0.0)
            return
        self.silent_ticks = 0

        n = len(self.onsets)
        if n < 172:  # ~4s lock-in window
            return

        vals = list(self.onsets)
        mean = sum(vals) / n
        if mean <= 1e-6:
            return
        centered = [v - mean for v in vals]

        ac0 = sum(x * x for x in centered)
        if ac0 <= 1e-9:
            return

        def autocorr(lag):
            limit = n - lag
            if limit <= 0:
                return 0.0
            return sum(centered[i] * centered[i + lag] for i in range(limit)) / ac0

        scores = {}
        best_lag = 0
        best_score = -1.0
        for lag in range(LAG_MIN, LAG_MAX + 1):
            r1 = autocorr(lag)
            r2 = autocorr(lag * 2) if (lag * 2) < n else 0.0
            score = r1 + 0.35 * r2
            scores[lag] = score
            if score > best_score:
                best_score = score
                best_lag = lag

        if best_score < 0.14 or best_lag <= 0:
            return

        # Parabolic refinement around peak lag for sub-frame precision.
        refined = float(best_lag)
        if (best_lag - 1) in scores and (best_lag + 1) in scores:
            y0 = scores[best_lag - 1]
            y1 = scores[best_lag]
            y2 = scores[best_lag + 1]
            denom = y0 - 2.0 * y1 + y2
            if abs(denom) > 1e-9:
                delta = max(-0.5, min(0.5, 0.5 * (y0 - y2) / denom))
                refined = best_lag + delta

        bpm = (ENV_FPS * 60.0) / refined
        if 75.0 <= bpm <= 165.0:
            self.history.append(bpm)
            if len(self.history) >= 2:
                self._emit(statistics.median(self.history))


def main():
    args = sys.argv[1:]
    enable_bpm = False
    if args and args[0] == "--bpm":
        enable_bpm = True
        args = args[1:]

    if len(args) < 2:
        sys.exit(1)

    set_pdeathsig()
    template_path = args[0]
    target_ids = set()
    for arg in args[1:]:
        try:
            target_ids.add(int(arg))
        except ValueError:
            pass

    if not target_ids:
        sys.exit(0)

    tmp_dir = tempfile.mkdtemp(prefix="tps-cava-")
    fifo_path = os.path.join(tmp_dir, "audio.fifo")
    conf_path = os.path.join(tmp_dir, "cava.conf")
    capture_name = f"tps-cava-{os.getpid()}"

    procs = []
    keeper_fd = None
    fifo_wfd = None
    stop_event = threading.Event()
    cleaned_up = False

    def cleanup():
        nonlocal cleaned_up, keeper_fd, fifo_wfd
        if cleaned_up:
            return
        cleaned_up = True
        signal.signal(signal.SIGTERM, signal.SIG_IGN)
        signal.signal(signal.SIGINT, signal.SIG_IGN)
        stop_event.set()
        for p in procs:
            try:
                p.terminate()
            except Exception:
                pass
        for p in procs:
            try:
                p.wait(timeout=0.5)
            except Exception:
                try:
                    p.kill()
                except Exception:
                    pass
        for fd in (fifo_wfd, keeper_fd):
            if fd is not None:
                try:
                    os.close(fd)
                except Exception:
                    pass
        fifo_wfd = None
        keeper_fd = None
        shutil.rmtree(tmp_dir, ignore_errors=True)

    def handle_signal(_signum, _frame):
        stop_event.set()
        raise SystemExit(0)

    signal.signal(signal.SIGTERM, handle_signal)
    signal.signal(signal.SIGINT, handle_signal)

    try:
        os.mkfifo(fifo_path)
        with open(template_path, "r", encoding="utf-8") as f:
            conf_text = f.read().replace("__FIFO_PATH__", fifo_path)
        with open(conf_path, "w", encoding="utf-8") as f:
            f.write(conf_text)

        keeper_fd = os.open(fifo_path, os.O_RDWR | os.O_NONBLOCK)

        cava_proc = subprocess.Popen(
            ["cava", "-p", conf_path],
            stdin=subprocess.DEVNULL,
            stdout=None,
            stderr=subprocess.DEVNULL,
            preexec_fn=set_pdeathsig,
        )
        procs.append(cava_proc)

        pw_cmd = [
            "pw-record",
            "--raw",
            "--format=s16",
            f"--rate={SAMPLE_RATE}",
            "--channels=2",
            "-P",
            f"{{ node.name={capture_name} node.autoconnect=false }}",
            "-",
        ]

        if enable_bpm:
            fifo_wfd = os.open(fifo_path, os.O_WRONLY)
            pw_proc = subprocess.Popen(
                pw_cmd,
                stdin=subprocess.DEVNULL,
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                preexec_fn=set_pdeathsig,
            )
            procs.append(pw_proc)
            estimator = BpmEstimator()

            def stdin_loop():
                try:
                    for line in sys.stdin:
                        if stop_event.is_set():
                            break
                        if line.strip().lower() == "reset":
                            estimator.reset()
                except Exception:
                    pass

            def tee_loop():
                try:
                    while not stop_event.is_set():
                        chunk = pw_proc.stdout.read(CHUNK_BYTES)
                        if not chunk:
                            break
                        write_all(fifo_wfd, chunk)
                        estimator.feed(chunk)
                except (BrokenPipeError, OSError):
                    pass

            threading.Thread(target=stdin_loop, daemon=True).start()
            threading.Thread(target=tee_loop, daemon=True).start()
        else:
            wfd = os.open(fifo_path, os.O_WRONLY)
            pw_proc = subprocess.Popen(
                pw_cmd,
                stdin=subprocess.DEVNULL,
                stdout=wfd,
                stderr=subprocess.DEVNULL,
                preexec_fn=set_pdeathsig,
            )
            os.close(wfd)
            procs.append(pw_proc)

        linked = False
        for _ in range(30):
            if pw_proc.poll() is not None or cava_proc.poll() is not None:
                break
            if link_streams(capture_name, target_ids):
                linked = True
                break
            time.sleep(0.08)

        time.sleep(0.15)
        os.close(keeper_fd)
        keeper_fd = None

        if not linked:
            sys.stderr.write("[tps-cava-bridge] failed to link PipeWire streams\n")
            sys.stderr.flush()
            sys.exit(1)

        while pw_proc.poll() is None and cava_proc.poll() is None:
            time.sleep(0.25)

        if not stop_event.is_set():
            sys.exit(1)
    except FileNotFoundError as exc:
        sys.stderr.write(f"[tps-cava-bridge] missing dependency: {exc}\n")
        sys.stderr.flush()
        sys.exit(1)
    finally:
        cleanup()


if __name__ == "__main__":
    main()
