import QtQuick

// Shared milled bezel for the player rail and shuffle/repeat controls.
// The span and radius are in unscaled design pixels.
Canvas {
  required property real angle
  required property real uiScale
  required property real halfSpan
  required property real pocketRadius
  property real cornerRadius: pocketRadius
  required property color fgTint
  required property bool isLight

  onAngleChanged: requestPaint()
  onUiScaleChanged: requestPaint()
  onHalfSpanChanged: requestPaint()
  onPocketRadiusChanged: requestPaint()
  onCornerRadiusChanged: requestPaint()
  onFgTintChanged: requestPaint()
  onIsLightChanged: requestPaint()
  onWidthChanged: requestPaint()
  onHeightChanged: requestPaint()

  onPaint: {
    var ctx = getContext("2d")
    ctx.reset()
    var sc = uiScale
    var hs = halfSpan
    var r = pocketRadius
    if (sc <= 0 || r <= 0) return

    function pocketPath(rad) {
      ctx.beginPath()
      if (cornerRadius < r) {
        const corner = Math.max(0, cornerRadius - (r - rad))
        ctx.roundedRect(-hs - rad, -rad, 2 * (hs + rad), 2 * rad, corner, corner)
        return
      }
      ctx.arc(-hs, 0, rad, Math.PI / 2, -Math.PI / 2, false)
      ctx.arc(hs, 0, rad, -Math.PI / 2, Math.PI / 2, false)
      ctx.closePath()
    }

    ctx.save()
    ctx.scale(sc, sc)
    ctx.translate(width / (2 * sc), height / (2 * sc))
    ctx.rotate(angle)

    // 1. Quiet milled recess floor
    ctx.save()
    pocketPath(r)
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
    ctx.fillRect(-hs - r, -r, 2 * (hs + r), 2 * r)

    // 2. Soft inner drop shadow cast from upper-left milled wall
    var innerShadow = ctx.createLinearGradient(0, -r, 0, -r + 5)
    innerShadow.addColorStop(0.00, isLight ? "rgba(0, 0, 0, 0.24)" : "rgba(0, 0, 0, 0.78)")
    innerShadow.addColorStop(1.00, "rgba(0, 0, 0, 0.00)")
    pocketPath(r - 0.5)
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
    pocketPath(r)
    ctx.lineWidth = 0.9
    ctx.strokeStyle = rimGrad
    ctx.stroke()

    ctx.restore()
  }
}
