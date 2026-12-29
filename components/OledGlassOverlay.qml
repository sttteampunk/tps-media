import QtQuick
import qs.Commons as Commons

// TX-S dark cover glass. Bundled locally so the plugin can run on its own.
// The texture is static while the digits, graphs and meters underneath move.
Canvas {
  id: glass
  property real uiScale: 1
  property real radius: 4
  property color tintColor: Commons.Color.accent
  property bool scanlines: true
  property bool hovered: false
  property bool ready: false
  onPainted: ready = true
  onUiScaleChanged: requestPaint()
  onRadiusChanged: requestPaint()
  onTintColorChanged: requestPaint()
  onScanlinesChanged: requestPaint()
  onWidthChanged: requestPaint()
  onHeightChanged: requestPaint()
  onVisibleChanged: if (visible) requestPaint()

  onPaint: {
    const ctx = getContext("2d")
    ctx.reset()
    if (width <= 2 || height <= 2 || uiScale <= 0) return
    const px = 1 / uiScale
    const w = width * px, h = height * px
    const r = radius * px
    const spec = Qt.tint("white", Qt.alpha(tintColor, 0.42))
    const rim = Qt.tint("white", Qt.alpha(tintColor, 0.34))
    const bounce = Qt.tint("white", Qt.alpha(tintColor, 0.84))

    ctx.save()
    ctx.beginPath()
    const inner = Math.max(0, radius - 1)
    ctx.roundedRect(1, 1, width - 2, height - 2, inner, inner)
    ctx.clip()
    if (scanlines) {
      ctx.fillStyle = "rgba(16,17,19,0.28)"
      for (let y = 2; y < height - 1; y += 2)
        ctx.fillRect(1, y, width - 2, 1)
    }
    ctx.scale(uiScale, uiScale)

    // Project the whole pane onto the 32 degree gradient. A fixed-size
    // reflection would end abruptly on wide graphs and bar displays.
    const a = 32 * Math.PI / 180
    const dx = Math.sin(a), dy = Math.cos(a)
    const span = Math.max(1, (dx * w + dy * h) / 102)
    const cx = w * 0.44, cy = h * 0.48
    const sweep = ctx.createLinearGradient(cx - dx*34*span, cy - dy*34*span,
                                           cx + dx*22*span, cy + dy*22*span)
    sweep.addColorStop(0, Qt.alpha(spec, 0.077))
    sweep.addColorStop(0.36, Qt.alpha(spec, 0.0455))
    sweep.addColorStop(0.58, Qt.alpha(spec, 0.0315))
    sweep.addColorStop(0.78, Qt.alpha(spec, 0.007))
    sweep.addColorStop(1, Qt.alpha(spec, 0))
    ctx.fillStyle = sweep
    ctx.fillRect(0, 0, w, h)
    const glint = ctx.createRadialGradient(10, 3, 1, 10, 3, 36)
    glint.addColorStop(0, Qt.alpha(spec, 0.0595))
    glint.addColorStop(1, Qt.alpha(spec, 0))
    ctx.fillStyle = glint
    ctx.fillRect(0, 0, w, h)

    // Shade the reflections too. Keep the shadow clear of short labels.
    const depth = Math.min(7, h * 0.22)
    const top = ctx.createLinearGradient(0, px, 0, depth)
    top.addColorStop(0, "rgba(0,0,0,0.94)")
    top.addColorStop(1, "transparent")
    ctx.fillStyle = top
    ctx.fillRect(0, 0, w, depth)
    const left = ctx.createLinearGradient(px, 0, 7, 0)
    left.addColorStop(0, "rgba(0,0,0,0.82)")
    left.addColorStop(1, "transparent")
    ctx.fillStyle = left
    ctx.fillRect(0, 0, 7, h)

    const spill = ctx.createRadialGradient(w-1, h-1, 0.5, w-1, h-1, 10)
    spill.addColorStop(0, Qt.alpha(bounce, 0.077))
    spill.addColorStop(0.55, Qt.alpha(bounce, 0.022))
    spill.addColorStop(1, Qt.alpha(bounce, 0))
    ctx.fillStyle = spill
    ctx.fillRect(w-14, h-14, 14, 14)
    const x = w - 1.45, y = h - 1.45
    const arc = ctx.createRadialGradient(x, y, 0, x, y, 11)
    arc.addColorStop(0, Qt.alpha(bounce, 0.363))
    arc.addColorStop(0.45, Qt.alpha(bounce, 0.187))
    arc.addColorStop(0.82, Qt.alpha(bounce, 0.044))
    arc.addColorStop(1, Qt.alpha(bounce, 0))
    ctx.beginPath()
    ctx.moveTo(x, y - 11.5)
    ctx.arcTo(x, y, x - 11.5, y, Math.max(0.5, r - 0.95))
    ctx.lineTo(x - 11.5, y)
    ctx.strokeStyle = arc
    ctx.lineWidth = 1.3
    ctx.stroke()

    const lip = ctx.createLinearGradient(0, 0, w * 0.65, h * 0.85)
    lip.addColorStop(0, Qt.alpha(rim, 0.028))
    lip.addColorStop(0.42, Qt.alpha(rim, 0.035))
    lip.addColorStop(1, Qt.alpha(rim, 0))
    const cr = Math.max(0, r - px - 0.5)
    ctx.beginPath()
    ctx.roundedRect(1.5, 1.5, w - 3, h - 3, cr, cr)
    ctx.strokeStyle = lip
    ctx.lineWidth = 0.85
    ctx.stroke()
    ctx.restore()

    const edge = ctx.createLinearGradient(0, 0, width, height)
    edge.addColorStop(0, Qt.alpha(rim, 0.14))
    edge.addColorStop(0.32, Qt.alpha(rim, 0.16))
    edge.addColorStop(0.68, Qt.alpha(rim, 0.25))
    edge.addColorStop(1, Qt.alpha(bounce, 0.424))
    ctx.beginPath()
    ctx.roundedRect(0.5, 0.5, width - 1, height - 1, radius, radius)
    ctx.lineWidth = 1
    ctx.strokeStyle = edge
    ctx.stroke()
  }

  // Lightweight stationary hover glint lift (pure opacity animation, zero Canvas redraws)
  Rectangle {
    z: 1
    anchors.fill: parent
    anchors.margins: 1
    radius: Math.max(0, glass.radius - 1)
    opacity: glass.hovered ? 0.14 : 0.0
    Behavior on opacity { NumberAnimation { duration: Commons.Style.duration(160); easing.type: Easing.OutCubic } }
    gradient: Gradient {
      orientation: Gradient.Vertical
      GradientStop {
        position: 0.0
        color: Qt.rgba(
          0.58 + glass.tintColor.r * 0.42,
          0.58 + glass.tintColor.g * 0.42,
          0.58 + glass.tintColor.b * 0.42,
          1.0
        )
      }
      GradientStop { position: 0.65; color: "transparent" }
      GradientStop { position: 1.0; color: "transparent" }
    }
  }

  Rectangle {
    z: 2
    anchors.fill: parent
    radius: glass.radius
    color: "transparent"
    border.width: 1
    border.color: glass.tintColor
    opacity: glass.hovered ? 0.42 : 0.0
    Behavior on opacity { NumberAnimation { duration: Commons.Style.duration(160); easing.type: Easing.OutCubic } }
  }
}