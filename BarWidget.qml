import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "TpsModel.js" as TpsModel

BarWidget {
  id: root
  moduleName: "sttteampunk.tps-media"

  // ---- Configurable options (overridable in ~/.config/omarchy/shell.json) ----
  readonly property string platterSpeedMode: (settings && String(settings.platterSpeedMode || "").toLowerCase() === "bpm")
    ? "bpm" : "fixed"
  readonly property real platterSpeed: (settings && settings.platterSpeed !== undefined && isFinite(Number(settings.platterSpeed)))
    ? Number(settings.platterSpeed) : 200
  readonly property real platterHoverSpeed: (settings && settings.platterHoverSpeed !== undefined && isFinite(Number(settings.platterHoverSpeed)))
    ? Number(settings.platterHoverSpeed) : 96
  readonly property real deckScale: (settings && settings.deckScale !== undefined && isFinite(Number(settings.deckScale)))
    ? Util.clamp(Number(settings.deckScale), 0.75, 2.0) : 1.0

  readonly property color barFg: bar ? bar.foreground : Commons.Color.bar.text
  readonly property bool isLightTheme: (0.2126 * barFg.r + 0.7152 * barFg.g + 0.0722 * barFg.b) < 0.45

  // Master bloom switch (default false) + per-element overrides (default true when bloom is active)
  readonly property bool bloom: !!(settings && settings.bloom === true)
  readonly property real bloomIntensity: (settings && settings.bloomIntensity !== undefined && isFinite(Number(settings.bloomIntensity)))
    ? Util.clamp(Number(settings.bloomIntensity), 0, 2) : 1.0
  readonly property bool bloomActive: bloom && bloomIntensity > 0
  readonly property bool bloomStatusBar: bloomActive && !(settings && settings.bloomStatusBar === false) && !isLightTheme
  readonly property bool bloomOled: bloomActive && !(settings && settings.bloomOled === false)
  readonly property bool bloomFaders: bloomActive && !(settings && settings.bloomFaders === false)
  readonly property bool bloomProgress: bloomActive && !(settings && settings.bloomProgress === false)
  readonly property bool bloomRail: bloomActive && !(settings && settings.bloomRail === false)
  readonly property bool oledScanlines: !(settings && settings.oledScanlines === false)
  readonly property string hubFinish: {
    var m = settings && settings.hubFinish !== undefined ? String(settings.hubFinish).toLowerCase() : "auto"
    return (m === "black" || m === "silver") ? m : "auto"
  }

  // Mapped glow curves so bloomIntensity visibly scales across 0.0 -> 2.0
  readonly property real bloomShadowOpacity: bloomIntensity <= 1.0
    ? (bloomIntensity * 0.85) : (0.85 + (bloomIntensity - 1.0) * 0.15)
  readonly property real bloomShadowBlurTight: Util.clamp(0.42 + bloomIntensity * 0.24, 0.2, 1.0)
  readonly property real bloomShadowBlurWide: Util.clamp(0.48 + bloomIntensity * 0.24, 0.2, 1.0)
  readonly property real bloomShadowScaleSolid: bloomIntensity <= 1.0
    ? 1.0 : (1.0 + (bloomIntensity - 1.0) * 0.06)

  // ---- Bar.qml clickTarget + open-panel contract ----
  property bool opened: false
  property bool interactive: true
  property bool pressable: true
  property bool concealed: false
  property int heldButtons: Qt.NoButton
  readonly property bool tooltipHovered: barHover.hovered && !root.opened
  property var registeredBar: null

  function open() {
    if (!hasPlayer) return
    opened = true
  }

  function close() {
    opened = false
  }

  function closeForPopoutSwitch() {
    opened = false
  }

  function toggle() {
    if (opened) close()
    else open()
  }

  function triggerPress(button) {
    if (!activePlayer) return
    if (button === Qt.RightButton) {
      togglePlayPause()
    } else if (button === Qt.MiddleButton) {
      focusActivePlayer()
    } else if (button === Qt.LeftButton) {
      toggle()
    }
  }

  function syncClickRegistration() {
    if (registeredBar && registeredBar !== bar && typeof registeredBar.unregisterClickTarget === "function") {
      registeredBar.unregisterClickTarget(root)
    }
    registeredBar = bar
    if (bar && typeof bar.registerClickTarget === "function") {
      bar.registerClickTarget(root)
    }
  }

  onBarChanged: syncClickRegistration()
  Component.onCompleted: {
    syncClickRegistration()
    syncPlayingOrder()
    syncCavaBridge()
  }
  Component.onDestruction: {
    cavaRetryTimer.stop()
    cavaProc.running = false
    if (registeredBar && typeof registeredBar.unregisterClickTarget === "function") {
      registeredBar.unregisterClickTarget(root)
    }
    if (bar && typeof bar.hideTooltip === "function") bar.hideTooltip(root)
  }

  // ---- MPRIS + PipeWire state ----
  property string pinnedPlayerKey: ""
  property string preferredPlayerKey: ""
  property var playerStartedAt: ({})
  property int playSerial: 0
  property real wheelAccumulator: 0

  readonly property var rawPlayers: Mpris.players ? Mpris.players.values : []
  readonly property var nodes: Pipewire.nodes ? Pipewire.nodes.values : []
  readonly property var playbackStreams: {
    var list = []
    for (var i = 0; i < nodes.length; i++) {
      var n = nodes[i]
      if (n && n.isStream && TpsModel.isPlaybackStream(n) && n.audio) list.push(n)
    }
    return list
  }
  readonly property var sourcePlayers: TpsModel.stablePlayers(rawPlayers)
  readonly property var activePlayer: {
    // A control-only selection takes precedence even while another source plays.
    if (pinnedPlayerKey) {
      for (var p of sourcePlayers) {
        if (TpsModel.playerKey(p) === pinnedPlayerKey) return p
      }
    }
    return TpsModel.selectActivePlayer(sourcePlayers, preferredPlayerKey, playerStartedAt, playbackStreams)
  }
  readonly property bool hasPlayer: activePlayer !== null
  readonly property bool isPlaying: !!activePlayer && !!activePlayer.isPlaying
  readonly property bool allPaused: hasPlayer && !isPlaying
  readonly property string tooltipText: TpsModel.tooltipLabel(activePlayer)

  readonly property var activeStreams: TpsModel.matchingStreamsFor(activePlayer, playbackStreams, sourcePlayers)
  readonly property string activeStreamKey: {
    var ids = []
    for (var i = 0; i < activeStreams.length; i++) {
      var s = activeStreams[i]
      if (s && s.id !== undefined && s.id !== null) ids.push(Number(s.id))
    }
    ids.sort(function(a, b) { return a - b })
    return ids.join(",")
  }
  readonly property var defaultSink: Pipewire.defaultAudioSink

  PwObjectTracker { objects: root.playbackStreams }
  PwObjectTracker { objects: root.defaultSink ? [root.defaultSink] : [] }

  // Hybrid volume backend: MPRIS for native players, PipeWire stream fallback for browsers.
  readonly property string volumeBackend: {
    if (!activePlayer) return "none"
    if (TpsModel.isTpsZenPlayer(activePlayer) && activePlayer.volumeSupported === true) return "mpris"
    var browser = TpsModel.isBrowserPlayer(activePlayer)
    if (!browser && activePlayer.volumeSupported === true) return "mpris"
    if (activeStreams.length > 0) return "stream"
    if (activePlayer.volumeSupported === true) return "mpris"
    if (defaultSink && defaultSink.audio) return "sink"
    return "none"
  }

  readonly property real currentVolume: {
    if (volumeBackend === "mpris" && activePlayer) {
      return Util.clamp(Number(activePlayer.volume) || 0, 0, 1)
    }
    if (volumeBackend === "stream" && activeStreams.length > 0 && activeStreams[0].audio) {
      return Util.clamp(Number(activeStreams[0].audio.volume) || 0, 0, 1)
    }
    if (volumeBackend === "sink" && defaultSink && defaultSink.audio) {
      return Util.clamp(Number(defaultSink.audio.volume) || 0, 0, 1)
    }
    return 0
  }

  readonly property bool currentMuted: {
    if (volumeBackend === "stream" && activeStreams.length > 0 && activeStreams[0].audio) {
      return !!activeStreams[0].audio.muted
    }
    if (volumeBackend === "sink" && defaultSink && defaultSink.audio) {
      return !!defaultSink.audio.muted
    }
    return currentVolume <= 0.001
  }

  function setVolume(value) {
    var clamped = Util.clamp(Number(value) || 0, 0, 1)
    if (volumeBackend === "mpris" && activePlayer) {
      try { activePlayer.volume = clamped } catch (e) {}
    } else if (volumeBackend === "stream") {
      for (var i = 0; i < activeStreams.length; i++) {
        var s = activeStreams[i]
        if (s && s.audio) {
          s.audio.muted = false
          s.audio.volume = clamped
        }
      }
    } else if (volumeBackend === "sink" && defaultSink && defaultSink.audio) {
      defaultSink.audio.muted = false
      defaultSink.audio.volume = clamped
    }
  }

  function adjustVolumeBySteps(steps) {
    if (volumeBackend === "none" || steps === 0) return
    setVolume(currentVolume + steps * 0.05)
  }

  function toggleMute() {
    if (volumeBackend === "stream") {
      var nextMute = !currentMuted
      for (var i = 0; i < activeStreams.length; i++) {
        if (activeStreams[i] && activeStreams[i].audio) activeStreams[i].audio.muted = nextMute
      }
    } else if (volumeBackend === "sink" && defaultSink && defaultSink.audio) {
      defaultSink.audio.muted = !defaultSink.audio.muted
    } else if (volumeBackend === "mpris" && activePlayer) {
      if (currentVolume > 0.01) {
        _preMuteMprisVol = currentVolume
        setVolume(0)
      } else {
        setVolume(_preMuteMprisVol > 0.05 ? _preMuteMprisVol : 0.5)
      }
    }
  }
  property real _preMuteMprisVol: 0.7

  function syncPlayingOrder() {
    var next = {}
    var alive = {}
    var serial = playSerial

    for (var i = 0; i < rawPlayers.length; i++) {
      var p = rawPlayers[i]
      var key = TpsModel.playerKey(p)
      if (!key) continue
      alive[key] = true
      if (!p.isPlaying) continue
      if (playerStartedAt[key] === undefined) {
        serial += 1
        next[key] = serial
      } else {
        next[key] = playerStartedAt[key]
      }
    }

    if (pinnedPlayerKey && !alive[pinnedPlayerKey]) pinnedPlayerKey = ""
    if (preferredPlayerKey && !alive[preferredPlayerKey]) preferredPlayerKey = ""
    playSerial = serial
    playerStartedAt = next
  }

  onRawPlayersChanged: {
    syncPlayingOrder()
    if (!hasPlayer && opened) close()
  }

  Instantiator {
    model: root.rawPlayers
    delegate: Connections {
      required property var modelData
      target: modelData
      function onIsPlayingChanged() { root.syncPlayingOrder() }
    }
  }

  // ---- Playback & transfer actions ----
  function togglePlayPause() {
    var p = activePlayer
    if (!p) return
    if (p.isPlaying && p.canPause) p.pause()
    else if (!p.isPlaying && p.canPlay) p.play()
    else if (p.canTogglePlaying) p.togglePlaying()
  }

  function nextTrack() {
    if (activePlayer && activePlayer.canGoNext) activePlayer.next()
  }

  function previousTrack() {
    if (activePlayer && activePlayer.canGoPrevious) activePlayer.previous()
  }

  function selectPlayerOnly(targetPlayer) {
    if (targetPlayer) pinnedPlayerKey = TpsModel.playerKey(targetPlayer)
  }

  function selectPlayerTransfer(targetPlayer) {
    if (!targetPlayer) return
    var current = activePlayer
    var targetKey = TpsModel.playerKey(targetPlayer)
    var currentKey = TpsModel.playerKey(current)
    // When browsing paused players there is no playback to hand off.
    // Keep the new target selected instead of jumping to background audio.
    if (pinnedPlayerKey && current && !current.isPlaying && !targetPlayer.isPlaying) {
      selectPlayerOnly(targetPlayer)
      return
    }
    preferredPlayerKey = targetKey
    pinnedPlayerKey = ""
    if (!current || targetKey === currentKey) return

    var currentWasPlaying = !!current.isPlaying
    if (currentWasPlaying) {
      var started = !!targetPlayer.isPlaying
      if (!started) {
        if (targetPlayer.canPlay) { targetPlayer.play(); started = true }
        else if (targetPlayer.canTogglePlaying) { targetPlayer.togglePlaying(); started = true }
      }
      if (started) {
        if (current.canPause) current.pause()
        else if (current.canTogglePlaying && current.isPlaying) current.togglePlaying()
      }
    }
  }

  function stepPlayer(delta, controlOnly) {
    var list = sourcePlayers
    if (!list || list.length < 2) return
    var activeKey = TpsModel.playerKey(activePlayer)
    var idx = 0
    for (var i = 0; i < list.length; i++) {
      if (TpsModel.playerKey(list[i]) === activeKey) { idx = i; break }
    }
    var nextIdx = (idx + delta + list.length) % list.length
    if (controlOnly) selectPlayerOnly(list[nextIdx])
    else selectPlayerTransfer(list[nextIdx])
  }

  // ---- Reliable workspace/window focus via Hyprland Lua IPC ----
  property var pendingFocusSnapshot: null
  property var pendingFocusPlayer: null

  function focusActivePlayer() {
    if (!activePlayer) return
    pendingFocusPlayer = activePlayer
    pendingFocusSnapshot = {
      desktopEntry: String(activePlayer.desktopEntry || ""),
      identity: String(activePlayer.identity || ""),
      dbusName: String(activePlayer.dbusName || ""),
      trackTitle: String(activePlayer.trackTitle || "")
    }
    if (opened) close()
    if (hyprClientsProc.running) hyprClientsProc.running = false
    focusLaunchTimer.restart()
  }

  Timer {
    id: focusLaunchTimer
    interval: 20
    repeat: false
    onTriggered: hyprClientsProc.running = true
  }

  Process {
    id: hyprClientsProc
    command: ["hyprctl", "-j", "clients"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var snap = root.pendingFocusSnapshot
        var pl = root.pendingFocusPlayer
        root.pendingFocusSnapshot = null
        root.pendingFocusPlayer = null
        if (!snap) return

        var clients = []
        try { clients = JSON.parse(String(text || "[]")) } catch (e) { clients = [] }
        var addr = TpsModel.findHyprlandAddressFromClients(clients, snap)
        if (addr) {
          Hyprland.dispatch('hl.dsp.focus({ window = "address:' + addr + '" })')
          if (pl && TpsModel.isTpsZenPlayer(pl) && typeof pl.raise === "function") {
            try { pl.raise() } catch (e) {}
          }
        } else if (pl && typeof pl.raise === "function") {
          try { pl.raise() } catch (e) {}
        }
      }
    }
  }

  function seekToSeconds(targetSeconds) {
    var p = activePlayer
    if (!p || !p.canSeek) return
    var len = Number(p.length) || 0
    var clamped = len > 0 ? Util.clamp(targetSeconds, 0, len) : Math.max(0, targetSeconds)
    var current = Number(p.position) || 0
    _trackResetUntil = 0
    displayPosition = clamped
    try {
      if (typeof p.seek === "function") {
        p.seek(clamped - current)
      } else if (p.positionSupported) {
        p.position = clamped
      }
      if (typeof p.positionChanged === "function") p.positionChanged()
    } catch (e) {}
  }

  // ---- Live position ticker for platter & OLED display ----
  property real displayPosition: 0
  property real trackLength: activePlayer ? Math.max(0, Number(activePlayer.length) || 0) : 0
  property real _trackResetUntil: 0

  readonly property bool isLive: !!activePlayer && (
    activePlayer.lengthSupported === false
    || activePlayer.length === undefined
    || activePlayer.length === null
    || !isFinite(Number(activePlayer.length))
    || Number(activePlayer.length) <= 0
  )

  function beginTrackReset() {
    displayPosition = 0
    _trackResetUntil = Date.now() + 900
    trackResyncTimer.restart()
  }

  function applyRawPosition(rawPos) {
    var pos = Math.max(0, Number(rawPos) || 0)
    if (Date.now() < _trackResetUntil) {
      if (pos <= 5) {
        _trackResetUntil = 0
        displayPosition = pos
      }
      return
    }
    displayPosition = pos
  }

  function resyncPosition() {
    if (!activePlayer) { displayPosition = 0; return }
    if (typeof activePlayer.positionChanged === "function") {
      try { activePlayer.positionChanged() } catch (e) {}
    }
    applyRawPosition(activePlayer.position)
  }

  Timer {
    id: trackResyncTimer
    interval: 450
    repeat: false
    onTriggered: root.resyncPosition()
  }

  onActivePlayerChanged: {
    _trackResetUntil = 0
    trackResyncTimer.stop()
    resyncPosition()
    resetBpm()
  }

  onOpenedChanged: {
    if (opened) {
      deckEverOpened = true
      resyncPosition()
      if (bar && typeof bar.hideTooltip === "function") bar.hideTooltip(root)
    }
  }

  Connections {
    target: root.activePlayer
    function onPositionChanged() {
      if (root.activePlayer) root.applyRawPosition(root.activePlayer.position)
    }
    function onTrackTitleChanged() {
      root.beginTrackReset()
      root.resetBpm()
    }
  }

  Timer {
    interval: 250
    running: root.opened && root.isPlaying && root.hasPlayer
    repeat: true
    onTriggered: {
      if (!root.activePlayer) return
      var len = root.trackLength
      var next = root.displayPosition + 0.25
      root.displayPosition = len > 0 ? Math.min(len, next) : next
    }
  }

  Timer {
    interval: 2000
    running: root.opened && root.hasPlayer
    repeat: true
    onTriggered: root.resyncPosition()
  }

  // ---- Isolated per-player Cava + optional BPM bridge ----
  readonly property int barCount: 12
  readonly property string cavaConfigPath: String(Qt.resolvedUrl("cava.conf")).replace(/^file:\/\//, "")
  readonly property string cavaBridgePath: String(Qt.resolvedUrl("tps-cava-bridge.py")).replace(/^file:\/\//, "")
  readonly property int cavaMaxRetries: 3
  property string runningStreamKey: ""
  property string runningBridgeMode: ""
  property bool cavaRestartPending: false
  property int cavaRetryCount: 0
  property var cavaBars: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
  property real cavaLevel: 0
  property real detectedBpm: 0

  function resetSpectrum() {
    cavaBars = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    cavaLevel = 0
  }

  function resetBpm() {
    detectedBpm = 0
    if (cavaProc.running && runningBridgeMode === "bpm") {
      try { cavaProc.write("reset\n") } catch (e) {}
    }
  }

  function startCavaForKey(key) {
    if (!key || !isPlaying) return
    var ids = key.split(",").filter(function(x) { return x !== "" })
    if (ids.length === 0) return
    runningStreamKey = key
    runningBridgeMode = platterSpeedMode
    var cmd = ["python3", root.cavaBridgePath]
    if (platterSpeedMode === "bpm") cmd.push("--bpm")
    cmd.push(root.cavaConfigPath)
    cavaProc.command = cmd.concat(ids)
    cavaProc.running = true
  }

  function syncCavaBridge() {
    if (!isPlaying) {
      cavaRestartTimer.stop()
      cavaRetryTimer.stop()
      cavaRestartPending = false
      cavaRetryCount = 0
      resetSpectrum()
      detectedBpm = 0
      if (cavaProc.running) cavaIdleTimer.restart()
      return
    }

    cavaIdleTimer.stop()
    var key = activeStreamKey
    if (!key) {
      cavaRetryTimer.stop()
      resetSpectrum()
      return
    }

    if (cavaProc.running) {
      if (runningStreamKey === key && runningBridgeMode === platterSpeedMode) return
      cavaRetryTimer.stop()
      cavaRetryCount = 0
      cavaRestartPending = true
      cavaProc.running = false
    } else {
      startCavaForKey(key)
    }
  }

  onIsPlayingChanged: syncCavaBridge()
  onActiveStreamKeyChanged: {
    cavaRetryTimer.stop()
    cavaRetryCount = 0
    cavaRestartTimer.restart()
  }
  onPlatterSpeedModeChanged: {
    cavaRetryTimer.stop()
    cavaRetryCount = 0
    detectedBpm = 0
    cavaRestartTimer.restart()
  }

  Timer {
    id: cavaRestartTimer
    interval: 140
    repeat: false
    onTriggered: root.syncCavaBridge()
  }

  Timer {
    id: cavaRetryTimer
    interval: 1200
    repeat: false
    onTriggered: root.syncCavaBridge()
  }

  Timer {
    id: cavaIdleTimer
    interval: 3000
    repeat: false
    onTriggered: {
      if (!root.isPlaying && cavaProc.running) {
        root.runningStreamKey = ""
        root.runningBridgeMode = ""
        cavaProc.running = false
      }
    }
  }

  Process {
    id: cavaProc
    running: false
    stdinEnabled: true
    stdout: SplitParser {
      onRead: function(line) {
        if (!root.isPlaying) return
        if (root.cavaRetryCount !== 0) root.cavaRetryCount = 0
        var parts = String(line || "").split(";")
        var out = []
        var sum = 0
        for (var i = 0; i < root.barCount; i++) {
          var v = i < parts.length ? Number(parts[i]) : 0
          var norm = isFinite(v) ? Util.clamp(v / 100.0, 0, 1) : 0
          out.push(norm)
          sum += norm
        }
        root.cavaBars = out
        root.cavaLevel = Util.clamp((sum / root.barCount) * 1.35, 0, 1)
      }
    }
    stderr: SplitParser {
      onRead: function(line) {
        var text = String(line || "").trim()
        if (text.indexOf("BPM:") === 0) {
          var val = Number(text.slice(4))
          if (isFinite(val)) root.detectedBpm = val
        }
      }
    }
    onExited: {
      root.runningStreamKey = ""
      root.runningBridgeMode = ""
      if (root.cavaRestartPending) {
        root.cavaRestartPending = false
        root.cavaRetryCount = 0
        Qt.callLater(root.syncCavaBridge)
      } else if (root.isPlaying && root.activeStreamKey !== "") {
        root.resetSpectrum()
        if (root.cavaRetryCount < root.cavaMaxRetries) {
          root.cavaRetryCount += 1
          cavaRetryTimer.interval = 1200 * root.cavaRetryCount
          cavaRetryTimer.restart()
        }
      }
    }
  }

  // ---- Native bar hover tooltip ----
  onTooltipTextChanged: {
    if (tooltipHovered && bar && typeof bar.showTooltip === "function") {
      if (tooltipText !== "") bar.showTooltip(root, tooltipText)
      else bar.hideTooltip(root)
    }
  }

  HoverHandler {
    id: barHover
    onHoveredChanged: {
      if (!root.bar) return
      if (hovered && !root.opened && root.tooltipText !== "") {
        root.bar.showTooltip(root, root.tooltipText)
      } else {
        root.bar.hideTooltip(root)
      }
    }
  }

  MouseArea {
    anchors.fill: parent
    acceptedButtons: Qt.RightButton | Qt.MiddleButton
    onClicked: function(mouse) { root.triggerPress(mouse.button) }
    onWheel: function(wheel) {
      if (!root.activePlayer) return
      var w = Util.wheelSteps(root.wheelAccumulator, wheel.angleDelta.y)
      root.wheelAccumulator = w.remainder
      if (w.steps !== 0) root.adjustVolumeBySteps(w.steps)
    }
  }

  // ---- Bar geometry & mirrored waveform ----
  readonly property bool isVertical: !!(bar && bar.vertical)
  readonly property color fgColor: bar ? bar.barForeground : "white"
  readonly property int barPixelWidth: 2
  readonly property int barSpacing: 2
  readonly property int waveformWidth: barCount * barPixelWidth + (barCount - 1) * barSpacing
  readonly property int maxBarHeight: Math.max(10, Math.round(barSize * 0.58))

  visible: hasPlayer
  implicitWidth: hasPlayer ? (isVertical ? barSize : waveformWidth + Style.space(14)) : 0
  implicitHeight: hasPlayer ? (isVertical ? waveformWidth + Style.space(10) : barSize) : 0

  // Kitty-style zero-offset phosphor glow behind the status-bar waveform
  MultiEffect {
    z: 0
    anchors.fill: visualizerBox
    visible: root.bloomStatusBar && root.hasPlayer
    source: visualizerBox
    autoPaddingEnabled: true
    shadowEnabled: true
    shadowHorizontalOffset: 0
    shadowVerticalOffset: 0
    shadowColor: root.fgColor
    shadowOpacity: root.bloomShadowOpacity
    blurMax: 16
    shadowBlur: root.bloomShadowBlurTight
  }

  Item {
    id: visualizerBox
    z: 1
    anchors.centerIn: parent
    width: root.isVertical ? root.maxBarHeight : root.waveformWidth
    height: root.isVertical ? root.waveformWidth : root.maxBarHeight

    Item {
      id: barsLayer
      anchors.fill: parent
      opacity: root.allPaused ? (root.bloomStatusBar ? 0.18 : 0.28) : 1.0
      Behavior on opacity {
        NumberAnimation { duration: Style.duration(200); easing.type: Easing.OutCubic }
      }

      Repeater {
        model: root.barCount

        Rectangle {
          required property int index
          readonly property real val: root.isPlaying && index < root.cavaBars.length ? root.cavaBars[index] : 0
          readonly property real span: root.barPixelWidth + val * (root.maxBarHeight - root.barPixelWidth)

          width: root.isVertical ? span : root.barPixelWidth
          height: root.isVertical ? root.barPixelWidth : span
          x: root.isVertical
            ? Math.round((visualizerBox.width - width) / 2)
            : index * (root.barPixelWidth + root.barSpacing)
          y: root.isVertical
            ? index * (root.barPixelWidth + root.barSpacing)
            : Math.round((visualizerBox.height - height) / 2)
          radius: Math.min(Style.cornerRadius, Math.min(width, height) / 2)
          color: root.fgColor

          Behavior on width { enabled: root.isVertical && !root.isPlaying; NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
          Behavior on height { enabled: !root.isVertical && !root.isPlaying; NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
        }
      }
    }

    Item {
      id: pauseOverlay
      anchors.centerIn: parent
      width: 8
      height: 10
      visible: opacity > 0.01
      opacity: root.allPaused ? 1.0 : 0.0
      scale: root.allPaused ? 1.0 : 0.72

      Behavior on opacity {
        NumberAnimation { duration: Style.duration(200); easing.type: Easing.OutCubic }
      }
      Behavior on scale {
        NumberAnimation { duration: Style.duration(200); easing.type: Easing.OutCubic }
      }

      Rectangle {
        x: 0
        y: 0
        width: 2.5
        height: parent.height
        radius: Math.min(Style.cornerRadius, width / 2)
        color: root.fgColor
      }

      Rectangle {
        x: parent.width - width
        y: 0
        width: 2.5
        height: parent.height
        radius: Math.min(Style.cornerRadius, width / 2)
        color: root.fgColor
      }
    }
  }

  // ---- PopupCard host ----
  property bool deckEverOpened: false

  // PopupCard adds Style.gapsOut to its anchor. Place that anchor on the
  // painted bar edge, keeping the widget center along the other axis.
  TransformWatcher {
    id: anchorWatcher
    a: popup.anchorWindow ? popup.anchorWindow.contentItem : null
    b: root
  }

  Item {
    id: barEdge
    readonly property point edge: {
      const transform = anchorWatcher.transform
      const window = popup.anchorWindow
      if (!window || !root.bar) return Qt.point(0, 0)
      const center = root.mapToItem(window.contentItem, root.width / 2, root.height / 2)
      const side = root.bar.position
      // PluginBarApi only exposes the nominal widget size. Elysium's
      // actual bar window also includes its top inset and shadow.
      if (root.vertical)
        center.x = side === "right" ? 0 : window.width
      else
        center.y = side === "bottom" ? 0 : window.height
      return root.mapFromItem(window.contentItem, center.x, center.y)
    }
    x: edge.x
    y: edge.y
  }

  PopupCard {
    id: popup
    borderSpec: Border.flat(Qt.darker(Commons.Color.popups.border, 5), 2)
    // Reserve room for the angled shadow in this tightly sized PopupWindow.
    implicitWidth: contentWidth + 3
    implicitHeight: contentHeight + 5
    anchorItem: barEdge
    bar: root.bar
    owner: root
    open: root.opened
    padding: Math.round(Style.space(8) * root.deckScale)

    readonly property real horizontalContentInset: padding * 2
      + (typeof Border.left === "function" ? Border.left(borderSpec) : Border.top(borderSpec))
      + (typeof Border.right === "function" ? Border.right(borderSpec) : Border.bottom(borderSpec))

    contentWidth: popup.fittedContentWidth(Math.round(Style.space(330) * root.deckScale) + horizontalContentInset)
    contentHeight: popup.fittedContentHeight(Math.round(Style.space(336) * root.deckScale))

    // Keep the two-pixel dark outer edge and paint the accent inside it.
    Rectangle {
      Binding {
        target: deckLoader.parent.parent
        property: "anchors.rightMargin"
        value: 3
      }
      // PopupCard places its content holder directly inside the card.
      Binding {
        target: deckLoader.parent.parent
        property: "anchors.bottomMargin"
        value: 5
      }
      anchors.fill: parent
      anchors.margins: -popup.padding
      color: "transparent"
      border.width: 2
      border.color: Commons.Color.popups.border
      Rectangle {
        x: parent.width + 2; y: 3
        width: 3; height: parent.height - 1
        color: Qt.rgba(0, 0, 0, 0.5)
      }
      Rectangle {
        x: 1; y: parent.height + 2
        width: parent.width + 4; height: 5
        color: Qt.rgba(0, 0, 0, 0.5)
      }
    }

    Loader {
      id: deckLoader
      anchors.fill: parent
      active: root.opened || root.deckEverOpened
      source: "TpsDeck.qml"
      onLoaded: if (item) item.widget = root
    }
  }
}
