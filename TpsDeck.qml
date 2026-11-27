import QtQuick
import QtQuick.Effects
import Quickshell.Services.Mpris
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "TpsModel.js" as TpsModel
import "components"

Item {
  id: deck

  property var widget: null

  // Keep fixed hardware orientation regardless of locale RTL setting.
  LayoutMirroring.enabled: false
  LayoutMirroring.childrenInherit: true

  // ---- Native resolution-independent UI scale (baseline 315x336) ----
  readonly property real uiScale: (width > 0 && height > 0)
    ? Math.max(0.5, Math.min(width / 315.0, height / 336.0))
    : 1.0
  function s(v) { return Math.round(v * uiScale) }
  function sf(v) { return v * uiScale }

  readonly property var bar: widget ? widget.bar : null
  readonly property var player: widget ? widget.activePlayer : null
  readonly property var players: widget ? widget.sourcePlayers : []
  readonly property bool isPlaying: !!(widget && widget.isPlaying)
  readonly property bool popupOpen: !!(widget && widget.opened)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  // Configurable options inherited from BarWidget / shell.json
  readonly property bool bpmMode: !!(widget && widget.platterSpeedMode === "bpm")
  readonly property real platterSpeed: widget ? widget.platterSpeed : 200
  readonly property real platterHoverSpeed: widget ? widget.platterHoverSpeed : 96
  readonly property real detectedBpm: widget ? widget.detectedBpm : 0
  readonly property color fg: widget ? widget.barFg : Commons.Color.bar.text
  readonly property color accentColor: Commons.Color.accent
  readonly property bool isLightTheme: !!(widget && widget.isLightTheme)
  readonly property real accentLuma: 0.2126 * accentColor.r + 0.7152 * accentColor.g + 0.0722 * accentColor.b
  readonly property real accentChroma: Math.max(accentColor.r, accentColor.g, accentColor.b) - Math.min(accentColor.r, accentColor.g, accentColor.b)
  readonly property bool accentBloomAllowed: !isLightTheme || accentLuma >= 0.36 || (accentChroma >= 0.32 && accentLuma >= 0.20)

  // OLED keeps phosphor bloom in light mode (pitch-black hardware OLED with white text);
  // accent elements bloom in light mode only when accentColor is bright/vivid enough to avoid dark soot.
  readonly property bool bloomOled: !!(widget && widget.bloomOled)
  readonly property bool bloomFaders: !!(widget && widget.bloomFaders && accentBloomAllowed)
  readonly property bool bloomProgress: !!(widget && widget.bloomProgress && accentBloomAllowed)
  readonly property bool bloomRail: !!(widget && widget.bloomRail && accentBloomAllowed)

  // ---- Pure BPM clock for active rail LED pulse (only runs in BPM mode while popup is open & playing) ----
  property real bpmLedLevel: 1.0
  readonly property bool bpmClockActive: deck.popupOpen
    && deck.isPlaying
    && deck.bpmMode
    && deck.detectedBpm >= 30
    && deck.detectedBpm <= 300
  readonly property int bpmPeriodMs: bpmClockActive
    ? Math.max(200, Math.min(2000, Math.round(60000 / deck.detectedBpm)))
    : 500

  onBpmClockActiveChanged: {
    if (!bpmClockActive) {
      bpmBeatAnim.stop()
      bpmResetAnim.restart()
    } else {
      bpmResetAnim.stop()
    }
  }

  Timer {
    id: bpmBeatTimer
    running: deck.bpmClockActive
    repeat: true
    triggeredOnStart: true
    interval: deck.bpmPeriodMs
    onTriggered: {
      bpmResetAnim.stop()
      bpmBeatAnim.restart()
    }
  }

  SequentialAnimation {
    id: bpmBeatAnim
    NumberAnimation {
      target: deck
      property: "bpmLedLevel"
      to: 1.0
      duration: 40
      easing.type: Easing.OutQuad
    }
    NumberAnimation {
      target: deck
      property: "bpmLedLevel"
      to: 0.40
      duration: Math.max(110, Math.round(deck.bpmPeriodMs * 0.72))
      easing.type: Easing.OutCubic
    }
  }

  NumberAnimation {
    id: bpmResetAnim
    target: deck
    property: "bpmLedLevel"
    to: 1.0
    duration: Style.duration(160)
    easing.type: Easing.OutCubic
  }

  readonly property bool oledScanlines: !!(widget && widget.oledScanlines)
  readonly property string hubFinish: widget ? widget.hubFinish : "auto"
  readonly property bool hubLightMode: hubFinish === "silver" ? true : (hubFinish === "black" ? false : isLightTheme)

  readonly property real bloomShadowOpacity: widget ? widget.bloomShadowOpacity : 0.85
  readonly property real bloomShadowBlurTight: widget ? widget.bloomShadowBlurTight : 0.66
  readonly property real bloomShadowBlurWide: widget ? widget.bloomShadowBlurWide : 0.72
  readonly property real bloomShadowScaleSolid: widget ? widget.bloomShadowScaleSolid : 1.0

  readonly property color innerBg: isLightTheme ? Qt.rgba(0, 0, 0, 0.07) : Qt.rgba(0, 0, 0, 0.32)
  readonly property color borderNormal: Util.alpha(fg, isLightTheme ? 0.20 : 0.24)

  // Pitch-black hardware OLED palette (matches real Silver TP-7 on light themes)
  readonly property color oledBg: isLightTheme ? Qt.rgba(0.05, 0.05, 0.06, 0.94) : Qt.rgba(0, 0, 0, 0.42)
  readonly property color oledFg: isLightTheme ? Qt.rgba(0.95, 0.95, 0.96, 1.0) : fg

  readonly property real cornerRad: Style.cornerRadius
  readonly property real smallRad: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, Math.max(2, s(4))) : 0

  // ---- Platter physics & angular scrub state ----
  property real platterAngle: 0
  property real platterVelocity: 0
  property bool platterHovered: false
  property bool hubHovered: false
  property bool scrubbing: false
  property real scrubStartAngle: 0
  property real scrubPosition: 0
  property real pendingSeekSeconds: -1

  // In BPM mode: 1 full spin per 4 beats (BPM * 1.5 deg/s), hover slowdown off.
  readonly property real activePlaySpeed: bpmMode && detectedBpm > 0 ? (detectedBpm * 1.5) : platterSpeed
  readonly property real targetVelocity: !isPlaying ? 0 : (!bpmMode && platterHovered ? platterHoverSpeed : activePlaySpeed)

  // Used for displaying 'live' instead of long timestamp on OLED screen.
  readonly property real trackLength: widget ? widget.trackLength : 0
  readonly property bool isLive: !!(widget && widget.isLive)
  readonly property bool isLongTrack: !isLive && trackLength >= 3600
  readonly property real shownPosition: scrubbing ? scrubPosition : (widget ? widget.displayPosition : 0)
  readonly property real progressFraction: !isLive && trackLength > 0 ? Util.clamp(shownPosition / trackLength, 0, 1) : 0

  FrameAnimation {
    running: deck.popupOpen && !deck.scrubbing
      && (deck.targetVelocity > 0 || deck.platterVelocity > 0.2 || Math.abs(deck.platterVelocity - deck.targetVelocity) > 0.2)
    onTriggered: {
      var target = deck.targetVelocity
      var rate = target < deck.platterVelocity ? 6.0 : 4.2
      var alpha = Math.min(1, frameTime * rate)
      deck.platterVelocity = deck.platterVelocity + (target - deck.platterVelocity) * alpha
      if (target === 0 && deck.platterVelocity < 0.2) deck.platterVelocity = 0
      deck.platterAngle = (deck.platterAngle + deck.platterVelocity * frameTime) % 360
      if (deck._cachedSnapshot && deck.player && String(deck.player.trackTitle || "") === deck._rawTrackTitle) {
        deck._cachedSnapshot.angle = deck.platterAngle
      }
    }
  }

  Timer {
    id: seekThrottleTimer
    interval: 120
    repeat: false
    onTriggered: {
      if (deck.pendingSeekSeconds >= 0 && deck.widget) {
        deck.widget.seekToSeconds(deck.pendingSeekSeconds)
        deck.pendingSeekSeconds = -1
      }
    }
  }

  // ---- Hyprland-style 2D rolling strip (vertical: players, horizontal: tracks) ----
  readonly property int rollGap: s(6)
  readonly property int slotPitchX: mainWidth + rollGap
  readonly property int slotPitchY: bezelHeight + rollGap
  property int liveSlotX: 0
  property int liveSlotY: 0
  property real stripScrollX: 0
  property real stripScrollY: 0
  property bool rollAnimEnabled: true
  property var ghostCards: []
  property int _ghostSerial: 0
  property bool _manualSwitchInFlight: false
  property string _cachedPlayerKey: ""
  property int _cachedPlayerIndex: 0
  property string _rawTrackTitle: ""
  property string _cachedTrackTitle: ""
  property string _cachedTrackArtist: ""
  property var _cachedSnapshot: null
  property int _pendingTrackDir: 0
  property real _pendingTrackDirAt: 0
  property real _lastTrackSlideAt: 0

  Behavior on stripScrollX {
    enabled: deck.rollAnimEnabled
    NumberAnimation {
      duration: Style.duration(400)
      easing.type: Easing.OutQuint
    }
  }

  Behavior on stripScrollY {
    enabled: deck.rollAnimEnabled
    NumberAnimation {
      duration: Style.duration(400)
      easing.type: Easing.OutQuint
    }
  }

  function currentLineText(p) {
    if (!p) return "NO MEDIA"
    var artist = String(p.trackArtist || "").trim()
    var title = String(p.trackTitle || "").trim()
    if (artist && title) return artist + " - " + title
    return title || artist || TpsModel.playerAppLabel(p)
  }

  function playerIndexInList(p) {
    if (!p) return -1
    var key = TpsModel.playerKey(p)
    for (var i = 0; i < players.length; i++) {
      if (TpsModel.playerKey(players[i]) === key) return i
    }
    return -1
  }

  function captureSnapshot() {
    var p = deck.player
    if (!p) return null
    return {
      appLabel: TpsModel.shortDiscLabel(p),
      lineText: currentLineText(p),
      shownPos: deck.shownPosition,
      trackLen: deck.trackLength,
      isLong: deck.isLongTrack,
      progress: deck.progressFraction,
      artUrl: p.trackArtUrl ? String(p.trackArtUrl) : "",
      angle: deck.platterAngle,
      shuffleSupported: deck.shuffleSupported,
      shuffleOn: deck.shuffleOn,
      loopSupported: deck.loopSupported,
      loopMode: deck.loopMode,
      canSwitch: deck.players.length > 1,
      isLive: deck.isLive
    }
  }

  function syncCachedPlayer() {
    _cachedPlayerKey = player ? TpsModel.playerKey(player) : ""
    _cachedPlayerIndex = playerIndexInList(player)
    _rawTrackTitle = player ? String(player.trackTitle || "") : ""
    _cachedTrackTitle = _rawTrackTitle.trim()
    _cachedTrackArtist = player ? String(player.trackArtist || "").trim() : ""
    _cachedSnapshot = captureSnapshot()
  }

  function refreshCachedLiveState() {
    if (!popupOpen || !_cachedSnapshot || !player) return
    if (TpsModel.playerKey(player) !== _cachedPlayerKey) return
    if (String(player.trackTitle || "") !== _rawTrackTitle) return
    _cachedSnapshot.shownPos = shownPosition
    _cachedSnapshot.trackLen = trackLength
    _cachedSnapshot.isLong = isLongTrack
    _cachedSnapshot.progress = progressFraction
    _cachedSnapshot.angle = platterAngle
    _cachedSnapshot.isLive = isLive
  }

  function clearRollImmediately() {
    rollCleanupTimer.stop()
    rollAnimEnabled = false
    ghostCards = []
    liveSlotX = 0
    liveSlotY = 0
    stripScrollX = 0
    stripScrollY = 0
    Qt.callLater(function() { deck.rollAnimEnabled = true })
  }

  function pushRoll(axis, direction, snap) {
    if (!popupOpen || !snap || Style.reduceMotion) return
    var dir = direction < 0 ? -1 : 1
    _ghostSerial += 1
    var entry = {
      uid: _ghostSerial,
      slotX: liveSlotX,
      slotY: liveSlotY,
      appLabel: snap.appLabel,
      lineText: snap.lineText,
      shownPos: snap.shownPos,
      trackLen: snap.trackLen,
      isLong: snap.isLong,
      progress: snap.progress,
      artUrl: snap.artUrl,
      angle: snap.angle,
      shuffleSupported: snap.shuffleSupported,
      shuffleOn: snap.shuffleOn,
      loopSupported: snap.loopSupported,
      loopMode: snap.loopMode,
      canSwitch: snap.canSwitch,
      isLive: snap.isLive
    }
    var nextGhosts = ghostCards.slice(-5)
    nextGhosts.push(entry)
    ghostCards = nextGhosts

    rollAnimEnabled = true
    if (axis === "x") {
      liveSlotX = liveSlotX + dir
      stripScrollX = liveSlotX * slotPitchX
    } else {
      liveSlotY = liveSlotY + dir
      stripScrollY = liveSlotY * slotPitchY
    }
    rollCleanupTimer.restart()
  }

  function switchByStep(delta) {
    if (!widget || players.length < 2) return
    var snap = captureSnapshot()
    _manualSwitchInFlight = true
    _pendingTrackDir = 0
    pushRoll("y", delta >= 0 ? 1 : -1, snap)
    widget.stepPlayer(delta)
    _manualSwitchInFlight = false
    syncCachedPlayer()
  }

  function switchToPlayer(targetPlayer) {
    if (!widget || !targetPlayer) return
    var targetKey = TpsModel.playerKey(targetPlayer)
    var currentKey = player ? TpsModel.playerKey(player) : ""
    if (!targetKey || targetKey === currentKey) return

    var curIdx = playerIndexInList(player)
    var dstIdx = playerIndexInList(targetPlayer)
    var dir = (dstIdx >= 0 && curIdx >= 0 && dstIdx < curIdx) ? -1 : 1
    var snap = captureSnapshot()
    _manualSwitchInFlight = true
    _pendingTrackDir = 0
    pushRoll("y", dir, snap)
    widget.selectPlayerTransfer(targetPlayer)
    _manualSwitchInFlight = false
    syncCachedPlayer()
  }

  function requestTrackStep(dir) {
    if (!widget) return
    _pendingTrackDir = dir < 0 ? -1 : 1
    _pendingTrackDirAt = Date.now()
    if (dir < 0) widget.previousTrack()
    else widget.nextTrack()
  }

  function handleTrackChange(allowArtistOnly) {
    var key = player ? TpsModel.playerKey(player) : ""
    if (!key || key !== _cachedPlayerKey) {
      syncCachedPlayer()
      return
    }
    var nextTitle = String(player.trackTitle || "").trim()
    var nextArtist = String(player.trackArtist || "").trim()

    // Don't wipe the outgoing snapshot if the player briefly clears metadata mid-skip
    if (nextTitle === "" && nextArtist === "" && _cachedTrackTitle !== "") return

    var now = Date.now()
    var hasPendingDir = _pendingTrackDir !== 0 && (now - _pendingTrackDirAt) < 1800
    var titleChanged = nextTitle !== "" && _cachedTrackTitle !== "" && nextTitle !== _cachedTrackTitle
    var artistOnlySkip = allowArtistOnly && hasPendingDir && (now - _lastTrackSlideAt) > 600
      && nextArtist !== "" && _cachedTrackArtist !== "" && nextArtist !== _cachedTrackArtist

    if (popupOpen && _cachedSnapshot && (titleChanged || artistOnlySkip)) {
      var dir = hasPendingDir ? _pendingTrackDir : 1
      _pendingTrackDir = 0
      _lastTrackSlideAt = now

      var outSnap = _cachedSnapshot
      if (scrubbing) {
        seekThrottleTimer.stop()
        pendingSeekSeconds = -1
        scrubbing = false
      }
      pushRoll("x", dir, outSnap)
      platterAngle = 0
      if (widget && typeof widget.beginTrackReset === "function") widget.beginTrackReset()
    }
    syncCachedPlayer()
  }

  Timer {
    id: rollCleanupTimer
    interval: Style.duration(440)
    repeat: false
    onTriggered: deck.clearRollImmediately()
  }

  Component.onCompleted: syncCachedPlayer()

  onShownPositionChanged: refreshCachedLiveState()

  onPopupOpenChanged: {
    if (!popupOpen) {
      platterHovered = false
      hubHovered = false
      _pendingTrackDir = 0
      clearRollImmediately()
    } else {
      syncCachedPlayer()
    }
  }

  onPlayerChanged: {
    var nextKey = player ? TpsModel.playerKey(player) : ""
    _pendingTrackDir = 0
    if (!_manualSwitchInFlight && popupOpen && _cachedSnapshot && nextKey && _cachedPlayerKey && nextKey !== _cachedPlayerKey) {
      var nextIdx = playerIndexInList(player)
      var dir = (nextIdx >= 0 && _cachedPlayerIndex >= 0 && nextIdx < _cachedPlayerIndex) ? -1 : 1
      pushRoll("y", dir, _cachedSnapshot)
    }
    syncCachedPlayer()
  }

  Connections {
    target: deck.player
    function onTrackTitleChanged() { deck.handleTrackChange(false) }
    function onTrackArtistChanged() { deck.handleTrackChange(true) }
    function onTrackArtUrlChanged() {
      if (!deck.player) return
      var curTitle = String(deck.player.trackTitle || "")
      if (curTitle !== "" && curTitle !== deck._rawTrackTitle) {
        deck.handleTrackChange(false)
      } else if (deck._cachedSnapshot && !deck._cachedSnapshot.artUrl && deck.player.trackArtUrl) {
        deck._cachedSnapshot.artUrl = String(deck.player.trackArtUrl)
      }
    }
  }

  // ---- Inline floating tooltip inside deck (for rail pills & volume fader) ----
  property string hoverTipText: ""
  property real hoverTipX: 0
  property real hoverTipY: 0
  property bool hoverTipVisible: false

  function showDeckTip(item, text, preferRight) {
    if (!item || !text) { hoverTipVisible = false; return }
    var pt = item.mapToItem(deck, preferRight ? item.width + s(8) : item.width / 2, item.height / 2)
    hoverTipText = text
    var estW = Math.min(s(220), text.length * sf(7) + s(18))
    var rawX = preferRight ? pt.x : (pt.x - estW / 2)
    var rawY = preferRight ? (pt.y - s(12)) : (pt.y - item.height / 2 - s(28))
    hoverTipX = Util.clamp(rawX, s(4), Math.max(s(4), deck.width - estW - s(4)))
    hoverTipY = Util.clamp(rawY, s(4), Math.max(s(4), deck.height - s(28)))
    hoverTipVisible = true
  }

  function hideDeckTip() {
    hoverTipVisible = false
  }

  // ---- Shuffle & Loop capability helpers ----
  readonly property bool shuffleSupported: !!(player && player.shuffleSupported === true)
  readonly property bool shuffleOn: !!(player && player.shuffle === true)
  readonly property bool loopSupported: !!(player && player.loopSupported === true)
  readonly property int loopMode: {
    if (!player || player.loopState === undefined || player.loopState === null) return 0
    if (typeof MprisLoopState !== "undefined") {
      if (player.loopState === MprisLoopState.Track) return 2
      if (player.loopState === MprisLoopState.Playlist) return 1
      return 0
    }
    return Number(player.loopState) || 0
  }

  function toggleShuffle() {
    if (!shuffleSupported || !player) return
    try { player.shuffle = !player.shuffle } catch (e) {}
  }

  function cycleLoop() {
    if (!loopSupported || !player) return
    try {
      if (typeof MprisLoopState !== "undefined") {
        if (loopMode === 0) player.loopState = MprisLoopState.Playlist
        else if (loopMode === 1) player.loopState = MprisLoopState.Track
        else player.loopState = MprisLoopState.None
      } else {
        player.loopState = (loopMode + 1) % 3
      }
    } catch (e) {}
  }

  // ---- Scaled layout geometry ----
  readonly property int railWidth: s(16)
  readonly property int railGap: s(8)
  readonly property int bottomRowHeight: s(44)
  readonly property int rowGap: s(8)
  readonly property int bezelHeight: Math.max(s(200), height - bottomRowHeight - rowGap)
  readonly property int mainX: railWidth + railGap
  readonly property int mainWidth: Math.max(s(200), width - mainX)

  // =========================================================================
  // LEFT PLAYER RAIL (bleed padding + true vertical alpha fade mask)
  // =========================================================================
  Item {
    id: railContainer
    readonly property int bleed: deck.s(8)
    readonly property int fadePx: deck.s(28)
    readonly property real maxScroll: Math.max(0, railFlick.contentHeight - railFlick.height)
    readonly property bool needsFade: maxScroll > 1
    readonly property real topFade: needsFade ? Util.clamp(railFlick.contentY / Math.max(1, bleed), 0, 1) : 0
    readonly property real bottomFade: needsFade ? Util.clamp((maxScroll - railFlick.contentY) / Math.max(1, bleed), 0, 1) : 0
    readonly property real bleedFrac: Math.min(0.15, bleed / Math.max(1, height))
    readonly property real fadeEndFrac: Math.min(0.45, (bleed + fadePx) / Math.max(1, height))

    x: -bleed
    y: -bleed
    width: deck.railWidth + bleed * 2
    height: deck.bezelHeight + bleed * 2
    clip: true

    Rectangle {
      id: railMask
      anchors.fill: parent
      visible: false
      layer.enabled: railContainer.needsFade
      layer.smooth: true
      gradient: Gradient {
        orientation: Gradient.Vertical
        GradientStop { position: 0.00; color: Qt.rgba(1, 1, 1, 1.0 - railContainer.topFade) }
        GradientStop { position: railContainer.bleedFrac; color: Qt.rgba(1, 1, 1, 1.0 - railContainer.topFade) }
        GradientStop { position: railContainer.fadeEndFrac; color: "white" }
        GradientStop { position: 1.0 - railContainer.fadeEndFrac; color: "white" }
        GradientStop { position: 1.0 - railContainer.bleedFrac; color: Qt.rgba(1, 1, 1, 1.0 - railContainer.bottomFade) }
        GradientStop { position: 1.00; color: Qt.rgba(1, 1, 1, 1.0 - railContainer.bottomFade) }
      }
    }

    Flickable {
      id: railFlick
      anchors.fill: parent
      contentWidth: width
      contentHeight: railColumn.implicitHeight
      boundsBehavior: Flickable.StopAtBounds
      flickableDirection: Flickable.VerticalFlick
      interactive: contentHeight > height

      layer.enabled: railContainer.needsFade
      layer.smooth: true
      layer.effect: MultiEffect {
        autoPaddingEnabled: false
        maskEnabled: true
        maskSource: railMask
        maskThresholdMin: 0.5
        maskSpreadAtMin: 1.0
      }

      Column {
        id: railColumn
        width: deck.railWidth
        anchors.horizontalCenter: parent.horizontalCenter
        topPadding: railContainer.bleed
        bottomPadding: railContainer.bleed
        spacing: deck.s(5)

        Repeater {
          model: deck.players

          Item {
            id: pill
            required property var modelData
            readonly property bool isCurrent: !!deck.player && !!modelData
              && TpsModel.playerKey(deck.player) === TpsModel.playerKey(modelData)
            readonly property bool isBgPlaying: !isCurrent && !!modelData && !!modelData.isPlaying
            readonly property string tipLabel: {
              if (!modelData) return ""
              var app = TpsModel.playerAppLabel(modelData)
              var trk = TpsModel.tooltipLabel(modelData)
              return trk ? (app + " — " + trk) : app
            }

            width: deck.railWidth
            height: deck.s(28)
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.horizontalCenterOffset: deck.s(1)

            // Translucent glass key matching transport buttons (neutral 1px border)
            Rectangle {
              id: pillBody
              z: 0
              anchors.fill: parent
              radius: deck.smallRad
              color: pillMouse.validHover && pillMouse.pressed
                ? Util.alpha(deck.fg, 0.14)
                : (pillMouse.validHover ? Util.alpha(deck.fg, 0.08) : deck.innerBg)
              border.width: 1
              border.color: pillMouse.validHover
                ? Util.alpha(deck.fg, deck.isLightTheme ? 0.34 : 0.38)
                : deck.borderNormal

              Behavior on color { ColorAnimation { duration: Style.duration(100) } }
              Behavior on border.color { ColorAnimation { duration: Style.duration(100) } }
            }

            // Phosphor bloom behind the circular LED (pulses with BPM clock on active player)
            MultiEffect {
              z: 1
              anchors.fill: pillLed
              scale: pillLed.scale
              visible: deck.bloomRail && (pill.isCurrent || pill.isBgPlaying)
              source: pillLed
              autoPaddingEnabled: true
              shadowEnabled: true
              shadowHorizontalOffset: 0
              shadowVerticalOffset: 0
              shadowColor: deck.accentColor
              shadowOpacity: pill.isCurrent
                ? (deck.bloomShadowOpacity * (0.35 + 0.65 * deck.bpmLedLevel))
                : (deck.bloomShadowOpacity * 0.45)
              blurMax: Math.max(8, deck.s(12))
              shadowBlur: deck.bloomShadowBlurWide
              shadowScale: deck.bloomShadowScaleSolid
            }

            // Unified subpixel-centered circular LED across all three player states
            Canvas {
              id: pillLed
              z: 2
              anchors.fill: parent
              opacity: pill.isCurrent ? deck.bpmLedLevel : 1.0
              scale: pill.isCurrent ? (0.88 + 0.12 * deck.bpmLedLevel) : 1.0

              property bool isActive: pill.isCurrent
              property bool isBg: pill.isBgPlaying
              property color ledCol: deck.accentColor
              property real pausedAlpha: pillMouse.validHover ? 0.36 : (deck.isLightTheme ? 0.22 : 0.18)
              property real scaleFactor: deck.uiScale

              Behavior on pausedAlpha { NumberAnimation { duration: Style.duration(120) } }

              Component.onCompleted: requestPaint()
              onIsActiveChanged: requestPaint()
              onIsBgChanged: requestPaint()
              onLedColChanged: requestPaint()
              onPausedAlphaChanged: if (!isActive && !isBg) requestPaint()
              onScaleFactorChanged: requestPaint()
              onWidthChanged: requestPaint()
              onHeightChanged: requestPaint()

              onPaint: {
                var ctx = getContext("2d")
                ctx.reset()
                if (width <= 2 || height <= 2) return
                var sc = scaleFactor > 0 ? scaleFactor : 1.0
                var cx = width / 2
                var cy = height / 2
                var r = Math.max(2.5, 3.5 * sc)

                ctx.beginPath()
                ctx.arc(cx, cy, r, 0, Math.PI * 2)
                var g = ctx.createRadialGradient(cx, cy, 0, cx, cy, r)
                if (isActive) {
                  g.addColorStop(0.00, Qt.rgba(ledCol.r, ledCol.g, ledCol.b, 1.00))
                  g.addColorStop(0.58, Qt.rgba(ledCol.r, ledCol.g, ledCol.b, 0.92))
                  g.addColorStop(1.00, Qt.rgba(ledCol.r, ledCol.g, ledCol.b, 0.22))
                } else if (isBg) {
                  g.addColorStop(0.00, Qt.rgba(ledCol.r, ledCol.g, ledCol.b, 0.56))
                  g.addColorStop(0.58, Qt.rgba(ledCol.r, ledCol.g, ledCol.b, 0.46))
                  g.addColorStop(1.00, Qt.rgba(ledCol.r, ledCol.g, ledCol.b, 0.10))
                } else {
                  g.addColorStop(0.00, Qt.rgba(ledCol.r, ledCol.g, ledCol.b, pausedAlpha))
                  g.addColorStop(0.58, Qt.rgba(ledCol.r, ledCol.g, ledCol.b, pausedAlpha * 0.90))
                  g.addColorStop(1.00, Qt.rgba(ledCol.r, ledCol.g, ledCol.b, pausedAlpha * 0.22))
                }
                ctx.fillStyle = g
                ctx.fill()
              }
            }

            MouseArea {
              id: pillMouse
              z: 3
              anchors.fill: parent
              hoverEnabled: true
              readonly property bool validHover: containsMouse && !inHiddenBleed(mouseY)
              cursorShape: validHover ? Qt.PointingHandCursor : Qt.ArrowCursor

              function inHiddenBleed(my) {
                var pt = mapToItem(railContainer, 0, my)
                if (railContainer.topFade > 0.5 && pt.y < railContainer.bleed) return true
                if (railContainer.bottomFade > 0.5 && pt.y > railContainer.height - railContainer.bleed) return true
                return false
              }

              onValidHoverChanged: {
                if (validHover) deck.showDeckTip(pill, pill.tipLabel, true)
                else deck.hideDeckTip()
              }
              onClicked: function(mouse) {
                if (!inHiddenBleed(mouse.y)) deck.switchToPlayer(pill.modelData)
              }
            }
          }
        }
      }
    }

    WheelHandler {
      acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
      onWheel: function(event) {
        if (railFlick.contentHeight <= railFlick.height) return
        var nextY = railFlick.contentY - event.angleDelta.y * 0.4
        railFlick.contentY = Util.clamp(nextY, 0, railFlick.contentHeight - railFlick.height)
      }
    }
  }

  // =========================================================================
  // ROLLING VIEWPORT FOR THE ENTIRE BORDERED MAIN BEZEL
  // =========================================================================
  Item {
    id: mainBezelViewport
    x: deck.mainX
    y: 0
    width: deck.mainWidth
    height: deck.bezelHeight
    clip: true

    Item {
      id: rollStrip
      x: -deck.stripScrollX
      y: -deck.stripScrollY
      width: parent.width
      height: parent.height

      Repeater {
        model: deck.ghostCards

        SnapshotBezelCard {
          required property var modelData
          snap: modelData
          x: modelData.slotX * deck.slotPitchX
          y: modelData.slotY * deck.slotPitchY
          width: deck.mainWidth
          height: deck.bezelHeight
          uiScale: deck.uiScale
          fg: deck.fg
          accentColor: deck.accentColor
          innerBg: deck.innerBg
          borderNormal: deck.borderNormal
          oledBg: deck.oledBg
          oledFg: deck.oledFg
          isLightTheme: deck.isLightTheme
          hubLightMode: deck.hubLightMode
          bloomOled: deck.bloomOled
          fontFamily: deck.fontFamily
          cornerRad: deck.cornerRad
          smallRad: deck.smallRad
        }
      }

      Rectangle {
        id: mainBezel
        x: deck.liveSlotX * deck.slotPitchX
        y: deck.liveSlotY * deck.slotPitchY
        width: deck.mainWidth
        height: deck.bezelHeight
        radius: deck.cornerRad
        color: deck.innerBg
        border.width: 1
        border.color: deck.borderNormal

        // ---- Static TP-S wordmark ----
        Text {
          x: deck.s(12)
          y: deck.s(10)
          text: "TP-S"
          textFormat: Text.PlainText
          color: deck.fg
          opacity: 0.88
          font.family: deck.fontFamily
          font.pixelSize: Math.max(11, deck.s(16))
          font.letterSpacing: deck.sf(1.2)
        }

        // ---- Compact OLED Display Box (bloom -> CRT scanlines -> glass sheen) ----
        Rectangle {
          id: oledBox
          anchors.top: parent.top
          anchors.right: parent.right
          anchors.topMargin: deck.s(8)
          anchors.rightMargin: deck.s(8)
          width: deck.s(84)
          height: deck.s(34)
          radius: deck.smallRad
          color: deck.oledBg
          border.width: 0

          readonly property string lineText: deck.currentLineText(deck.player)

          TextMetrics {
            id: titleMetrics
            font.family: deck.fontFamily
            font.pixelSize: Math.max(8, deck.s(10))
            font.bold: true
            text: oledBox.lineText
          }

          // Pass 1: Kitty-matched zero-offset phosphor glow behind OLED glyphs
          MultiEffect {
            z: 0
            anchors.fill: oledContent
            visible: deck.bloomOled
            source: oledContent
            autoPaddingEnabled: true
            shadowEnabled: true
            shadowHorizontalOffset: 0
            shadowVerticalOffset: 0
            shadowColor: deck.oledFg
            shadowOpacity: deck.bloomShadowOpacity
            blurMax: Math.max(10, deck.s(14))
            shadowBlur: deck.bloomShadowBlurTight
          }

          // Sharp OLED marquee + timestamp layer
          Item {
            id: oledContent
            z: 1
            anchors.fill: parent

            Item {
              id: marqueeClip
              anchors.top: parent.top
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.topMargin: deck.s(3)
              anchors.leftMargin: deck.s(6)
              anchors.rightMargin: deck.s(6)
              height: deck.s(14)
              clip: true

              readonly property int gapWidth: deck.s(24)
              readonly property bool needsScroll: titleMetrics.advanceWidth > width

              Text {
                visible: !marqueeClip.needsScroll
                anchors.verticalCenter: parent.verticalCenter
                text: oledBox.lineText
                textFormat: Text.PlainText
                color: deck.oledFg
                font.family: deck.fontFamily
                font.pixelSize: Math.max(8, deck.s(10))
                font.bold: true
              }

              Rectangle {
                id: marqueeMask
                anchors.fill: parent
                visible: false
                layer.enabled: true
                layer.smooth: true
                gradient: Gradient {
                  orientation: Gradient.Horizontal
                  GradientStop { position: 0.00; color: "transparent" }
                  GradientStop { position: 0.06; color: "white" }
                  GradientStop { position: 0.72; color: "white" }
                  GradientStop { position: 0.88; color: Qt.rgba(1, 1, 1, 0.35) }
                  GradientStop { position: 1.00; color: "transparent" }
                }
              }

              Item {
                id: marqueeSource
                anchors.fill: parent
                clip: true
                visible: false
                layer.enabled: marqueeClip.needsScroll
                layer.smooth: true

                Row {
                  id: marqueeRow
                  spacing: marqueeClip.gapWidth
                  height: parent.height
                  x: 0

                  Text {
                    id: primaryLabel
                    text: oledBox.lineText
                    textFormat: Text.PlainText
                    color: deck.oledFg
                    font.family: deck.fontFamily
                    font.pixelSize: Math.max(8, deck.s(10))
                    font.bold: true
                    anchors.verticalCenter: parent.verticalCenter
                  }

                  Text {
                    text: oledBox.lineText
                    textFormat: Text.PlainText
                    color: deck.oledFg
                    font.family: deck.fontFamily
                    font.pixelSize: Math.max(8, deck.s(10))
                    font.bold: true
                    anchors.verticalCenter: parent.verticalCenter
                  }

                  NumberAnimation on x {
                    running: deck.popupOpen && marqueeClip.needsScroll && !Style.reduceMotion
                    loops: Animation.Infinite
                    from: 0
                    to: -(primaryLabel.implicitWidth + marqueeClip.gapWidth)
                    duration: Style.duration(Math.max(4200, Math.round((primaryLabel.implicitWidth + marqueeClip.gapWidth) * (34 / deck.uiScale))))
                    easing.type: Easing.Linear
                    onRunningChanged: if (!running) marqueeRow.x = 0
                  }
                }
              }

              MultiEffect {
                anchors.fill: parent
                visible: marqueeClip.needsScroll
                source: marqueeSource
                maskEnabled: true
                maskSource: marqueeMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1.0
              }
            }

            Row {
              anchors.bottom: parent.bottom
              anchors.left: parent.left
              anchors.bottomMargin: deck.s(3)
              anchors.leftMargin: deck.s(6)
              spacing: 0

              Text {
                visible: !deck.isLive && (!deck.isLongTrack || deck.scrubbing)
                text: TpsModel.formatTime(deck.shownPosition)
                textFormat: Text.PlainText
                color: deck.oledFg
                font.family: deck.fontFamily
                font.pixelSize: Math.max(8, deck.s(10))
              }

              Text {
                visible: !deck.isLive && !deck.isLongTrack && deck.trackLength > 0
                text: "/" + TpsModel.formatTime(deck.trackLength)
                textFormat: Text.PlainText
                color: Util.alpha(deck.oledFg, deck.bloomOled ? 0.34 : 0.50)
                font.family: deck.fontFamily
                font.pixelSize: Math.max(8, deck.s(10))
              }

              Text {
                visible: !deck.isLive && deck.isLongTrack && !deck.scrubbing
                text: TpsModel.formatTime(deck.trackLength)
                textFormat: Text.PlainText
                color: Util.alpha(deck.oledFg, deck.bloomOled ? 0.38 : 0.55)
                font.family: deck.fontFamily
                font.pixelSize: Math.max(8, deck.s(10))
              }

              Text {
                visible: deck.isLive
                text: "live"
                textFormat: Text.PlainText
                color: Util.alpha(deck.oledFg, deck.bloomOled ? 0.34 : 0.50)
                font.family: deck.fontFamily
                font.pixelSize: Math.max(8, deck.s(10))
              }
            }
          }

          // Pass 2: Subtle physical-pixel Kitty CRT scanlines slicing over OLED text & bloom
          Canvas {
            id: oledScanlineOverlay
            z: 2
            anchors.fill: parent
            anchors.margins: 1
            visible: deck.oledScanlines
            Component.onCompleted: if (visible) requestPaint()
            onVisibleChanged: if (visible) requestPaint()
            onWidthChanged: if (visible) requestPaint()
            onHeightChanged: if (visible) requestPaint()
            onPaint: {
              var ctx = getContext("2d")
              ctx.reset()
              ctx.fillStyle = "rgba(0, 0, 0, 0.24)"
              for (var row = 1; row < height; row += 2) {
                ctx.fillRect(0, row, width, 1)
              }
            }
          }

          // Pass 3: Stationary recessed OLED cover-glass sheen + directional rim
          OledGlassOverlay {
            z: 3
            anchors.fill: parent
            uiScale: deck.uiScale
            radius: deck.smallRad
            hovered: oledMouse.containsMouse
            tintColor: deck.accentColor
            lightMode: deck.isLightTheme
          }

          MouseArea {
            id: oledMouse
            z: 4
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: if (deck.widget) deck.widget.focusActivePlayer()
          }
        }

        // ---- Previous / Next Player transfer triangles ----
        Item {
          id: prevPlayerBtn
          x: deck.s(8)
          y: Math.round(platter.y + platter.height / 2 - deck.s(84) - height / 2)
          width: deck.s(20)
          height: deck.s(20)
          opacity: deck.players.length > 1 ? (prevPlayerMouse.containsMouse ? 1.0 : 0.78) : 0.25

          Text {
            anchors.centerIn: parent
            text: "▲"
            textFormat: Text.PlainText
            color: deck.fg
            font.family: deck.fontFamily
            font.pixelSize: Math.max(8, deck.s(10))
          }

          MouseArea {
            id: prevPlayerMouse
            anchors.fill: parent
            enabled: deck.players.length > 1
            hoverEnabled: true
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: deck.switchByStep(-1)
          }
        }

        Item {
          id: nextPlayerBtn
          x: deck.s(8)
          y: Math.round(platter.y + platter.height / 2 + deck.s(84) - height / 2)
          width: deck.s(20)
          height: deck.s(20)
          opacity: deck.players.length > 1 ? (nextPlayerMouse.containsMouse ? 1.0 : 0.78) : 0.25

          Text {
            anchors.centerIn: parent
            text: "▼"
            textFormat: Text.PlainText
            color: deck.fg
            font.family: deck.fontFamily
            font.pixelSize: Math.max(8, deck.s(10))
          }

          MouseArea {
            id: nextPlayerMouse
            anchors.fill: parent
            enabled: deck.players.length > 1
            hoverEnabled: true
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: deck.switchByStep(1)
          }
        }

        // ===================================================================
        // SPINNING PLATTER (scaled from 242px baseline, TP-7 split seam)
        // ===================================================================
        Item {
          id: platter
          readonly property int diameter: deck.s(242)
          width: diameter
          height: diameter
          x: Math.round((mainBezel.width - width) / 2)
          y: deck.s(36)

          // Full-ring phosphor bloom (accent default, fg during scrub)
          MultiEffect {
            z: 5
            anchors.fill: progressRing
            visible: deck.bloomProgress && !(deck.isLightTheme && deck.scrubbing)
            source: progressRing
            autoPaddingEnabled: true
            shadowEnabled: true
            shadowHorizontalOffset: 0
            shadowVerticalOffset: 0
            shadowColor: deck.scrubbing ? deck.fg : deck.accentColor
            shadowOpacity: deck.bloomShadowOpacity
            blurMax: Math.max(12, deck.s(18))
            shadowBlur: deck.bloomShadowBlurTight
          }

          Canvas {
            id: progressRing
            anchors.fill: parent
            z: 6

            property real frac: deck.progressFraction
            property color ringFg: deck.fg
            property color ringAccent: deck.accentColor
            property bool activeScrub: deck.scrubbing
            property bool ringBloom: deck.bloomProgress
            onFracChanged: requestPaint()
            onRingFgChanged: requestPaint()
            onRingAccentChanged: requestPaint()
            onActiveScrubChanged: requestPaint()
            onRingBloomChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onVisibleChanged: if (visible) requestPaint()

            onPaint: {
              var ctx = getContext("2d")
              ctx.reset()
              if (width <= 4 || height <= 4) return
              var sc = deck.uiScale
              var cx = width / 2
              var cy = height / 2
              var r = width / 2 - 1.5 * sc
              var lineW = (activeScrub ? 2.2 : 1.6) * sc

              // 1. Draw progress arc first so both ends can be feathered cleanly
              if (frac > 0.002) {
                var start = -Math.PI / 2
                var fullCircle = Math.PI * 2
                var tailPx = 4.0 * sc * Util.clamp(frac / 0.015, 0, 1)
                var tailAngle = Math.min((1.0 - frac) * fullCircle, tailPx / r)
                var tipEnd = start + fullCircle * frac + tailAngle
                var arcSpan = tipEnd - start
                var tipFade = Util.clamp((1.0 - frac) / 0.05, 0, 1)

                ctx.save()
                ctx.beginPath()
                ctx.arc(cx, cy, r, start, tipEnd)
                ctx.lineWidth = lineW
                ctx.lineCap = "round"
                var c = activeScrub ? ringFg : ringAccent
                ctx.strokeStyle = Qt.rgba(c.r, c.g, c.b, 0.92)
                ctx.stroke()

                if (tipFade > 0.01) {
                  var capPad = (lineW * 1.2) / r

                  // Leading tip fade (longer, softer lightpipe falloff)
                  var fadeAngle = Math.min(arcSpan * 0.65, (14.0 * sc + tailPx) / r)
                  if (fadeAngle > 0.002) {
                    var fadeStart = tipEnd - fadeAngle
                    var clipEnd = Math.min(tipEnd + capPad, start + fullCircle)
                    var x0 = cx + Math.cos(fadeStart) * r
                    var y0 = cy + Math.sin(fadeStart) * r
                    var x1 = cx + Math.cos(tipEnd) * r
                    var y1 = cy + Math.sin(tipEnd) * r

                    ctx.save()
                    ctx.beginPath()
                    ctx.moveTo(cx, cy)
                    ctx.arc(cx, cy, r + lineW * 2.5, fadeStart, clipEnd)
                    ctx.closePath()
                    ctx.clip()

                    ctx.globalCompositeOperation = "destination-out"
                    var eraseGrad = ctx.createLinearGradient(x0, y0, x1, y1)
                    eraseGrad.addColorStop(0.00, "rgba(0, 0, 0, 0.0)")
                    eraseGrad.addColorStop(0.52, "rgba(0, 0, 0, " + (0.58 * tipFade).toFixed(3) + ")")
                    eraseGrad.addColorStop(1.00, "rgba(0, 0, 0, " + tipFade.toFixed(3) + ")")
                    ctx.fillStyle = eraseGrad
                    ctx.fillRect(0, 0, width, height)
                    ctx.restore()
                  }

                  // Beginning point fade (shorter, tighter feather at 12 o'clock)
                  var startFadeAngle = Math.min(arcSpan * 0.35, (7.0 * sc) / r)
                  if (startFadeAngle > 0.002) {
                    var startCapEdge = start - (lineW * 0.6) / r
                    var startFadeEnd = start + startFadeAngle
                    var sx0 = cx + Math.cos(startCapEdge) * r
                    var sy0 = cy + Math.sin(startCapEdge) * r
                    var sx1 = cx + Math.cos(startFadeEnd) * r
                    var sy1 = cy + Math.sin(startFadeEnd) * r

                    ctx.save()
                    ctx.beginPath()
                    ctx.moveTo(cx, cy)
                    ctx.arc(cx, cy, r + lineW * 2.5, start - capPad, startFadeEnd)
                    ctx.closePath()
                    ctx.clip()

                    ctx.globalCompositeOperation = "destination-out"
                    var startGrad = ctx.createLinearGradient(sx0, sy0, sx1, sy1)
                    startGrad.addColorStop(0.00, "rgba(0, 0, 0, " + tipFade.toFixed(3) + ")")
                    startGrad.addColorStop(0.42, "rgba(0, 0, 0, " + (0.38 * tipFade).toFixed(3) + ")")
                    startGrad.addColorStop(1.00, "rgba(0, 0, 0, 0.0)")
                    ctx.fillStyle = startGrad
                    ctx.fillRect(0, 0, width, height)
                    ctx.restore()
                  }
                }
                ctx.restore()
              }

              // 2. Paint recessed platter guide rings strictly behind the progress arc
              ctx.save()
              ctx.globalCompositeOperation = "destination-over"

              ctx.beginPath()
              ctx.arc(cx, cy, r, 0, Math.PI * 2)
              ctx.lineWidth = Math.max(1.0, 1.0 * sc)
              ctx.strokeStyle = Qt.rgba(ringFg.r, ringFg.g, ringFg.b, ringBloom ? 0.20 : 0.30)
              ctx.stroke()

              ctx.beginPath()
              ctx.arc(cx, cy, r - 2.5 * sc, 0, Math.PI * 2)
              ctx.lineWidth = Math.max(0.75, 0.75 * sc)
              ctx.strokeStyle = Qt.rgba(ringFg.r, ringFg.g, ringFg.b, ringBloom ? 0.09 : 0.14)
              ctx.stroke()

              ctx.restore()
            }
          }

          Item {
            id: rotatingDisc
            anchors.fill: parent
            anchors.margins: deck.s(3)
            rotation: deck.platterAngle

            // Smooth anti-aliased tilted square album cover
            Rectangle {
              width: Math.round(parent.width * 0.26)
              height: width
              x: Math.round(parent.width * 0.295 - width / 2)
              y: Math.round(parent.height * 0.295 - height / 2)
              rotation: 45
              antialiasing: true
              layer.enabled: true
              layer.smooth: true
              color: deck.isLightTheme ? Qt.rgba(0, 0, 0, 0.12) : Qt.rgba(0, 0, 0, 0.5)
              border.width: 1
              border.color: Util.alpha(deck.fg, 0.25)
              clip: true

              Image {
                id: coverImg
                anchors.fill: parent
                anchors.margins: 1
                source: deck.player && deck.player.trackArtUrl ? deck.player.trackArtUrl : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
                smooth: true
                mipmap: true
                sourceSize: Qt.size(Math.max(96, Math.round(parent.width * 2)), Math.max(96, Math.round(parent.height * 2)))
                visible: source != ""
                opacity: status === Image.Ready ? 1.0 : 0.0
                Behavior on opacity {
                  NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
                }
              }

              Text {
                anchors.centerIn: parent
                visible: !coverImg.source || coverImg.status === Image.Error
                text: "󰝚"
                color: Util.alpha(deck.fg, 0.45)
                font.family: deck.fontFamily
                font.pixelSize: Math.max(14, deck.s(20))
              }
            }

            // Split radial seam matching scaled gap around centerHub
            Item {
              anchors.centerIn: parent
              width: parent.width - deck.s(14)
              height: Math.max(2, deck.s(2))
              rotation: -45

              readonly property real innerGap: deck.s(7)
              readonly property real segLen: Math.max(0, (width - centerHub.width) / 2 - innerGap)

              Rectangle {
                x: 0
                anchors.verticalCenter: parent.verticalCenter
                width: parent.segLen
                height: Math.max(1, Math.round(deck.uiScale))
                antialiasing: true
                color: Util.alpha(deck.fg, 0.35)
              }

              Rectangle {
                x: parent.width - width
                anchors.verticalCenter: parent.verticalCenter
                width: parent.segLen
                height: Math.max(1, Math.round(deck.uiScale))
                antialiasing: true
                color: Util.alpha(deck.fg, 0.35)
              }
            }

            Text {
              text: TpsModel.shortDiscLabel(deck.player)
              textFormat: Text.PlainText
              color: Util.alpha(deck.fg, 0.52)
              font.family: deck.fontFamily
              font.pixelSize: Math.max(7, deck.s(9))
              font.bold: true
              font.letterSpacing: deck.sf(1.4)
              rotation: 45
              x: Math.round(parent.width * 0.695 - width / 2)
              y: Math.round(parent.height * 0.695 - height / 2)
            }
          }

          MetalHub {
            id: centerHub
            z: 2
            anchors.centerIn: parent
            uiScale: deck.uiScale
            angle: deck.platterAngle
            hovered: deck.hubHovered
            tintColor: deck.accentColor
            lightMode: deck.hubLightMode
          }

          MouseArea {
            id: jogArea
            z: 7
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: deck.scrubbing
              ? Qt.ClosedHandCursor
              : (deck.hubHovered
                  ? Qt.PointingHandCursor
                  : (deck.platterHovered && deck.player && deck.player.canSeek ? Qt.OpenHandCursor : Qt.ArrowCursor))

            function angleAt(mx, my) {
              return Math.atan2(my - height / 2, mx - width / 2)
            }

            function updateHover(mx, my) {
              var dx = mx - width / 2
              var dy = my - height / 2
              var d2 = dx * dx + dy * dy
              var hubR = centerHub.width / 2
              deck.platterHovered = d2 <= (width * width / 4)
              deck.hubHovered = d2 <= (hubR * hubR)
            }

            onEntered: updateHover(mouseX, mouseY)
            onExited: {
              deck.platterHovered = false
              deck.hubHovered = false
            }

            onPressed: function(mouse) {
              var dx = mouse.x - width / 2
              var dy = mouse.y - height / 2
              var dist = Math.sqrt(dx * dx + dy * dy)
              if (dist > width / 2) { mouse.accepted = false; return }
              if (dist <= centerHub.width / 2) {
                if (deck.widget) deck.widget.togglePlayPause()
                return
              }
              if (!deck.player || !deck.player.canSeek) return
              deck.scrubbing = true
              deck.scrubStartAngle = angleAt(mouse.x, mouse.y)
              deck.scrubPosition = deck.widget ? deck.widget.displayPosition : 0
              deck.pendingSeekSeconds = -1
            }

            onPositionChanged: function(mouse) {
              updateHover(mouse.x, mouse.y)
              if (!deck.scrubbing) return
              var cur = angleAt(mouse.x, mouse.y)
              var delta = cur - deck.scrubStartAngle
              while (delta > Math.PI) delta -= Math.PI * 2
              while (delta < -Math.PI) delta += Math.PI * 2
              deck.scrubStartAngle = cur

              deck.platterAngle = (deck.platterAngle + delta * 180 / Math.PI) % 360
              var secDelta = (delta / (Math.PI * 2)) * 30.0
              var len = deck.trackLength
              var nextPos = deck.scrubPosition + secDelta
              deck.scrubPosition = len > 0 ? Util.clamp(nextPos, 0, len) : Math.max(0, nextPos)
              deck.pendingSeekSeconds = deck.scrubPosition
              if (!seekThrottleTimer.running) seekThrottleTimer.start()
            }

            onReleased: {
              if (!deck.scrubbing) return
              seekThrottleTimer.stop()
              if (deck.pendingSeekSeconds >= 0 && deck.widget) {
                deck.widget.seekToSeconds(deck.pendingSeekSeconds)
              }
              deck.pendingSeekSeconds = -1
              deck.scrubbing = false
            }

            onCanceled: {
              seekThrottleTimer.stop()
              deck.pendingSeekSeconds = -1
              deck.scrubbing = false
            }
          }
        }

        // ---- Shuffle & Repeat inside machined TP-7 diagonal pocket ----
        ModeButtonPocket {
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          anchors.rightMargin: deck.s(2)
          anchors.bottomMargin: deck.s(2)
          uiScale: deck.uiScale
          fg: deck.fg
          accentColor: deck.accentColor
          lightMode: deck.isLightTheme
          platterCenterX: platter.x + platter.width / 2
          platterCenterY: platter.y + platter.height / 2
          interactive: true
          shuffleSupported: deck.shuffleSupported
          shuffleOn: deck.shuffleOn
          loopSupported: deck.loopSupported
          loopMode: deck.loopMode
          onToggleShuffleRequested: deck.toggleShuffle()
          onCycleLoopRequested: deck.cycleLoop()
        }
      }
    }
  }

  // =========================================================================
  // BOTTOM ROW: Transport Icon Buttons + Dual Optical Faders
  // =========================================================================
  Item {
    id: bottomRow
    x: deck.mainX
    y: deck.bezelHeight + deck.rowGap
    width: deck.mainWidth
    height: deck.bottomRowHeight

    readonly property int faderAreaWidth: deck.s(46)
    readonly property int btnGap: deck.s(6)
    readonly property int btnWidth: Math.floor((width - faderAreaWidth - btnGap * 2) / 3)

    TransportButton {
      x: 0
      width: bottomRow.btnWidth
      height: bottomRow.height
      glyph: "󰒮"
      enabled: !!(deck.player && deck.player.canGoPrevious)
      onTriggered: deck.requestTrackStep(-1)
    }

    TransportButton {
      x: bottomRow.btnWidth + bottomRow.btnGap
      width: bottomRow.btnWidth
      height: bottomRow.height
      glyph: deck.isPlaying ? "󰏤" : "󰐊"
      glyphSize: Math.max(12, deck.s(18))
      enabled: !!(deck.player && (deck.player.canTogglePlaying || deck.player.canPlay || deck.player.canPause))
      onTriggered: if (deck.widget) deck.widget.togglePlayPause()
    }

    TransportButton {
      x: (bottomRow.btnWidth + bottomRow.btnGap) * 2
      width: bottomRow.btnWidth
      height: bottomRow.height
      glyph: "󰒭"
      enabled: !!(deck.player && deck.player.canGoNext)
      onTriggered: deck.requestTrackStep(1)
    }

    Item {
      id: dualBars
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      width: bottomRow.faderAreaWidth

      readonly property int grooveWidth: Math.max(2, deck.s(3))
      readonly property int grooveHeight: height - deck.s(2)
      readonly property real grooveRadius: Math.min(deck.cornerRad, grooveWidth / 2)
      readonly property int ribStep: Math.max(3, deck.s(4))
      readonly property color unlitSlotColor: deck.isLightTheme ? Qt.rgba(0, 0, 0, 0.16) : Util.alpha(deck.fg, 0.12)
      readonly property string unlitRibColor: deck.isLightTheme ? "rgba(0, 0, 0, 0.24)" : "rgba(0, 0, 0, 0.62)"
      readonly property string litRibColor: deck.accentLuma < 0.35 ? "rgba(255, 255, 255, 0.22)" : "rgba(0, 0, 0, 0.26)"

      // Exact integer-aligned horizontal geometry for the 3-piece milled 70% hairline
      readonly property int crosshairY: deck.s(1) + Math.round(grooveHeight * 0.30)
      readonly property int crosshairGap: Math.max(2, deck.s(2))
      readonly property int crosshairWing: Math.max(4, deck.s(6))
      readonly property color crosshairColor: Util.alpha(deck.fg, deck.isLightTheme ? 0.28 : 0.30)
      readonly property int volSlotLeft: volHit.x + volHit.slotX
      readonly property int volSlotRight: volSlotLeft + grooveWidth
      readonly property int cavaSlotLeft: cavaHit.x + cavaHit.slotX
      readonly property int cavaSlotRight: cavaSlotLeft + grooveWidth

      // Signature TP-7 engraved 70% calibration hairline (3 milled segments around the slits)
      Rectangle {
        z: 0
        x: dualBars.volSlotLeft - dualBars.crosshairGap - dualBars.crosshairWing
        y: dualBars.crosshairY
        width: dualBars.crosshairWing
        height: 1
        color: dualBars.crosshairColor
      }

      Rectangle {
        z: 0
        x: dualBars.volSlotRight + dualBars.crosshairGap
        y: dualBars.crosshairY
        width: Math.max(1, dualBars.cavaSlotLeft - dualBars.crosshairGap - x)
        height: 1
        color: dualBars.crosshairColor
      }

      Rectangle {
        z: 0
        x: dualBars.cavaSlotRight + dualBars.crosshairGap
        y: dualBars.crosshairY
        width: dualBars.crosshairWing
        height: 1
        color: dualBars.crosshairColor
      }

      // Interactive hybrid volume lightpipe
      OpticalFader {
        id: volHit
        z: 1
        x: deck.s(5)
        y: deck.s(1)
        width: deck.s(17)
        height: dualBars.grooveHeight
        uiScale: deck.uiScale
        level: deck.widget && !deck.widget.currentMuted ? deck.widget.currentVolume : 0
        fillOpacity: deck.widget && deck.widget.currentMuted ? 0.35 : 1.0
        grooveWidth: dualBars.grooveWidth
        grooveRadius: dualBars.grooveRadius
        ribStep: dualBars.ribStep
        accentColor: deck.accentColor
        unlitSlotColor: dualBars.unlitSlotColor
        unlitRibColor: dualBars.unlitRibColor
        litRibColor: dualBars.litRibColor
        bloomEnabled: deck.bloomFaders
        bloomShadowOpacity: deck.bloomShadowOpacity
        bloomShadowBlurWide: deck.bloomShadowBlurWide
        bloomShadowScaleSolid: deck.bloomShadowScaleSolid

        MouseArea {
          id: volMouse
          z: 5
          anchors.fill: parent
          hoverEnabled: true
          acceptedButtons: Qt.LeftButton | Qt.RightButton
          cursorShape: Qt.PointingHandCursor

          function applyFromY(my) {
            if (!deck.widget) return
            var frac = Util.clamp(1.0 - (my / height), 0, 1)
            deck.widget.setVolume(frac)
            showVolTip()
          }

          function showVolTip() {
            if (!deck.widget) return
            var pct = Math.round(deck.widget.currentVolume * 100)
            var label = deck.widget.currentMuted ? ("Muted (" + pct + "%)") : (pct + "%")
            deck.showDeckTip(volHit, label, false)
          }

          onEntered: showVolTip()
          onExited: if (!pressed) deck.hideDeckTip()
          onPressed: function(mouse) {
            if (mouse.button === Qt.RightButton) {
              if (deck.widget) deck.widget.toggleMute()
              showVolTip()
            } else {
              applyFromY(mouse.y)
            }
          }
          onPositionChanged: function(mouse) {
            if (pressed && (mouse.buttons & Qt.LeftButton)) applyFromY(mouse.y)
          }
          onReleased: if (!containsMouse) deck.hideDeckTip()
          onWheel: function(wheel) {
            if (!deck.widget) return
            var w = Util.wheelSteps(deck.widget.wheelAccumulator, wheel.angleDelta.y)
            deck.widget.wheelAccumulator = w.remainder
            if (w.steps !== 0) {
              deck.widget.adjustVolumeBySteps(w.steps)
              showVolTip()
            }
          }
        }
      }

      // Single-column live cava lightpipe
      OpticalFader {
        id: cavaHit
        z: 1
        x: deck.s(24)
        y: deck.s(1)
        width: deck.s(17)
        height: dualBars.grooveHeight
        uiScale: deck.uiScale
        level: deck.widget && deck.isPlaying ? deck.widget.cavaLevel : 0
        smoothLevel: true
        grooveWidth: dualBars.grooveWidth
        grooveRadius: dualBars.grooveRadius
        ribStep: dualBars.ribStep
        accentColor: deck.accentColor
        unlitSlotColor: dualBars.unlitSlotColor
        unlitRibColor: dualBars.unlitRibColor
        litRibColor: dualBars.litRibColor
        bloomEnabled: deck.bloomFaders
        bloomShadowOpacity: deck.bloomShadowOpacity
        bloomShadowBlurWide: deck.bloomShadowBlurWide
        bloomShadowScaleSolid: deck.bloomShadowScaleSolid
      }
    }
  }

  // ---- Floating deck tooltip bubble ----
  BorderSurface {
    id: deckTooltip
    z: 100
    x: Math.round(deck.hoverTipX)
    y: Math.round(deck.hoverTipY)
    visible: opacity > 0.01
    opacity: deck.hoverTipVisible ? 1.0 : 0.0
    implicitWidth: Math.min(deck.s(220), tipLabel.implicitWidth + deck.s(16))
    implicitHeight: tipLabel.implicitHeight + deck.s(10)
    color: Commons.Color.tooltip.background
    borderSpec: Border.surfaceSpec("tooltip", "border", Commons.Color.tooltip.border, 1)
    radius: deck.smallRad

    Behavior on opacity { NumberAnimation { duration: Style.duration(110) } }

    Text {
      id: tipLabel
      anchors.centerIn: parent
      width: Math.min(implicitWidth, deck.s(204))
      text: deck.hoverTipText
      textFormat: Text.PlainText
      elide: Text.ElideRight
      color: Commons.Color.tooltip.text
      font.family: deck.fontFamily
      font.pixelSize: Style.font.caption
    }
  }

  // ---- Equal-width hardware transport button ----
  component TransportButton: Rectangle {
    id: tBtn
    property string glyph: ""
    property int glyphSize: Math.max(11, deck.s(16))
    property bool enabled: true
    signal triggered()

    radius: deck.cornerRad
    color: tMouse.pressed && enabled
      ? Util.alpha(deck.fg, 0.16)
      : (tMouse.containsMouse && enabled ? Util.alpha(deck.fg, 0.09) : deck.innerBg)
    border.width: 1
    border.color: tMouse.containsMouse && enabled ? Util.alpha(deck.fg, 0.45) : deck.borderNormal
    opacity: enabled ? 1.0 : 0.35

    Behavior on color { ColorAnimation { duration: Style.duration(100) } }

    Text {
      anchors.centerIn: parent
      text: tBtn.glyph
      textFormat: Text.PlainText
      color: deck.fg
      font.family: deck.fontFamily
      font.pixelSize: tBtn.glyphSize
    }

    MouseArea {
      id: tMouse
      anchors.fill: parent
      enabled: tBtn.enabled
      hoverEnabled: true
      cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: tBtn.triggered()
    }
  }
}