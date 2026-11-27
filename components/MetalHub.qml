import QtQuick
import qs.Commons

// Dual-finish TP-7 hub: Black Mirror Chrome (dark) / Silver Satin Steel (light)
Item {
  id: hub
  property real uiScale: 1.0
  property real angle: 0
  property bool hovered: false
  property color tintColor: "white"
  property bool lightMode: false

  width: Math.round(54 * uiScale)
  height: width
  readonly property real sc: width / 54.0

  Canvas {
    id: chromeFace
    z: 0
    anchors.fill: parent
    property color fgTint: hub.tintColor
    property bool isLight: hub.lightMode
    Component.onCompleted: requestPaint()
    onFgTintChanged: requestPaint()
    onIsLightChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    onPaint: {
      var ctx = getContext("2d")
      ctx.reset()
      var sc = Math.min(width, height) / 54.0
      if (sc <= 0) return

      ctx.save()
      ctx.scale(sc, sc)

      var w = 54
      var h = 54
      var cx = 27
      var cy = 27
      var pocketR = 26.5
      var capR = 25.2

      function mixTint(baseR, baseG, baseB, weight) {
        return {
          r: baseR * (1.0 - weight) + fgTint.r * weight,
          g: baseG * (1.0 - weight) + fgTint.g * weight,
          b: baseB * (1.0 - weight) + fgTint.b * weight
        }
      }
      function css(rgb, a) {
        return "rgba("
          + Math.round(rgb.r * 255) + ","
          + Math.round(rgb.g * 255) + ","
          + Math.round(rgb.b * 255) + ","
          + a + ")"
      }

      if (isLight) {
        // ---- SILVER TP-7 SATIN STEEL FINISH ----
        ctx.beginPath()
        ctx.arc(cx, cy, pocketR, 0, Math.PI * 2)
        ctx.fillStyle = "rgba(0, 0, 0, 0.28)"
        ctx.fill()
        ctx.lineWidth = 0.75
        ctx.strokeStyle = "rgba(255, 255, 255, 0.48)"
        ctx.stroke()

        ctx.save()
        ctx.beginPath()
        ctx.arc(cx, cy, capR, 0, Math.PI * 2)
        ctx.clip()

        var silverBase = ctx.createLinearGradient(cx - capR, cy - capR, cx + capR, cy + capR)
        silverBase.addColorStop(0.00, "rgba(214, 217, 222, 1.0)")
        silverBase.addColorStop(0.45, "rgba(164, 167, 173, 1.0)")
        silverBase.addColorStop(0.56, "rgba(116, 120, 127, 1.0)")
        silverBase.addColorStop(0.84, "rgba(130, 134, 140, 1.0)")
        silverBase.addColorStop(1.00, "rgba(176, 180, 186, 1.0)")
        ctx.fillStyle = silverBase
        ctx.fillRect(0, 0, w, h)

        ctx.save()
        ctx.translate(cx, cy)
        ctx.rotate(-32 * Math.PI / 180)
        ctx.beginPath()
        ctx.moveTo(-capR - 4, -capR - 4)
        ctx.lineTo(capR + 4, -capR - 4)
        ctx.lineTo(capR + 4, 0.5)
        ctx.quadraticCurveTo(0, 4.5, -capR - 4, 0.5)
        ctx.closePath()

        var silverBlik = ctx.createLinearGradient(0, -capR, 0, 4.5)
        silverBlik.addColorStop(0.00, "rgba(255, 255, 255, 0.72)")
        silverBlik.addColorStop(0.40, "rgba(255, 255, 255, 0.36)")
        silverBlik.addColorStop(0.86, "rgba(255, 255, 255, 0.24)")
        silverBlik.addColorStop(1.00, "rgba(255, 255, 255, 0.52)")
        ctx.fillStyle = silverBlik
        ctx.fill()
        ctx.restore()

        var silverHot = ctx.createRadialGradient(cx - 9, cy - 10, 1, cx - 9, cy - 10, 18)
        silverHot.addColorStop(0.0, "rgba(255, 255, 255, 0.36)")
        silverHot.addColorStop(1.0, "rgba(255, 255, 255, 0.0)")
        ctx.fillStyle = silverHot
        ctx.fillRect(0, 0, w, h)

        ctx.beginPath()
        ctx.arc(cx, cy, capR - 1.5, 18 * Math.PI / 180, 82 * Math.PI / 180)
        ctx.lineWidth = 2.0
        ctx.lineCap = "round"
        ctx.strokeStyle = "rgba(255, 255, 255, 0.38)"
        ctx.stroke()

        ctx.restore()

        var silverRim = ctx.createLinearGradient(cx - capR, cy - capR, cx + capR, cy + capR)
        silverRim.addColorStop(0.00, "rgba(255, 255, 255, 0.94)")
        silverRim.addColorStop(0.38, "rgba(255, 255, 255, 0.35)")
        silverRim.addColorStop(0.70, "rgba(50, 52, 58, 0.34)")
        silverRim.addColorStop(1.00, "rgba(35, 37, 42, 0.50)")

        ctx.beginPath()
        ctx.arc(cx, cy, capR, 0, Math.PI * 2)
        ctx.lineWidth = 1.15
        ctx.strokeStyle = silverRim
        ctx.stroke()
      } else {
        // ---- BLACK TP-7 DARK MIRROR CHROME FINISH ----
        var specLight = mixTint(1.0, 1.0, 1.0, 0.24)
        var darkGunmetal = mixTint(0.14, 0.14, 0.16, 0.16)
        var bounceMetal = mixTint(0.20, 0.20, 0.23, 0.22)

        ctx.beginPath()
        ctx.arc(cx, cy, pocketR, 0, Math.PI * 2)
        ctx.fillStyle = "rgba(0, 0, 0, 0.88)"
        ctx.fill()
        ctx.lineWidth = 0.75
        ctx.strokeStyle = css(specLight, 0.14)
        ctx.stroke()

        ctx.save()
        ctx.beginPath()
        ctx.arc(cx, cy, capR, 0, Math.PI * 2)
        ctx.clip()

        var baseGrad = ctx.createLinearGradient(cx - capR, cy - capR, cx + capR, cy + capR)
        baseGrad.addColorStop(0.00, css(darkGunmetal, 1.0))
        baseGrad.addColorStop(0.45, "rgba(16, 16, 20, 1.0)")
        baseGrad.addColorStop(0.56, "rgba(5, 5, 7, 1.0)")
        baseGrad.addColorStop(0.84, "rgba(11, 11, 14, 1.0)")
        baseGrad.addColorStop(1.00, css(bounceMetal, 1.0))
        ctx.fillStyle = baseGrad
        ctx.fillRect(0, 0, w, h)

        ctx.save()
        ctx.translate(cx, cy)
        ctx.rotate(-32 * Math.PI / 180)
        ctx.beginPath()
        ctx.moveTo(-capR - 4, -capR - 4)
        ctx.lineTo(capR + 4, -capR - 4)
        ctx.lineTo(capR + 4, 0.5)
        ctx.quadraticCurveTo(0, 4.5, -capR - 4, 0.5)
        ctx.closePath()

        var blikGrad = ctx.createLinearGradient(0, -capR, 0, 4.5)
        blikGrad.addColorStop(0.00, css(specLight, 0.62))
        blikGrad.addColorStop(0.38, css(specLight, 0.30))
        blikGrad.addColorStop(0.86, css(specLight, 0.22))
        blikGrad.addColorStop(1.00, css(specLight, 0.44))
        ctx.fillStyle = blikGrad
        ctx.fill()
        ctx.restore()

        var hotGrad = ctx.createRadialGradient(cx - 9, cy - 10, 1, cx - 9, cy - 10, 17)
        hotGrad.addColorStop(0.0, css(specLight, 0.26))
        hotGrad.addColorStop(1.0, css(specLight, 0.0))
        ctx.fillStyle = hotGrad
        ctx.fillRect(0, 0, w, h)

        ctx.beginPath()
        ctx.arc(cx, cy, capR - 1.5, 18 * Math.PI / 180, 82 * Math.PI / 180)
        ctx.lineWidth = 2.0
        ctx.lineCap = "round"
        ctx.strokeStyle = css(specLight, 0.16)
        ctx.stroke()

        ctx.restore()

        var rimGrad = ctx.createLinearGradient(cx - capR, cy - capR, cx + capR, cy + capR)
        rimGrad.addColorStop(0.00, css(specLight, 0.84))
        rimGrad.addColorStop(0.36, css(specLight, 0.24))
        rimGrad.addColorStop(0.68, css(specLight, 0.06))
        rimGrad.addColorStop(1.00, css(specLight, 0.28))

        ctx.beginPath()
        ctx.arc(cx, cy, capR, 0, Math.PI * 2)
        ctx.lineWidth = 1.15
        ctx.strokeStyle = rimGrad
        ctx.stroke()
      }

      ctx.restore()
    }
  }

  // Rotating 120-deg CNC spanner pinholes with counter-rotated inner catch-lights
  Item {
    z: 1
    anchors.fill: parent
    rotation: hub.angle

    Repeater {
      model: [
        -Math.PI / 2,
        -Math.PI / 2 + (Math.PI * 2 / 3),
        -Math.PI / 2 + (Math.PI * 4 / 3)
      ]

      Item {
        required property real modelData
        width: Math.max(3, Math.round(4 * hub.sc))
        height: width
        x: Math.round(hub.width / 2 + Math.cos(modelData) * (14.5 * hub.sc) - width / 2)
        y: Math.round(hub.height / 2 + Math.sin(modelData) * (14.5 * hub.sc) - height / 2)
        rotation: -hub.angle

        Rectangle {
          x: 0.9 * hub.sc
          y: 0.9 * hub.sc
          width: 3.0 * hub.sc
          height: width
          radius: width / 2
          antialiasing: true
          color: hub.lightMode
            ? Qt.rgba(1.0, 1.0, 1.0, 0.85)
            : Qt.rgba(
                0.76 + hub.tintColor.r * 0.24,
                0.76 + hub.tintColor.g * 0.24,
                0.76 + hub.tintColor.b * 0.24,
                0.52
              )
        }

        Rectangle {
          x: 0.4 * hub.sc
          y: 0.4 * hub.sc
          width: 3.0 * hub.sc
          height: width
          radius: width / 2
          antialiasing: true
          color: hub.lightMode
            ? Qt.rgba(0.14, 0.14, 0.16, 0.90)
            : Qt.rgba(0.02, 0.02, 0.03, 0.95)
        }
      }
    }
  }

  // Hover glint lift (uses pure white in light mode so dark fg doesn't muddy the steel)
  Rectangle {
    z: 2
    anchors.centerIn: parent
    width: parent.width - 3.6 * hub.sc
    height: width
    radius: width / 2
    opacity: hub.hovered ? (hub.lightMode ? 0.22 : 0.14) : 0.0
    Behavior on opacity { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
    gradient: Gradient {
      orientation: Gradient.Vertical
      GradientStop { position: 0.0; color: hub.lightMode ? "#ffffff" : hub.tintColor }
      GradientStop { position: 0.55; color: "transparent" }
      GradientStop { position: 1.0; color: "transparent" }
    }
  }
}