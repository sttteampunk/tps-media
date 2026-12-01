#!/usr/bin/env python3
import atexit
from concurrent.futures import ThreadPoolExecutor
import ctypes
import http.client
import ipaddress
import json
import os
import pathlib
import secrets
import shutil
import signal
import socket
import ssl
import struct
import sys
import tempfile
import threading
import time
import urllib.parse

import gi

gi.require_version("Gio", "2.0")
gi.require_version("GLib", "2.0")
from gi.repository import Gio, GLib

PR_SET_PDEATHSIG = 1
MPRIS_PATH = "/org/mpris/MediaPlayer2"
IFACE_ROOT = "org.mpris.MediaPlayer2"
IFACE_PLAYER = "org.mpris.MediaPlayer2.Player"

ART_MAX_URL_LEN = 2048
ART_MAX_BYTES = 2 * 1024 * 1024
ART_TOTAL_TIMEOUT_SEC = 4.0
ART_MAX_REDIRECTS = 3
ART_MAX_CACHE_ENTRIES = 32
ART_CHUNK_SIZE = 16384

ALLOWED_IMAGE_TYPES = frozenset({
    "image/jpeg",
    "image/jpg",
    "image/png",
    "image/webp",
    "image/gif",
    "image/avif",
})

BLOCKED_V4_NETS = (
    ipaddress.ip_network("0.0.0.0/8"),
    ipaddress.ip_network("10.0.0.0/8"),
    ipaddress.ip_network("100.64.0.0/10"),      # CGNAT
    ipaddress.ip_network("127.0.0.0/8"),        # Loopback
    ipaddress.ip_network("169.254.0.0/16"),     # Link-local / metadata
    ipaddress.ip_network("172.16.0.0/12"),      # Private
    ipaddress.ip_network("192.0.0.0/24"),       # IETF protocol assignments
    ipaddress.ip_network("192.0.2.0/24"),       # TEST-NET-1
    ipaddress.ip_network("192.168.0.0/16"),     # Private
    ipaddress.ip_network("198.18.0.0/15"),      # Benchmarking
    ipaddress.ip_network("198.51.100.0/24"),    # TEST-NET-2
    ipaddress.ip_network("203.0.113.0/24"),     # TEST-NET-3
    ipaddress.ip_network("224.0.0.0/4"),        # Multicast
    ipaddress.ip_network("240.0.0.0/4"),        # Reserved / broadcast
)

BLOCKED_V6_NETS = (
    ipaddress.ip_network("::/128"),             # Unspecified
    ipaddress.ip_network("::1/128"),            # Loopback
    ipaddress.ip_network("::ffff:0:0/96"),      # IPv4-mapped
    ipaddress.ip_network("64:ff9b::/96"),       # NAT64
    ipaddress.ip_network("64:ff9b:1::/48"),     # Local-use NAT64
    ipaddress.ip_network("100::/64"),           # Discard-only
    ipaddress.ip_network("2001::/32"),          # Teredo
    ipaddress.ip_network("2001:db8::/32"),      # Documentation
    ipaddress.ip_network("2002::/16"),          # 6to4
    ipaddress.ip_network("fc00::/7"),           # Unique local
    ipaddress.ip_network("fe80::/10"),          # Link-local
    ipaddress.ip_network("ff00::/8"),           # Multicast
)

