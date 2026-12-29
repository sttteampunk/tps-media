import QtQuick
import "PadPaint.js" as PadPaint

// Elysium key geometry with the same finish as the shuffle and repeat pads.
Canvas {
  required property color fg
  required property color accentColor
  required property bool lightMode
  required property bool hovered
  required property bool pressed
  required property bool selected
  required property bool playing
  readonly property bool down: selected || pressed
  required property real uiScale

  onFgChanged: requestPaint()
  onAccentColorChanged: requestPaint()
  onLightModeChanged: requestPaint()
  onHoveredChanged: requestPaint()
  onDownChanged: requestPaint()
  onPlayingChanged: requestPaint()
  onUiScaleChanged: requestPaint()

  onPaint: {
    const ctx = getContext("2d")
    ctx.reset()
    ctx.scale(uiScale, uiScale)
    const w = 22.599
    const h = 21.6
    ctx.translate((width / uiScale - w) / 2, (height / uiScale - h) / 2)
    const paint = PadPaint.paint(ctx, 0, w, fg, accentColor, lightMode, false, hovered && !down, down)

    if (!down) {
      ctx.beginPath()
      ctx.roundedRect(0.5, 0.7, w, h, 2.7, 2.7)
      ctx.fillStyle = paint.shadow
      ctx.fill()
    }

    // Seat the key below the rail lip and reverse its bevel when held down.
    if (down) ctx.translate(0, 1)
    ctx.beginPath()
    ctx.roundedRect(0, 0, w, h, 2.7, 2.7)
    ctx.fillStyle = paint.cap
    ctx.fill()
    if (down) {
      const inset = ctx.createLinearGradient(0, 0, w, h)
      inset.addColorStop(0, "rgba(0,0,0,0.65)")
      inset.addColorStop(0.55, "rgba(0,0,0,0.15)")
      inset.addColorStop(1, Qt.rgba(1,1,1, lightMode ? 0.70 : 0.18))
      ctx.strokeStyle = inset
    } else {
      ctx.strokeStyle = paint.bevel
    }
    ctx.lineWidth = 0.85
    ctx.stroke()

    ctx.beginPath()
    ctx.roundedRect(3.8745, 3.375, 14.85, 14.85, 1.35, 1.35)
    ctx.lineWidth = 0.6
    ctx.stroke()

    ctx.translate(w / 2, h / 2)
    ctx.font = "14px 'Noto Sans Runic'"
    ctx.textAlign = "center"
    ctx.fillStyle = down ? Qt.alpha(fg, 0.46) : playing ? accentColor : paint.icon
    ctx.fillText("ᚼ", 0, 5)
  }
}
