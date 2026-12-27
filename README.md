<div align="center">
  <h1>TP-S Media</h1>
  <p>
    <img src="preview.png" alt="TP-S Media preview" />
  </p>
  <p>A Teenage Engineering TP-7 inspired media deck popup and mirrored Cava bar visualizer plugin for <strong>Omarchy</strong> (Quickshell + Hyprland).</p>
</div>

<details>
  <summary align="center">Full Dark & Light Theme Previews</summary>
  <br />
  <table>
    <tr>
      <td align="center"><strong>Dark Theme (Mirror Chrome)</strong></td>
      <td align="center"><strong>Light Theme (Satin Steel)</strong></td>
    </tr>
    <tr>
      <td><img src="assets/tps_darkmode_example.png" alt="TP-S Media dark mode preview" /></td>
      <td><img src="assets/tps_lightmode_example.png" alt="TP-S Media light mode preview" /></td>
    </tr>
  </table>
</details>

## Features

- **Per-Player Cava Bar Visualizer** — 12-bar mirrored waveform on horizontal or vertical bars, isolated directly to the active player's PipeWire output stream rather than system-wide audio. Smoothly transitions to a pause glyph when playback stops.
- **Interactive Turntable Platter** — Rotating vinyl disc with tilted album art, split radial seam, and CNC spanner-pin metal hub. Drag the platter rim to scrub (`30s` per full revolution), hover to slow down in fixed mode, or click the center hub to play/pause.
- **BPM Sync Mode** — Built-in onset autocorrelation BPM estimator (`tps-cava-bridge.py --bpm`) that syncs platter rotation to 1 full spin per 4 beats and pulses the active player key on the beat.
- **Hardware OLED Display** — Smooth horizontal marquee, elapsed/total timestamps (`live` badge for streams, collapsed total for 1h+ tracks until scrubbing), cover-glass sheen, optional CRT scanlines, and click-to-focus via Hyprland IPC.
- **2D Rolling Transitions & Multi-Player Rail** — Vertical slide when switching players (with automatic playback handoff) and horizontal slide when skipping tracks, paired with a scrollable left-side rune key rail.
- **Dual Optical Faders & Mode Pocket** — Tangent-aligned shuffle/repeat matte pads alongside twin ribbed lightpipe slots (interactive volume fader + live Cava VU meter) with an engraved 70% calibration hairline.
- **Adaptive Finishes & Optional Phosphor Bloom** — Automatically switches between dark mirror chrome and silver satin steel to match your Omarchy theme, with configurable zero-offset Kitty-style glow.
- **Optional Per-Tab Zen Browser Bridge** — Exposes individual Zen Browser media tabs as separate MPRIS players with per-tab volume, repeat, seeking, and tab focusing.

## Dependencies

**Core plugin:**
- Omarchy (Quickshell) & Hyprland (`hyprctl`)
- `cava`
- `python3`
- PipeWire CLI tools (`pw-record`, `pw-link`, `pw-dump`)
- A Nerd Font (for transport and fallback glyphs)

**Optional Zen Browser bridge:**
- `python-gobject`
- Zen Browser (Gecko `140.0+`)

```bash
sudo pacman -S cava pipewire python python-gobject
```

## Installation

1. Install and enable the plugin with Omarchy:

```bash
omarchy plugin add https://github.com/sttteampunk/tps-media.git --enable
```

2. Add `"sttteampunk.tps-media"` to your bar widget list in `~/.config/omarchy/shell.json`, then restart the shell:

```bash
omarchy restart shell
```

## Controls

### Status Bar
| Input | Action |
| :--- | :--- |
| Left click | Toggle TP-S popup deck |
| Right click | Play / Pause |
| Middle click | Focus active player window (and raise tab if using Zen bridge) |
| Scroll wheel | Adjust active player volume (`±5%`) |

### Popup Deck
| Input | Action |
| :--- | :--- |
| Drag platter rim | Scrub track position (`30s` per revolution) |
| Click center hub | Play / Pause |
| Click OLED display | Focus active player window / raise Zen tab |
| Left-click a `ᚼ` key or `▲` `▼` | Switch active player (transfers playback if playing) |
| Right-click a `ᚼ` key or `▲` `▼` | Select a player without changing playback. A paused player stays selected even while another player is playing. |
| Bottom-right pocket pads | Toggle Shuffle / cycle Repeat (`None` → `Playlist` → `Track`) |
| Volume fader (left slot) | Drag or scroll to set volume; right-click to mute/unmute |

## Configuration

All options are optional and go directly inside the widget's object entry in `~/.config/omarchy/shell.json` (in whichever bar section array you placed it, such as `"centerEnd"`):

```json
"centerEnd": [
  {
    "id": "sttteampunk.tps-media",
    "platterSpeedMode": "bpm",
    "deckScale": 1.0,
    "bloom": true,
    "bloomIntensity": 1.0,
    "oledScanlines": true,
    "hubFinish": "auto"
  }
]
```