# Shuffle is intentionally omitted so Quickshell marks shuffleSupported=false
# on browser tabs while keeping LoopStatus (Repeat) active.
MPRIS_XML = """
<node>
  <interface name="org.mpris.MediaPlayer2">
    <method name="Raise"/>
    <method name="Quit"/>
    <property name="CanQuit" type="b" access="read"/>
    <property name="CanRaise" type="b" access="read"/>
    <property name="HasTrackList" type="b" access="read"/>
    <property name="Identity" type="s" access="read"/>
    <property name="DesktopEntry" type="s" access="read"/>
    <property name="SupportedUriSchemes" type="as" access="read"/>
    <property name="SupportedMimeTypes" type="as" access="read"/>
  </interface>
  <interface name="org.mpris.MediaPlayer2.Player">
    <method name="Next"/>
    <method name="Previous"/>
    <method name="Pause"/>
    <method name="PlayPause"/>
    <method name="Stop"/>
    <method name="Play"/>
    <method name="Seek">
      <arg name="Offset" type="x" direction="in"/>
    </method>
    <method name="SetPosition">
      <arg name="TrackId" type="o" direction="in"/>
      <arg name="Position" type="x" direction="in"/>
    </method>
    <method name="OpenUri">
      <arg name="Uri" type="s" direction="in"/>
    </method>
    <signal name="Seeked">
      <arg name="Position" type="x"/>
    </signal>
    <property name="PlaybackStatus" type="s" access="read"/>
    <property name="LoopStatus" type="s" access="readwrite"/>
    <property name="Rate" type="d" access="readwrite"/>
    <property name="Metadata" type="a{sv}" access="read"/>
    <property name="Volume" type="d" access="readwrite"/>
    <property name="Position" type="x" access="read"/>
    <property name="MinimumRate" type="d" access="read"/>
    <property name="MaximumRate" type="d" access="read"/>
    <property name="CanGoNext" type="b" access="read"/>
    <property name="CanGoPrevious" type="b" access="read"/>
    <property name="CanPlay" type="b" access="read"/>
    <property name="CanPause" type="b" access="read"/>
    <property name="CanSeek" type="b" access="read"/>
    <property name="CanControl" type="b" access="read"/>
  </interface>
</node>
"""

NODE_INFO = Gio.DBusNodeInfo.new_for_xml(MPRIS_XML)
ROOT_IFACE_INFO = NODE_INFO.interfaces[0]
PLAYER_IFACE_INFO = NODE_INFO.interfaces[1]

WRITE_LOCK = threading.Lock()


def log_err(msg):
    try:
        sys.stderr.write(f"[tps-zen-host] {msg}\n")
        sys.stderr.flush()
    except Exception:
        pass


def set_pdeathsig():
    try:
        ctypes.CDLL("libc.so.6").prctl(PR_SET_PDEATHSIG, signal.SIGTERM)
    except Exception:
        pass


def send_native_message(payload):
    raw = json.dumps(payload, separators=(",", ":")).encode("utf-8")
    header = struct.pack("=I", len(raw))
    with WRITE_LOCK:
        try:
            sys.stdout.buffer.write(header)
            sys.stdout.buffer.write(raw)
            sys.stdout.buffer.flush()
        except Exception:
            pass


def _is_public_ip(ip_obj):
    if isinstance(ip_obj, ipaddress.IPv6Address):
        if ip_obj.ipv4_mapped is not None or ip_obj.sixtofour is not None or ip_obj.teredo is not None:
            return False
        if any(ip_obj in net for net in BLOCKED_V6_NETS):
            return False
    else:
        if any(ip_obj in net for net in BLOCKED_V4_NETS):
            return False
    return (
        ip_obj.is_global
        and not ip_obj.is_private
        and not ip_obj.is_loopback
        and not ip_obj.is_link_local
        and not ip_obj.is_multicast
        and not ip_obj.is_reserved
        and not ip_obj.is_unspecified
    )


def _validate_and_parse_https_url(raw_url):
    if not isinstance(raw_url, str):
        raise ValueError("non-string url")
    url = raw_url.strip()
    if not url or len(url) > ART_MAX_URL_LEN:
        raise ValueError("empty or overly long url")
    if any(ord(ch) <= 0x20 or ord(ch) == 0x7F for ch in url):
        raise ValueError("control or whitespace char in url")

    parsed = urllib.parse.urlsplit(url)
    if parsed.scheme.lower() != "https":
        raise ValueError("non-https scheme")
    if parsed.username is not None or parsed.password is not None or "@" in parsed.netloc:
        raise ValueError("userinfo disallowed")
    if parsed.port not in (None, 443):
        raise ValueError("non-443 port disallowed")

    raw_host = (parsed.hostname or "").strip()
    if not raw_host or "%" in raw_host:
        raise ValueError("invalid host")

    host_norm = raw_host.rstrip(".").lower()
    if (
        not host_norm
        or host_norm == "localhost"
        or host_norm.endswith((".localhost", ".local", ".internal", ".home.arpa"))
    ):
        raise ValueError("blocked local hostname")

    target = parsed.path or "/"
    if not target.startswith("/"):
        target = "/" + target
    if parsed.query:
        target = f"{target}?{parsed.query}"

    return raw_host, target


