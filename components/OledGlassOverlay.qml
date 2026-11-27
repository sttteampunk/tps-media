import QtQuick
import qs.Commons

// Recessed TP-7 OLED cover-glass overlay (feathered -32 deg blik + corner rim-bounce)
Item {
  id: glass
  property real uiScale: 1.0
  property real radius: 4
  property bool hovered: false
  property color tintColor: "white"
  property bool lightMode: false

  Canvas {
    id: glassCanvas
    z: 0
    anchors.fill: parent
    property color accentTint: glass.tintColor
    property bool isLight: glass.lightMode
    property real rad: glass.radius
    property real scaleFactor: glass.uiScale

    Component.onCompleted: requestPaint()
    onAccentTintChanged: requestPaint()
    onIsLightChanged: requestPaint()
    onRadChanged: requestPaint()
    onScaleFactorChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    onPaint: {
      var ctx = getContext("2d")
      ctx.reset()
      if (width <= 2 || height <= 2) return

      var sc = scaleFactor
      if (sc <= 0) return
      var w = width / sc
      var h = height / sc
      var r = rad / sc

      function roundedRectPath(x, y, rw, rh, crIn) {
        var cr = Math.max(0, Math.min(crIn, rw / 2, rh / 2))
        ctx.beginPath()
        ctx.moveTo(x + cr, y)
        ctx.arcTo(x + rw, y, x + rw, y + rh, cr)
        ctx.arcTo(x + rw, y + rh, x, y + rh, cr)
        ctx.arcTo(x, y + rh, x, y, cr)
        ctx.arcTo(x, y, x + rw, y, cr)
        ctx.closePath()
      }

      function mixColor(baseR, baseG, baseB, col, weight) {
        return {
          r: baseR * (1.0 - weight) + col.r * weight,
          g: baseG * (1.0 - weight) + col.g * weight,
          b: baseB * (1.0 - weight) + col.b * weight
        }
      }

      function css(rgb, a) {
        return "rgba("
          + Math.round(rgb.r * 255) + ","
          + Math.round(rgb.g * 255) + ","
          + Math.round(rgb.b * 255) + ","
          + a + ")"
      }

      var sheen = 0.35           // Upper-left glass sweep intensity
      var bounceStrength = 0.55  // Bottom-right accent corner rim-bounce intensity

      var specLight = mixColor(1.0, 1.0, 1.0, accentTint, 0.42)
      var rimLight = mixColor(1.0, 1.0, 1.0, accentTint, 0.34)
      var accentBounce = mixColor(1.0, 1.0, 1.0, accentTint, 0.84)
      var px = 1.0 / sc
      var innerR = Math.max(0, r - px)

      // ---- Inner lens reflections (drawn in logical 84x34 space, clipped inside physical 1px rim) ----
      ctx.save()
      ctx.scale(sc, sc)
      roundedRectPath(px, px, w - 2 * px, h - 2 * px, innerR)
      ctx.clip()

      // 1. Subtle inner bezel recess shadow (top & left edges)
      var topRecess = ctx.createLinearGradient(0, px, 0, 5.5)
      topRecess.addColorStop(0.0, "rgba(0, 0, 0, 0.42)")
      topRecess.addColorStop(1.0, "rgba(0, 0, 0, 0.0)")
      ctx.fillStyle = topRecess
      ctx.fillRect(px, px, w - 2 * px, 5)

      var leftRecess = ctx.createLinearGradient(px, 0, 5.5, 0)
      leftRecess.addColorStop(0.0, "rgba(0, 0, 0, 0.30)")
      leftRecess.addColorStop(1.0, "rgba(0, 0, 0, 0.0)")
      ctx.fillStyle = leftRecess
      ctx.fillRect(px, px, 5, h - 2 * px)

      // 2. Feathered diagonal studio glass sweep (locked -32 deg to match MetalHub)
      ctx.save()
      ctx.translate(w * 0.44, h * 0.48)
      ctx.rotate(-32 * Math.PI / 180)
      var sweepGrad = ctx.createLinearGradient(0, -34, 0, 22)
      sweepGrad.addColorStop(0.00, css(specLight, 0.22 * sheen))
      sweepGrad.addColorStop(0.36, css(specLight, 0.13 * sheen))
      sweepGrad.addColorStop(0.58, css(specLight, 0.09 * sheen))
      sweepGrad.addColorStop(0.78, css(specLight, 0.02 * sheen))
      sweepGrad.addColorStop(1.00, css(specLight, 0.00))
      ctx.fillStyle = sweepGrad
      ctx.fillRect(-w, -50, w * 2, 100)
      ctx.restore()

      // 3. Soft top-left corner specular hotspot
      var hotGrad = ctx.createRadialGradient(10, 3, 1, 10, 3, 36)
      hotGrad.addColorStop(0.0, css(specLight, 0.17 * sheen))
      hotGrad.addColorStop(1.0, css(specLight, 0.0))
      ctx.fillStyle = hotGrad
      ctx.fillRect(0, 0, w, h)

      // 4. Tight, understated accent corner rim-bounce tucked against the bottom-right lip
      var bounceGlow = ctx.createRadialGradient(w - 1, h - 1, 0.5, w - 1, h - 1, 10)
      bounceGlow.addColorStop(0.00, css(accentBounce, 0.14 * bounceStrength))
      bounceGlow.addColorStop(0.55, css(accentBounce, 0.04 * bounceStrength))
      bounceGlow.addColorStop(1.00, css(accentBounce, 0.00))
      ctx.fillStyle = bounceGlow
      ctx.fillRect(w - 14, h - 14, 14, 14)

      var inset = 1.45
      var brR = r > 0 ? Math.max(0.5, r - (inset - 0.5)) : 0
      var arm = 11.5
      var bx = w - inset
      var by = h - inset

      var bounceArcGrad = ctx.createRadialGradient(bx, by, 0, bx, by, arm - 0.5)
      bounceArcGrad.addColorStop(0.00, css(accentBounce, (isLight ? 0.72 : 0.66) * bounceStrength))
      bounceArcGrad.addColorStop(0.45, css(accentBounce, (isLight ? 0.38 : 0.34) * bounceStrength))
      bounceArcGrad.addColorStop(0.82, css(accentBounce, 0.08 * bounceStrength))
      bounceArcGrad.addColorStop(1.00, css(accentBounce, 0.00))

      ctx.beginPath()
      ctx.moveTo(bx, by - arm)
      if (brR > 0) {
        ctx.lineTo(bx, by - brR)
        ctx.arcTo(bx, by, bx - brR, by, brR)
      } else {
        ctx.lineTo(bx, by)
      }
      ctx.lineTo(bx - arm, by)
      ctx.lineWidth = 1.3
      ctx.lineCap = "round"
      ctx.strokeStyle = bounceArcGrad
      ctx.stroke()

      // 5. Crisp inner glass bevel glint along the top-left lip
      var innerLip = ctx.createLinearGradient(0, 0, w * 0.65, h * 0.85)
      innerLip.addColorStop(0.00, css(rimLight, (isLight ? 0.58 : 0.40) * sheen))
      innerLip.addColorStop(0.42, css(rimLight, 0.10 * sheen))
      innerLip.addColorStop(1.00, css(rimLight, 0.00))
      roundedRectPath(1.5, 1.5, w - 3, h - 3, Math.max(0, innerR - 0.5))
      ctx.lineWidth = 0.85
      ctx.strokeStyle = innerLip
      ctx.stroke()

      ctx.restore()

      // ---- 6. Outer directional bezel rim (razor-sharp 1 physical pixel) ----
      var outerRim = ctx.createLinearGradient(0, 0, width, height)
      if (isLight) {
        outerRim.addColorStop(0.00, "rgba(0, 0, 0, 0.36)")
        outerRim.addColorStop(0.55, "rgba(0, 0, 0, 0.52)")
        outerRim.addColorStop(1.00, "rgba(0, 0, 0, 0.64)")
      } else {
        outerRim.addColorStop(0.00, css(rimLight, 0.44))
        outerRim.addColorStop(0.32, css(rimLight, 0.24))
        outerRim.addColorStop(0.68, css(rimLight, 0.14))
        outerRim.addColorStop(1.00, css(accentBounce, 0.32 * bounceStrength + 0.12))
      }
      roundedRectPath(0.5, 0.5, width - 1, height - 1, rad)
      ctx.lineWidth = 1.0
      ctx.strokeStyle = outerRim
      ctx.stroke()
    }
  }

  // Lightweight stationary hover glint lift (pure opacity animation, zero Canvas redraws)
  Rectangle {
    z: 1
    anchors.fill: parent
    anchors.margins: 1
    radius: Math.max(0, glass.radius - 1)
    opacity: glass.hovered ? 0.14 : 0.0
    Behavior on opacity { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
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
    Behavior on opacity { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
  }
}