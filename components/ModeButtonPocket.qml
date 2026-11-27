import QtQuick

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

  Canvas {
    id: pocketCanvas
    z: 0
    anchors.fill: parent
    property real angle: pocket.tangentAngle
    property color fgTint: pocket.fg
    property bool isLight: pocket.lightMode

    Component.onCompleted: requestPaint()
    onAngleChanged: requestPaint()
    onFgTintChanged: requestPaint()
    onIsLightChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    onPaint: {
      var ctx = getContext("2d")
      ctx.reset()
      var sc = Math.min(width, height) / 64.0
      if (sc <= 0) return

      var cx = 32
      var cy = 32
      var hs = 13.75
      var r = 14.2

      function stadiumPath(rad) {
        ctx.beginPath()
        ctx.arc(-hs, 0, rad, Math.PI / 2, -Math.PI / 2, false)
        ctx.arc(hs, 0, rad, -Math.PI / 2, Math.PI / 2, false)
        ctx.closePath()
      }

      ctx.save()
      ctx.scale(sc, sc)
      ctx.translate(cx, cy)
      ctx.rotate(angle)

      // 1. Quiet milled recess floor
      ctx.save()
      stadiumPath(r)
      ctx.clip()

      var floorGrad = ctx.createLinearGradient(0, -r, 0, r)
      if (isLight) {
        floorGrad.addColorStop(0.00, "rgba(0, 0, 0, 0.16)")
        floorGrad.addColorStop(0.45, "rgba(0, 0, 0, 0.09)")
        floorGrad.addColorStop(1.00, "rgba(0, 0, 0, 0.04)")
      } else {
        floorGrad.addColorStop(0.00, "rgba(0, 0, 0, 0.64)")
        floorGrad.addColorStop(0.55, "rgba(0, 0, 0, 0.42)")
        floorGrad.addColorStop(1.00, "rgba(0, 0, 0, 0.24)")
      }
      ctx.fillStyle = floorGrad
      ctx.fillRect(-64, -64, 128, 128)

      // 2. Soft inner drop shadow cast from upper-left milled wall
      var innerShadow = ctx.createLinearGradient(0, -r, 0, -r + 5)
      innerShadow.addColorStop(0.00, isLight ? "rgba(0, 0, 0, 0.24)" : "rgba(0, 0, 0, 0.78)")
      innerShadow.addColorStop(1.00, "rgba(0, 0, 0, 0.00)")
      stadiumPath(r - 0.5)
      ctx.lineWidth = 2.0
      ctx.strokeStyle = innerShadow
      ctx.stroke()

      ctx.restore()

      // 3. Restrained recessed lip contour
      var rimGrad = ctx.createLinearGradient(0, -r, 0, r)
      if (isLight) {
        rimGrad.addColorStop(0.00, "rgba(0, 0, 0, 0.24)")
        rimGrad.addColorStop(0.50, "rgba(0, 0, 0, 0.10)")
        rimGrad.addColorStop(1.00, "rgba(255, 255, 255, 0.78)")
      } else {
        rimGrad.addColorStop(0.00, "rgba(0, 0, 0, 0.52)")
        rimGrad.addColorStop(0.48, Qt.rgba(fgTint.r, fgTint.g, fgTint.b, 0.07))
        rimGrad.addColorStop(1.00, Qt.rgba(fgTint.r, fgTint.g, fgTint.b, 0.19))
      }
      stadiumPath(r)
      ctx.lineWidth = 0.9
      ctx.strokeStyle = rimGrad
      ctx.stroke()

      ctx.restore()
    }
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

        // 1. Subtle seated drop shadow inside the pocket
        ctx.beginPath()
        ctx.arc(cx + 0.5, cy + 0.7, r, 0, Math.PI * 2)
        ctx.fillStyle = isLight ? "rgba(0, 0, 0, 0.16)" : "rgba(0, 0, 0, 0.58)"
        ctx.fill()

        // 2. Solid matte circular cap
        var capGrad = ctx.createLinearGradient(cx - r, cy - r, cx + r, cy + r)
        if (isLight) {
          var topL = isPressed ? 196 : (isHovered ? 236 : 224)
          var botL = isPressed ? 182 : (isHovered ? 210 : 196)
          capGrad.addColorStop(0.0, "rgba(" + topL + "," + topL + "," + (topL + 2) + ",0.98)")
          capGrad.addColorStop(1.0, "rgba(" + botL + "," + botL + "," + (botL + 3) + ",0.98)")
        } else {
          var topD = isPressed ? 22 : (isHovered ? 44 : 34)
          var botD = isPressed ? 14 : (isHovered ? 26 : 19)
          capGrad.addColorStop(0.0, "rgba(" + topD + "," + topD + "," + (topD + 3) + ",0.98)")
          capGrad.addColorStop(1.0, "rgba(" + botD + "," + botD + "," + (botD + 2) + ",0.98)")
        }
        ctx.beginPath()
        ctx.arc(cx, cy, r, 0, Math.PI * 2)
        ctx.fillStyle = capGrad
        ctx.fill()

        // Subtle accent wash when active
        if (isActive) {
          ctx.beginPath()
          ctx.arc(cx, cy, r, 0, Math.PI * 2)
          ctx.fillStyle = Qt.rgba(accCol.r, accCol.g, accCol.b, isLight ? 0.14 : 0.12)
          ctx.fill()
        }

        // 3. Soft directional cap chamfer
        var bevelGrad = ctx.createLinearGradient(cx - r, cy - r, cx + r, cy + r)
        if (isLight) {
          bevelGrad.addColorStop(0.0, "rgba(255, 255, 255, 0.85)")
          bevelGrad.addColorStop(0.55, "rgba(0, 0, 0, 0.08)")
          bevelGrad.addColorStop(1.0, "rgba(0, 0, 0, 0.24)")
        } else if (isActive) {
          bevelGrad.addColorStop(0.0, Qt.rgba(accCol.r, accCol.g, accCol.b, 0.42))
          bevelGrad.addColorStop(0.55, Qt.rgba(accCol.r, accCol.g, accCol.b, 0.12))
          bevelGrad.addColorStop(1.0, "rgba(0, 0, 0, 0.48)")
        } else {
          bevelGrad.addColorStop(0.0, isHovered ? "rgba(255, 255, 255, 0.24)" : "rgba(255, 255, 255, 0.15)")
          bevelGrad.addColorStop(0.55, "rgba(255, 255, 255, 0.03)")
          bevelGrad.addColorStop(1.0, "rgba(0, 0, 0, 0.50)")
        }
        ctx.beginPath()
        ctx.arc(cx, cy, r - 0.35, 0, Math.PI * 2)
        ctx.lineWidth = 0.85
        ctx.strokeStyle = bevelGrad
        ctx.stroke()

        // 4. Crisp centered vector glyph (slight press travel)
        ctx.save()
        if (isPressed) ctx.translate(0.3, 0.4)
        var iconAlpha = isActive ? 1.0 : (isHovered ? 0.95 : 0.78)
        var ic = isActive ? accCol : fgCol
        ctx.strokeStyle = Qt.rgba(ic.r, ic.g, ic.b, iconAlpha)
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