def _resolve_public_ips(raw_host):
    try:
        ip_literal = ipaddress.ip_address(raw_host)
    except ValueError:
        ip_literal = None

    if ip_literal is not None:
        if not _is_public_ip(ip_literal):
            raise ValueError(f"blocked ip literal: {ip_literal}")
        fam = socket.AF_INET6 if isinstance(ip_literal, ipaddress.IPv6Address) else socket.AF_INET
        return raw_host, [(fam, str(ip_literal))]

    ascii_host = raw_host.encode("idna").decode("ascii")
    infos = socket.getaddrinfo(ascii_host, 443, socket.AF_UNSPEC, socket.SOCK_STREAM)
    if not infos:
        raise ValueError("dns returned no addresses")

    resolved = []
    seen = set()
    for family, _socktype, _proto, _canon, sockaddr in infos:
        if family not in (socket.AF_INET, socket.AF_INET6):
            continue
        addr_str = sockaddr[0]
        if "%" in addr_str:
            raise ValueError("scoped ipv6 address disallowed")
        ip_obj = ipaddress.ip_address(addr_str)
        if not _is_public_ip(ip_obj):
            raise ValueError(f"resolved to non-public ip: {ip_obj}")
        key = (family, str(ip_obj))
        if key not in seen:
            seen.add(key)
            resolved.append(key)

    if not resolved:
        raise ValueError("no usable public addresses")
    return ascii_host, resolved


def _detect_image_ext(data, content_type):
    ct = (content_type or "").split(";", 1)[0].strip().lower()
    if ct not in ALLOWED_IMAGE_TYPES:
        return None
    if len(data) < 12:
        return None
    if data[:3] == b"\xff\xd8\xff":
        return ".jpg"
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        return ".png"
    if data[:6] in (b"GIF87a", b"GIF89a"):
        return ".gif"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return ".webp"
    if data[4:8] == b"ftyp" and any(
        brand in data[8:32] for brand in (b"avif", b"avis", b"mif1", b"msf1")
    ):
        return ".avif"
    return None


class PinnedHTTPSConnection(http.client.HTTPSConnection):
    """HTTPS connection pinned directly to a pre-validated IP to prevent DNS rebinding."""

    def __init__(self, pinned_ip, family, server_hostname, timeout, context):
        super().__init__(host=server_hostname, port=443, timeout=timeout, context=context)
        self._pinned_ip = pinned_ip
        self._family = family
        self._server_hostname = server_hostname

    def connect(self):
        sock = socket.socket(self._family, socket.SOCK_STREAM)
        try:
            sock.settimeout(self.timeout)
            if self._family == socket.AF_INET6:
                sock.connect((self._pinned_ip, 443, 0, 0))
            else:
                sock.connect((self._pinned_ip, 443))
            self.sock = self._context.wrap_socket(sock, server_hostname=self._server_hostname)
        except Exception:
            try:
                sock.close()
            except Exception:
                pass
            raise