| Option | Default | Values | Description |
| :--- | :--- | :--- | :--- |
| `platterSpeedMode` | `"fixed"` | `"fixed"`, `"bpm"` | Constant vinyl rotation (`"fixed"`) or live tempo-synced rotation + pulsing key (`"bpm"`). |
| `platterSpeed` | `200` | Number (`deg/s`) | Rotation speed in `"fixed"` mode (`200°/s` ≈ 33⅓ RPM), and fallback speed in `"bpm"` mode before tempo locks in. |
| `platterHoverSpeed` | `96` | Number (`deg/s`) | Reduced rotation speed while hovering the platter in `"fixed"` mode (ignored in `"bpm"` mode). |
| `deckScale` | `1.0` | `0.75` – `2.0` | Uniformly scales the `330×336` popup deck, typography, Canvas geometry, and popup padding. |
| `bloom` | `false` | Boolean | Master toggle for zero-offset phosphor glow across the bar widget and popup. |
| `bloomIntensity` | `1.0` | `0.0` – `2.0` | Scales glow opacity, blur spread, and solid-element bloom scale. `0` disables bloom. |
| `bloomStatusBar` | `true` | Boolean | Glow behind the status-bar Cava waveform when `bloom` is enabled (disabled on light themes). |
| `bloomOled` | `true` | Boolean | Glow behind OLED title and timestamp glyphs when `bloom` is enabled. |
| `bloomFaders` | `true` | Boolean | Glow behind the volume and Cava lightpipe bars (luminance-gated on light themes). |
| `bloomProgress` | `true` | Boolean | Glow behind the platter progress ring (disabled while scrubbing on light themes). |
| `bloomRail` | `true` | Boolean | Glow behind the selected key (luminance-gated on light themes). |
| `oledScanlines` | `true` | Boolean | Enables `2px`-pitch CRT scanlines over the OLED display. |
| `hubFinish` | `"auto"` | `"auto"`, `"black"`, `"silver"` | Selects the center hub material: dark mirror chrome (`"black"`), satin steel (`"silver"`), or theme-matched (`"auto"`). |

## Optional: Per-Tab Zen Browser Bridge

By default, Zen Browser exposes only a single MPRIS player. The optional bridge inside `zen-bridge/` exposes every media tab independently and suppresses the duplicate native Zen player automatically.

The Mozilla-signed extension (`zen-bridge/tps-zen-bridge-1.0.0.xpi`) is committed directly in this repository alongside its unminified source in [`zen-bridge/extension/`](zen-bridge/extension/).

1. Verify the extension digest/source parity and register the native messaging host (writes `~/.mozilla/native-messaging-hosts/sttteampunk.tps_zen.json`, no `sudo` required):

```bash
~/.config/omarchy/plugins/sttteampunk.tps-media/zen-bridge/install-host.sh
```

*(This automatically runs `zen-bridge/verify-xpi.py`, which checks the pinned SHA-256 `788d826296fc4125a3a4e666f07667071a73b9063ba908eacff3d74404cdfa9d`, verifies byte-for-byte parity between the signed `.xpi` and `zen-bridge/extension/`, and validates `META-INF/manifest.mf` digests. You can also run `verify-xpi.py` independently at any time.)*

2. Drag-and-drop the verified local file `~/.config/omarchy/plugins/sttteampunk.tps-media/zen-bridge/tps-zen-bridge-1.0.0.xpi` into Zen's `about:addons` page.
3. Reload any already-open media tabs.

### Permissions & Privacy
The Zen extension requests `nativeMessaging`, `tabs`, and `<all_urls>` solely to read `<audio>`/`<video>` playback state and `MediaSession` metadata on active tabs and forward them locally over stdio to `tps-zen-host.py` (which publishes them on your session D-Bus). Webpage artwork URLs are never passed directly to QML `Image.source`; instead, `tps-zen-host.py` fetches verified raster artwork over HTTPS (port 443 only, with post-DNS and per-redirect private/loopback/link-local IP blocking, IP-pinned TLS sockets, a 4s timeout, and a 2 MiB size cap) into a private `0700` temporary cache directory that is deleted automatically on exit.

## Removal

1. Disable and remove the plugin with Omarchy:

```bash
omarchy plugin remove sttteampunk.tps-media
```

*(You can also remove it from **Setup > Plugins > Remove** in the Omarchy menu.)*

2. If you added a custom widget block in `~/.config/omarchy/shell.json`, remove the entry with `"id": "sttteampunk.tps-media"`, then restart the shell:

```bash
omarchy restart shell
```

3. **If you installed the optional Zen Browser bridge**, remove the **TP-S Zen Media Bridge** add-on from Zen's `about:addons` page and delete the native messaging manifest:

```bash
rm -f ~/.mozilla/native-messaging-hosts/sttteampunk.tps_zen.json
```

## License

[MIT](LICENSE)
