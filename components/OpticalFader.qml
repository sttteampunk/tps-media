import QtQuick
import QtQuick.Effects
import qs.Commons

// Recessed lightpipe fader with permanent 4px-pitch optical diffuser ribs + feathered glow
Item {
  id: fader
  property real uiScale: 1.0
  property real level: 0
  property bool smoothLevel: false
  property real fillOpacity: 1.0
  property int grooveWidth: Math.max(2, Math.round(3 * uiScale))
  property real grooveRadius: grooveWidth / 2
  property int ribStep: Math.max(3, Math.round(4 * uiScale))
  property color accentColor: "white"
  property color unlitSlotColor: Qt.rgba(1, 1, 1, 0.12)
  property string unlitRibColor: "rgba(0, 0, 0, 0.62)"
  property string litRibColor: "rgba(0, 0, 0, 0.26)"
  property bool bloomEnabled: false
  property real bloomShadowOpacity: 0.85
  property real bloomShadowBlurWide: 0.72
  property real bloomShadowScaleSolid: 1.0

  readonly property int slotX: slot.x

  property real _displayLevel: level
  Behavior on _displayLevel {
    enabled: fader.smoothLevel
    NumberAnimation { duration: Style.duration(60); easing.type: Easing.OutQuad }
  }

  Rectangle {
    id: slot
    z: 0
    x: Math.round((parent.width - width) / 2)
    y: 0
    width: fader.grooveWidth
    height: parent.height
    radius: fader.grooveRadius
    color: fader.unlitSlotColor
  }

  // Prominent spaced micro-ribs on the unlit recessed slot (always enabled)
  RibCanvas {
    z: 1
    x: slot.x
    y: 0
    width: fader.grooveWidth
    height: parent.height
    step: fader.ribStep
    lineColor: fader.unlitRibColor
  }

  MultiEffect {
    z: 2
    anchors.fill: fillBar
    visible: fader.bloomEnabled && fillBar.height > 0
    source: fillBar
    autoPaddingEnabled: true
    shadowEnabled: true
    shadowHorizontalOffset: 0
    shadowVerticalOffset: 0
    shadowColor: fader.accentColor
    shadowOpacity: fader.bloomShadowOpacity
    blurMax: Math.max(12, Math.round(16 * fader.uiScale))
    shadowBlur: fader.bloomShadowBlurWide
    shadowScale: fader.bloomShadowScaleSolid
  }

  Rectangle {
    id: fillBar
    z: 3
    readonly property int coreHeight: Math.round(parent.height * fader._displayLevel)
    readonly property int fadePx: Math.max(5, Math.round(8 * fader.uiScale))
    readonly property int tailPx: Math.round(
      Math.min(parent.height - coreHeight, Math.max(2, Math.round(4 * fader.uiScale)))
      * Util.clamp(fader._displayLevel / 0.06, 0, 1)
    )
    readonly property real topFade: Util.clamp((1.0 - fader._displayLevel) / 0.08, 0, 1)
    readonly property real fadeStop: height > 0 ? Util.clamp((fadePx + tailPx) / height, 0.04, 0.92) : 0.04

    x: slot.x
    anchors.bottom: parent.bottom
    width: fader.grooveWidth
    height: coreHeight > 0 ? Math.min(parent.height, coreHeight + tailPx) : 0
    radius: fader.grooveRadius
    opacity: fader.fillOpacity

    gradient: Gradient {
      GradientStop { position: 0.0; color: Util.alpha(fader.accentColor, 1.0 - fillBar.topFade) }
      GradientStop { position: fillBar.fadeStop * 0.48; color: Util.alpha(fader.accentColor, 1.0 - fillBar.topFade * 0.58) }
      GradientStop { position: fillBar.fadeStop; color: fader.accentColor }
      GradientStop { position: 1.0; color: fader.accentColor }
    }
  }

  // Subtle optical diffuser ribs over the glowing lightpipe (always enabled)
  RibCanvas {
    z: 4
    x: slot.x
    y: 0
    width: fader.grooveWidth
    height: parent.height
    step: fader.ribStep
    lineColor: fader.litRibColor
  }

  component RibCanvas: Canvas {
    property int step: 4
    property string lineColor: "rgba(0, 0, 0, 0.26)"

    Component.onCompleted: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    onStepChanged: requestPaint()
    onLineColorChanged: requestPaint()

    onPaint: {
      var ctx = getContext("2d")
      ctx.reset()
      ctx.fillStyle = lineColor
      for (var row = step - 1; row < height; row += step) {
        ctx.fillRect(0, row, width, 1)
      }
    }
  }
}