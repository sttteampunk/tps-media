import QtQuick
import "PadPaint.js" as PadPaint

// Tight recessed TP-7 pocket auto-aligned to platter tangent + matte pads
Item {
  id: pocket
  property real uiScale: 1.0
  property color fg: "white"
  property color accentColor: "white"
  property bool lightMode: false
  property bool interactive: true
  property bool shuffleSupported: false
  property bool shuffleOn: false
  property bool loopSupported: false
  property int loopMode: 0
  property real platterCenterX: 145.5 * uiScale
  property real platterCenterY: 157 * uiScale
  signal toggleShuffleRequested()
  signal cycleLoopRequested()

  width: Math.round(64 * uiScale)
  height: width

  readonly property real sc: width / 64.0
  readonly property real halfSpan: 13.75 * sc
  readonly property real tangentAngle: {
    var dx = (x + width / 2) - platterCenterX
    var dy = (y + height / 2) - platterCenterY
    if (dx * dx + dy * dy < 1) return -Math.PI / 4
    return Math.atan2(dy, dx) - Math.PI / 2
  }

  RecessedPocket {
    anchors.fill: parent
    angle: pocket.tangentAngle
    uiScale: pocket.sc
    halfSpan: 13.75
    pocketRadius: 14.2
    fgTint: pocket.fg
    isLight: pocket.lightMode
  }

  // Shuffle matte pad (bottom-left inside pocket)
  ModePadButton {
    z: 1
    x: Math.round(pocket.width / 2 - Math.cos(pocket.tangentAngle) * pocket.halfSpan - width / 2)
    y: Math.round(pocket.height / 2 - Math.sin(pocket.tangentAngle) * pocket.halfSpan - height / 2)
    glyphKind: "shuffle"
    interactive: pocket.interactive
    supported: pocket.shuffleSupported
    active: pocket.shuffleOn
    onTriggered: pocket.toggleShuffleRequested()
  }

  // Repeat matte pad (top-right inside pocket)
  ModePadButton {
    z: 1
    x: Math.round(pocket.width / 2 + Math.cos(pocket.tangentAngle) * pocket.halfSpan - width / 2)
    y: Math.round(pocket.height / 2 + Math.sin(pocket.tangentAngle) * pocket.halfSpan - height / 2)
    glyphKind: pocket.loopMode === 2 ? "repeatOne" : "repeat"
    interactive: pocket.interactive
    supported: pocket.loopSupported
    active: pocket.loopMode > 0
    onTriggered: pocket.cycleLoopRequested()
  }

  // Solid matte hardware pad with mathematically centered vector glyph
  component ModePadButton: Item {
    id: pad
    property string glyphKind: "shuffle"
    property bool interactive: true
    property bool supported: false
    property bool active: false
    signal triggered()

    width: Math.round(24 * pocket.uiScale)
    height: width
    opacity: supported ? 1.0 : 0.36

    Canvas {
      id: padCanvas
      anchors.fill: parent
      property string kind: pad.glyphKind
      property bool isActive: pad.active
      property bool isHovered: pad.interactive && pad.supported && padMouse.containsMouse
      property bool isPressed: pad.interactive && pad.supported && padMouse.pressed
      property color fgCol: pocket.fg
      property color accCol: pocket.accentColor
      property bool isLight: pocket.lightMode

      Component.onCompleted: requestPaint()
      onKindChanged: requestPaint()
      onIsActiveChanged: requestPaint()
      onIsHoveredChanged: requestPaint()
      onIsPressedChanged: requestPaint()
      onFgColChanged: requestPaint()
      onAccColChanged: requestPaint()
      onIsLightChanged: requestPaint()
      onWidthChanged: requestPaint()
      onHeightChanged: requestPaint()

      onPaint: {
        var ctx = getContext("2d")
        ctx.reset()
        var sc = Math.min(width, height) / 24.0
        if (sc <= 0) return

        ctx.save()
        ctx.scale(sc, sc)

        var cx = 12
        var cy = 12
        var r = 11.0
        const paint = PadPaint.paint(ctx, cx - r, 2 * r, fgCol, accCol, isLight, isActive, isHovered, isPressed)

        // 1. Subtle seated drop shadow inside the pocket
        ctx.beginPath()
        ctx.arc(cx + 0.5, cy + 0.7, r, 0, Math.PI * 2)
        ctx.fillStyle = paint.shadow
        ctx.fill()

        // 2. Solid matte circular cap
        ctx.beginPath()
        ctx.arc(cx, cy, r, 0, Math.PI * 2)
        ctx.fillStyle = paint.cap
        ctx.fill()

        // Subtle accent wash when active
        if (isActive) {
          ctx.beginPath()
          ctx.arc(cx, cy, r, 0, Math.PI * 2)
          ctx.fillStyle = paint.wash
          ctx.fill()
        }

        // 3. Soft directional cap chamfer
        ctx.beginPath()
        ctx.arc(cx, cy, r - 0.35, 0, Math.PI * 2)
        ctx.lineWidth = 0.85
        ctx.strokeStyle = paint.bevel
        ctx.stroke()

        // 4. Crisp centered vector glyph (slight press travel)
        ctx.save()
        if (isPressed) ctx.translate(0.3, 0.4)
        ctx.strokeStyle = paint.icon
        ctx.lineWidth = 1.3
        ctx.lineCap = "round"
        ctx.lineJoin = "round"

        if (kind === "shuffle") {
          ctx.beginPath()
          ctx.moveTo(7.2, 9.0)
          ctx.lineTo(9.1, 9.0)
          ctx.bezierCurveTo(11.5, 9.0, 12.1, 15.0, 14.5, 15.0)
          ctx.lineTo(16.4, 15.0)
          ctx.stroke()

          ctx.beginPath()
          ctx.moveTo(7.2, 15.0)
          ctx.lineTo(9.1, 15.0)
          ctx.bezierCurveTo(11.5, 15.0, 12.1, 9.0, 14.5, 9.0)
          ctx.lineTo(16.4, 9.0)
          ctx.stroke()

          ctx.beginPath()
          ctx.moveTo(14.9, 7.5)
          ctx.lineTo(16.7, 9.0)
          ctx.lineTo(14.9, 10.5)
          ctx.moveTo(14.9, 13.5)
          ctx.lineTo(16.7, 15.0)
          ctx.lineTo(14.9, 16.5)
          ctx.stroke()
        } else {
          ctx.beginPath()
          ctx.moveTo(7.6, 11.4)
          ctx.lineTo(7.6, 10.0)
          ctx.arcTo(7.6, 8.2, 9.4, 8.2, 1.8)
          ctx.lineTo(16.0, 8.2)
          ctx.stroke()

          ctx.beginPath()
          ctx.moveTo(14.6, 6.8)
          ctx.lineTo(16.3, 8.2)
          ctx.lineTo(14.6, 9.6)
          ctx.stroke()

          ctx.beginPath()
          ctx.moveTo(16.4, 12.6)
          ctx.lineTo(16.4, 14.0)
          ctx.arcTo(16.4, 15.8, 14.6, 15.8, 1.8)
          ctx.lineTo(8.0, 15.8)
          ctx.stroke()

          ctx.beginPath()
          ctx.moveTo(9.4, 14.4)
          ctx.lineTo(7.7, 15.8)
          ctx.lineTo(9.4, 17.2)
          ctx.stroke()

          if (kind === "repeatOne") {
            ctx.beginPath()
            ctx.lineWidth = 1.15
            ctx.moveTo(11.3, 11.0)
            ctx.lineTo(12.2, 10.4)
            ctx.lineTo(12.2, 13.6)
            ctx.moveTo(11.3, 13.6)
            ctx.lineTo(13.1, 13.6)
            ctx.stroke()
          }
        }
        ctx.restore()
        ctx.restore()
      }
    }

    MouseArea {
      id: padMouse
      anchors.fill: parent
      visible: pad.interactive
      enabled: pad.interactive && pad.supported
      hoverEnabled: true
      cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: pad.triggered()
    }
  }
}