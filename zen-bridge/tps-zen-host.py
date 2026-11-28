#!/usr/bin/env python3
import ctypes
import json
import signal
import struct
import sys
import threading
import time

import gi

gi.require_version("Gio", "2.0")
gi.require_version("GLib", "2.0")
from gi.repository import Gio, GLib

PR_SET_PDEATHSIG = 1
MPRIS_PATH = "/org/mpris/MediaPlayer2"
IFACE_ROOT = "org.mpris.MediaPlayer2"
IFACE_PLAYER = "org.mpris.MediaPlayer2.Player"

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


class TabMprisPlayer:
    def __init__(self, bus_address, tab_id, initial_state):
        self.tab_id = int(tab_id)
        self.bus_name = f"org.mpris.MediaPlayer2.tps_zen.tab_{self.tab_id}"
        self.track_seq = 1
        self.track_path = f"/dev/sttteampunk/tps_zen/tab_{self.tab_id}/track_{self.track_seq}"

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
        self.art_url = ""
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
        if not changed or self.conn.is_closed():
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
        if self.conn.is_closed():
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
        new_art = str(data.get("artUrl") or "").strip()
        new_len = max(0.0, float(data.get("duration") or 0.0))

        track_changed = emit and (new_title != self.title or new_artist != self.artist)
        meta_dirty = (
            new_title != self.title
            or new_artist != self.artist
            or new_album != self.album
            or new_art != self.art_url
            or abs(new_len - self.length_sec) > 0.5
        )
        if meta_dirty:
            if track_changed:
                self.track_seq += 1
                self.track_path = f"/dev/sttteampunk/tps_zen/tab_{self.tab_id}/track_{self.track_seq}"
            self.title = new_title
            self.artist = new_artist
            self.album = new_album
            self.art_url = new_art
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
        try:
            Gio.bus_unown_name(self.owner_id)
        except Exception:
            pass
        for reg_id in self.reg_ids:
            try:
                self.conn.unregister_object(reg_id)
            except Exception:
                pass
        try:
            if not self.conn.is_closed():
                self.conn.close_sync(None)
        except Exception:
            pass


class BridgeHost:
    def __init__(self):
        self.bus_address = Gio.dbus_address_get_for_bus_sync(Gio.BusType.SESSION, None)
        self.loop = GLib.MainLoop()
        self.players = {}

    def handle_message(self, msg):
        mtype = msg.get("type")
        tab_id = msg.get("tabId")
        if mtype == "update" and tab_id is not None:
            tid = int(tab_id)
            player = self.players.get(tid)
            if player is None:
                try:
                    self.players[tid] = TabMprisPlayer(self.bus_address, tid, msg)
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
