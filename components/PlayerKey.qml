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
  required property real pulse
  required property bool bloom
  required property real uiScale

  onFgChanged: requestPaint()
  onAccentColorChanged: requestPaint()
  onLightModeChanged: requestPaint()
  onHoveredChanged: requestPaint()
  onPressedChanged: requestPaint()
  onSelectedChanged: requestPaint()
  onPlayingChanged: requestPaint()
  onPulseChanged: requestPaint()
  onBloomChanged: requestPaint()
  onUiScaleChanged: requestPaint()

  onPaint: {
    const ctx = getContext("2d")
    ctx.reset()
    ctx.scale(uiScale, uiScale)
    const w = 22.599
    const h = 21.6
    ctx.translate((width / uiScale - w) / 2, (height / uiScale - h) / 2)
    const paint = PadPaint.paint(ctx, 0, w, fg, accentColor, lightMode, selected, hovered, pressed)

    ctx.save()
    ctx.beginPath()
    ctx.roundedRect(0.5, 0.7, w, h, 2.7, 2.7)
    ctx.fillStyle = paint.shadow
    if (selected && bloom) {
      ctx.shadowColor = Qt.alpha(accentColor, pulse)
      ctx.shadowBlur = 2 * uiScale
    }
    ctx.fill()
    ctx.restore()

    ctx.beginPath()
    ctx.roundedRect(0, 0, w, h, 2.7, 2.7)
    ctx.fillStyle = paint.cap
    ctx.fill()
    if (selected) {
      ctx.fillStyle = paint.wash
      ctx.fill()
    }
    ctx.strokeStyle = paint.bevel
    ctx.lineWidth = 0.85
    ctx.stroke()

    ctx.beginPath()
    ctx.roundedRect(3.8745, 3.375, 14.85, 14.85, 1.35, 1.35)
    ctx.lineWidth = 0.6
    ctx.stroke()

    ctx.translate(w / 2, h / 2)
    if (pressed) ctx.translate(0.3, 0.4)
    ctx.font = "14px 'Noto Sans Runic'"
    ctx.textAlign = "center"
    ctx.fillStyle = playing ? accentColor : paint.icon
    ctx.fillText("ᚼ", 0, 5)
  }
}