class SafeArtworkCache:
    def __init__(self):
        self._lock = threading.Lock()
        self._closed = False
        self._cache = {}      # raw_url -> (filename, file_uri)
        self._in_flight = {}  # raw_url -> list[callable]
        self._ssl_ctx = ssl.create_default_context()
        self._executor = ThreadPoolExecutor(max_workers=2, thread_name_prefix="tps-art")

        base_dir = os.environ.get("XDG_RUNTIME_DIR")
        if not base_dir or not os.path.isdir(base_dir) or not os.access(base_dir, os.W_OK | os.X_OK):
            base_dir = tempfile.gettempdir()

        self._cache_dir = tempfile.mkdtemp(prefix="tps-zen-art-", dir=base_dir)
        os.chmod(self._cache_dir, 0o700)
        self._dir_fd = os.open(self._cache_dir, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
        atexit.register(self.cleanup)

    def get_cached(self, raw_url):
        with self._lock:
            entry = self._cache.get(raw_url)
            if entry is None:
                return None
            # Refresh LRU order
            del self._cache[raw_url]
            self._cache[raw_url] = entry
            return entry[1]

    def fetch_async(self, raw_url, callback):
        with self._lock:
            if self._closed:
                return
            cached = self._cache.get(raw_url)
            if cached is not None:
                uri = cached[1]
                GLib.idle_add(callback, uri)
                return
            waiters = self._in_flight.get(raw_url)
            if waiters is not None:
                waiters.append(callback)
                return
            self._in_flight[raw_url] = [callback]

        self._executor.submit(self._worker_fetch, raw_url)

    def _worker_fetch(self, raw_url):
        file_uri = ""
        try:
            fetched = self._fetch_image_bytes(raw_url)
            if fetched is not None:
                data, ext = fetched
                file_uri = self._store_file(raw_url, data, ext)
        except Exception as exc:
            log_err(f"blocked/failed artwork fetch: {exc}")

        with self._lock:
            waiters = self._in_flight.pop(raw_url, [])
            closed = self._closed

        if not closed:
            for cb in waiters:
                GLib.idle_add(cb, file_uri)

    def _fetch_image_bytes(self, initial_url):
        deadline = time.monotonic() + ART_TOTAL_TIMEOUT_SEC
        current_url = initial_url

        for _hop in range(ART_MAX_REDIRECTS + 1):
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise TimeoutError("artwork fetch timed out")

            raw_host, target = _validate_and_parse_https_url(current_url)
            ascii_host, addresses = _resolve_public_ips(raw_host)

            last_exc = None
            conn = None
            resp = None
            for family, pinned_ip in addresses:
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    raise TimeoutError("artwork fetch timed out")
                candidate = PinnedHTTPSConnection(
                    pinned_ip=pinned_ip,
                    family=family,
                    server_hostname=ascii_host,
                    timeout=remaining,
                    context=self._ssl_ctx,
                )
                try:
                    candidate.request(
                        "GET",
                        target,
                        headers={
                            "Host": ascii_host,
                            "User-Agent": "tps-media-art/1.0",
                            "Accept": "image/avif,image/webp,image/png,image/jpeg,image/gif",
                            "Accept-Encoding": "identity",
                            "Connection": "close",
                        },
                    )
                    resp = candidate.getresponse()
                    conn = candidate
                    break
                except Exception as exc:
                    last_exc = exc
                    try:
                        candidate.close()
                    except Exception:
                        pass

            if conn is None or resp is None:
                raise last_exc or OSError("could not connect to artwork host")

            try:
                status = resp.status
                if status in (301, 302, 303, 307, 308):
                    location = resp.getheader("Location")
                    if not location:
                        return None
                    current_url = urllib.parse.urljoin(current_url, location.strip())
                    continue

                if status != 200:
                    return None

                content_encoding = (resp.getheader("Content-Encoding") or "").strip().lower()
                if content_encoding not in ("", "identity"):
                    return None

                content_type = resp.getheader("Content-Type") or ""
                if content_type.split(";", 1)[0].strip().lower() not in ALLOWED_IMAGE_TYPES:
                    return None

                content_length = resp.getheader("Content-Length")
                if content_length is not None:
                    try:
                        if int(content_length) > ART_MAX_BYTES:
                            return None
                    except ValueError:
                        return None

                buf = bytearray()
                while True:
                    remaining = deadline - time.monotonic()
                    if remaining <= 0:
                        raise TimeoutError("artwork body read timed out")
                    if conn.sock is not None:
                        conn.sock.settimeout(remaining)
                    chunk = resp.read(ART_CHUNK_SIZE)
                    if not chunk:
                        break
                    buf.extend(chunk)
                    if len(buf) > ART_MAX_BYTES:
                        return None

                data = bytes(buf)
                ext = _detect_image_ext(data, content_type)
                if ext is None:
                    return None
                return data, ext
            finally:
                try:
                    conn.close()
                except Exception:
                    pass

        return None

    def _store_file(self, raw_url, data, ext):
        filename = f"{secrets.token_hex(12)}{ext}"
        with self._lock:
            if self._closed or self._dir_fd is None:
                return ""
            fd = os.open(
                filename,
                os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW,
                0o600,
                dir_fd=self._dir_fd,
            )
            try:
                with os.fdopen(fd, "wb") as f:
                    f.write(data)
            except Exception:
                try:
                    os.unlink(filename, dir_fd=self._dir_fd)
                except OSError:
                    pass
                raise

            file_uri = pathlib.Path(os.path.join(self._cache_dir, filename)).as_uri()
            old = self._cache.pop(raw_url, None)
            if old is not None:
                try:
                    os.unlink(old[0], dir_fd=self._dir_fd)
                except OSError:
                    pass

            self._cache[raw_url] = (filename, file_uri)
            while len(self._cache) > ART_MAX_CACHE_ENTRIES:
                _evicted_url, (evicted_name, _evicted_uri) = next(iter(self._cache.items()))
                del self._cache[_evicted_url]
                try:
                    os.unlink(evicted_name, dir_fd=self._dir_fd)
                except OSError:
                    pass
            return file_uri

    def cleanup(self):
        with self._lock:
            if self._closed:
                return
            self._closed = True
            self._in_flight.clear()
            self._cache.clear()
            dir_fd = self._dir_fd
            self._dir_fd = None
            cache_dir = self._cache_dir

        try:
            self._executor.shutdown(wait=False, cancel_futures=True)
        except Exception:
            pass
        if dir_fd is not None:
            try:
                os.close(dir_fd)
            except OSError:
                pass
        if cache_dir:
            shutil.rmtree(cache_dir, ignore_errors=True)


class TabMprisPlayer:
    def __init__(self, bus_address, tab_id, initial_state, art_cache):
        self.tab_id = int(tab_id)
        self.bus_name = f"org.mpris.MediaPlayer2.tps_zen.tab_{self.tab_id}"
        self.track_seq = 1
        self.track_path = f"/dev/sttteampunk/tps_zen/tab_{self.tab_id}/track_{self.track_seq}"
        self.art_cache = art_cache
        self._closed = False
        self.conn = None

        self.identity = "Zen"
        self.playback_status = "Paused"
        self.loop_status = "None"
        self.rate = 1.0
        self.volume = 1.0
        self.position_sec = 0.0
        self.position_ts = time.monotonic()
        self.length_sec = 0.0
        self.title = ""
        self.artist = ""
        self.album = ""
        self.raw_art_url = ""
        self.art_url = ""
        self.art_generation = 0
        self.can_go_next = False
        self.can_go_previous = False
        self.can_seek = True

        self._apply_fields(initial_state, emit=False)

        self.conn = Gio.DBusConnection.new_for_address_sync(
            bus_address,
            Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT
            | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION,
            None,
            None,
        )
        self.reg_ids = [
            self.conn.register_object(
                MPRIS_PATH,
                ROOT_IFACE_INFO,
                self._on_method_call,
                self._on_get_property,
                self._on_set_property,
            ),
            self.conn.register_object(
                MPRIS_PATH,
                PLAYER_IFACE_INFO,
                self._on_method_call,
                self._on_get_property,
                self._on_set_property,
            ),
        ]
        self.owner_id = Gio.bus_own_name_on_connection(
            self.conn,
            self.bus_name,
            Gio.BusNameOwnerFlags.NONE,
            None,
            None,
        )

    def _current_position_sec(self):
        pos = self.position_sec
        if self.playback_status == "Playing":
            pos += (time.monotonic() - self.position_ts) * self.rate
        if self.length_sec > 0.0:
            pos = min(pos, self.length_sec)
        return max(0.0, pos)

    def _current_position_us(self):
        return int(self._current_position_sec() * 1_000_000)

    def _build_metadata_dict(self):
        meta = {
            "mpris:trackid": GLib.Variant("o", self.track_path),
            "xesam:title": GLib.Variant("s", self.title),
            "xesam:artist": GLib.Variant("as", [self.artist] if self.artist else []),
        }
        if self.length_sec > 0.0:
            meta["mpris:length"] = GLib.Variant("x", int(self.length_sec * 1_000_000))
        if self.album:
            meta["xesam:album"] = GLib.Variant("s", self.album)
        if self.art_url:
            meta["mpris:artUrl"] = GLib.Variant("s", self.art_url)
        return meta

    def _emit_changed(self, iface, changed):
        if not changed or self.conn is None or self.conn.is_closed():
            return
        try:
            self.conn.emit_signal(
                None,
                MPRIS_PATH,
                "org.freedesktop.DBus.Properties",
                "PropertiesChanged",
                GLib.Variant("(sa{sv}as)", (iface, changed, [])),
            )
        except Exception:
            pass

    def _emit_seeked(self, pos_us):
        if self.conn is None or self.conn.is_closed():
            return
        try:
            self.conn.emit_signal(
                None,
                MPRIS_PATH,
                IFACE_PLAYER,
                "Seeked",
                GLib.Variant("(x)", (int(max(0, pos_us)),)),
            )
        except Exception:
            pass

    def _on_art_ready(self, generation, file_uri):
        if self._closed or generation != self.art_generation:
            return False
        if file_uri and file_uri != self.art_url:
            self.art_url = file_uri
            self._emit_changed(
                IFACE_PLAYER,
                {"Metadata": GLib.Variant("a{sv}", self._build_metadata_dict())},
            )
        return False

    def _apply_fields(self, data, emit=True):
        root_changed = {}
        player_changed = {}

        new_identity = str(data.get("siteName") or "Zen").strip() or "Zen"
        if new_identity != self.identity:
            self.identity = new_identity
            root_changed["Identity"] = GLib.Variant("s", self.identity)

        playing = bool(data.get("playing", False))
        new_status = "Playing" if playing else "Paused"
        if new_status != self.playback_status:
            self.position_sec = self._current_position_sec()
            self.position_ts = time.monotonic()
            self.playback_status = new_status
            player_changed["PlaybackStatus"] = GLib.Variant("s", self.playback_status)

        new_loop = "Track" if bool(data.get("loop", False)) else "None"
        if new_loop != self.loop_status:
            self.loop_status = new_loop
            player_changed["LoopStatus"] = GLib.Variant("s", self.loop_status)

        raw_rate = float(data.get("rate") or 1.0)
        if raw_rate <= 0.0:
            raw_rate = 1.0
        if abs(raw_rate - self.rate) > 1e-3:
            self.position_sec = self._current_position_sec()
            self.position_ts = time.monotonic()
            self.rate = raw_rate
            player_changed["Rate"] = GLib.Variant("d", self.rate)

        new_vol = max(0.0, min(1.0, float(data.get("volume", self.volume))))
        if abs(new_vol - self.volume) > 0.005:
            self.volume = new_vol
            player_changed["Volume"] = GLib.Variant("d", self.volume)

        new_title = str(data.get("title") or "").strip()
        new_artist = str(data.get("artist") or "").strip()
        new_album = str(data.get("album") or "").strip()
        new_raw_art = str(data.get("artUrl") or "").strip()
        new_len = max(0.0, float(data.get("duration") or 0.0))

        art_changed = False
        if new_raw_art != self.raw_art_url:
            self.raw_art_url = new_raw_art
            self.art_generation += 1
            gen = self.art_generation
            if not new_raw_art:
                if self.art_url:
                    self.art_url = ""
                    art_changed = True
            else:
                cached_uri = self.art_cache.get_cached(new_raw_art)
                if cached_uri is not None:
                    if cached_uri != self.art_url:
                        self.art_url = cached_uri
                        art_changed = True
                else:
                    if self.art_url:
                        self.art_url = ""
                        art_changed = True
                    self.art_cache.fetch_async(
                        new_raw_art,
                        lambda uri, g=gen: self._on_art_ready(g, uri),
                    )

        track_changed = emit and (new_title != self.title or new_artist != self.artist)
        meta_dirty = (
            new_title != self.title
            or new_artist != self.artist
            or new_album != self.album
            or art_changed
            or abs(new_len - self.length_sec) > 0.5
        )
        if meta_dirty:
            if track_changed:
                self.track_seq += 1
                self.track_path = f"/dev/sttteampunk/tps_zen/tab_{self.tab_id}/track_{self.track_seq}"
            self.title = new_title
            self.artist = new_artist
            self.album = new_album
            self.length_sec = new_len
            player_changed["Metadata"] = GLib.Variant("a{sv}", self._build_metadata_dict())

        new_next = bool(data.get("canGoNext", False))
        if new_next != self.can_go_next:
            self.can_go_next = new_next
            player_changed["CanGoNext"] = GLib.Variant("b", self.can_go_next)

        new_prev = bool(data.get("canGoPrevious", False))
        if new_prev != self.can_go_previous:
            self.can_go_previous = new_prev
            player_changed["CanGoPrevious"] = GLib.Variant("b", self.can_go_previous)

        new_seek = bool(data.get("canSeek", True))
        if new_seek != self.can_seek:
            self.can_seek = new_seek
            player_changed["CanSeek"] = GLib.Variant("b", self.can_seek)

        reported_pos = max(0.0, float(data.get("position") or 0.0))
        expected_pos = self._current_position_sec()
        explicit_seek = bool(data.get("seeked", False))
        self.position_sec = reported_pos
        self.position_ts = time.monotonic()

        if emit:
            self._emit_changed(IFACE_ROOT, root_changed)
            self._emit_changed(IFACE_PLAYER, player_changed)
            if explicit_seek or abs(reported_pos - expected_pos) > 1.5:
                self._emit_seeked(int(reported_pos * 1_000_000))

    def update(self, data):
        self._apply_fields(data, emit=True)

    def _on_get_property(self, _conn, _sender, _path, iface, prop):
        if iface == IFACE_ROOT:
            if prop == "CanQuit":
                return GLib.Variant("b", False)
            if prop == "CanRaise":
                return GLib.Variant("b", True)
            if prop == "HasTrackList":
                return GLib.Variant("b", False)
            if prop == "Identity":
                return GLib.Variant("s", self.identity)
            if prop == "DesktopEntry":
                return GLib.Variant("s", "zen")
            if prop == "SupportedUriSchemes":
                return GLib.Variant("as", ["http", "https"])
            if prop == "SupportedMimeTypes":
                return GLib.Variant("as", [])
        elif iface == IFACE_PLAYER:
            if prop == "PlaybackStatus":
                return GLib.Variant("s", self.playback_status)
            if prop == "LoopStatus":
                return GLib.Variant("s", self.loop_status)
            if prop == "Rate":
                return GLib.Variant("d", self.rate)
            if prop == "Metadata":
                return GLib.Variant("a{sv}", self._build_metadata_dict())
            if prop == "Volume":
                return GLib.Variant("d", self.volume)
            if prop == "Position":
                return GLib.Variant("x", self._current_position_us())
            if prop == "MinimumRate":
                return GLib.Variant("d", 1.0)
            if prop == "MaximumRate":
                return GLib.Variant("d", 1.0)
            if prop == "CanGoNext":
                return GLib.Variant("b", self.can_go_next)
            if prop == "CanGoPrevious":
                return GLib.Variant("b", self.can_go_previous)
            if prop == "CanPlay":
                return GLib.Variant("b", True)
            if prop == "CanPause":
                return GLib.Variant("b", True)
            if prop == "CanSeek":
                return GLib.Variant("b", self.can_seek)
            if prop == "CanControl":
                return GLib.Variant("b", True)
        return GLib.Variant("s", "")

    def _on_set_property(self, _conn, _sender, _path, iface, prop, value):
        if iface != IFACE_PLAYER:
            return False
        unpacked = value.unpack()
        if prop == "Volume":
            vol = max(0.0, min(1.0, float(unpacked)))
            self.volume = vol
            self._emit_changed(IFACE_PLAYER, {"Volume": GLib.Variant("d", vol)})
            send_native_message({"cmd": "setVolume", "tabId": self.tab_id, "volume": vol})
            return True
        if prop == "LoopStatus":
            want_loop = str(unpacked) != "None"
            self.loop_status = "Track" if want_loop else "None"
            self._emit_changed(IFACE_PLAYER, {"LoopStatus": GLib.Variant("s", self.loop_status)})
            send_native_message({"cmd": "setLoop", "tabId": self.tab_id, "loop": want_loop})
            return True
        if prop == "Rate":
            return True
        return False

    def _on_method_call(self, _conn, _sender, _path, iface, method, parameters, invocation):
        try:
            if iface == IFACE_ROOT:
                if method == "Raise":
                    send_native_message({"cmd": "raise", "tabId": self.tab_id})
            elif iface == IFACE_PLAYER:
                if method == "Play":
                    send_native_message({"cmd": "play", "tabId": self.tab_id})
                elif method == "Pause":
                    send_native_message({"cmd": "pause", "tabId": self.tab_id})
                elif method == "PlayPause":
                    send_native_message({"cmd": "playPause", "tabId": self.tab_id})
                elif method == "Stop":
                    send_native_message({"cmd": "pause", "tabId": self.tab_id})
                elif method == "Next":
                    send_native_message({"cmd": "next", "tabId": self.tab_id})
                elif method == "Previous":
                    send_native_message({"cmd": "previous", "tabId": self.tab_id})
                elif method == "Seek":
                    (offset_us,) = parameters.unpack()
                    target = self._current_position_sec() + (float(offset_us) / 1_000_000.0)
                    if self.length_sec > 0.0:
                        target = min(target, self.length_sec)
                    target = max(0.0, target)
                    self.position_sec = target
                    self.position_ts = time.monotonic()
                    self._emit_seeked(int(target * 1_000_000))
                    send_native_message({"cmd": "setPosition", "tabId": self.tab_id, "position": target})
                elif method == "SetPosition":
                    (track_id, pos_us) = parameters.unpack()
                    if str(track_id) != self.track_path:
                        return
                    target = float(pos_us) / 1_000_000.0
                    if self.length_sec > 0.0:
                        target = min(target, self.length_sec)
                    target = max(0.0, target)
                    self.position_sec = target
                    self.position_ts = time.monotonic()
                    self._emit_seeked(int(target * 1_000_000))
                    send_native_message({"cmd": "setPosition", "tabId": self.tab_id, "position": target})
        finally:
            invocation.return_value(None)

    def close(self):
        self._closed = True
        try:
            Gio.bus_unown_name(self.owner_id)
        except Exception:
            pass
        for reg_id in getattr(self, "reg_ids", []):
            try:
                self.conn.unregister_object(reg_id)
            except Exception:
                pass
        try:
            if self.conn is not None and not self.conn.is_closed():
                self.conn.close_sync(None)
        except Exception:
            pass


class BridgeHost:
    def __init__(self):
        self.bus_address = Gio.dbus_address_get_for_bus_sync(Gio.BusType.SESSION, None)
        self.loop = GLib.MainLoop()
        self.art_cache = SafeArtworkCache()
        self.players = {}

    def handle_message(self, msg):
        mtype = msg.get("type")
        tab_id = msg.get("tabId")
        if mtype == "update" and tab_id is not None:
            tid = int(tab_id)
            player = self.players.get(tid)
            if player is None:
                try:
                    self.players[tid] = TabMprisPlayer(
                        self.bus_address, tid, msg, self.art_cache
                    )
                except Exception as exc:
                    log_err(f"failed to register tab {tid}: {exc}")
            else:
                player.update(msg)
        elif mtype == "remove" and tab_id is not None:
            tid = int(tab_id)
            player = self.players.pop(tid, None)
            if player is not None:
                player.close()
        elif mtype == "reset":
            for player in list(self.players.values()):
                player.close()
            self.players.clear()
        return False

    def shutdown(self):
        for player in list(self.players.values()):
            player.close()
        self.players.clear()
        self.art_cache.cleanup()
        if self.loop.is_running():
            self.loop.quit()
        return False

    def _stdin_reader(self):
        stream = sys.stdin.buffer
        while True:
            raw_len = stream.read(4)
            if not raw_len or len(raw_len) < 4:
                break
            length = struct.unpack("=I", raw_len)[0]
            if length == 0 or length > 4 * 1024 * 1024:
                continue
            body = stream.read(length)
            if not body or len(body) < length:
                break
            try:
                msg = json.loads(body.decode("utf-8"))
            except Exception as exc:
                log_err(f"invalid native message JSON: {exc}")
                continue
            GLib.idle_add(self.handle_message, msg)
        GLib.idle_add(self.shutdown)

    def run(self):
        reader = threading.Thread(target=self._stdin_reader, daemon=True)
        reader.start()
        self.loop.run()


def main():
    set_pdeathsig()
    host = BridgeHost()

    def on_signal(*_args):
        GLib.idle_add(host.shutdown)

    signal.signal(signal.SIGTERM, on_signal)
    signal.signal(signal.SIGINT, on_signal)
    host.run()


if __name__ == "__main__":
    main()
