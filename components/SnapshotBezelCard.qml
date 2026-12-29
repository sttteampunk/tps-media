import QtQuick
import QtQuick.Effects
import qs.Commons
import "../TpsModel.js" as TpsModel

// Lightweight static snapshot card for outgoing 2D roll frames
Rectangle {
  id: snapCard
  required property var snap
  property real uiScale: 1.0
  property color fg: "white"
  property color accentColor: "white"
  property color innerBg: Qt.rgba(0, 0, 0, 0.32)
  property color borderNormal: Qt.rgba(1, 1, 1, 0.24)
  property color oledBg: "#101113"
  property bool oledScanlines: true
  property color oledFg: "white"
  property bool isLightTheme: false
  property bool hubLightMode: false
  property bool bloomOled: false
  property real oledGlow: 1.0
  property string fontFamily: Style.font.family
  property real cornerRad: Style.cornerRadius
  required property real oledRadius

  function s(v) { return Math.round(v * uiScale) }
  function sf(v) { return v * uiScale }

  radius: cornerRad
  color: innerBg
  border.width: 1
  border.color: borderNormal

  Text {
    x: snapCard.s(12)
    y: snapCard.s(10)
    text: "TP-S"
    textFormat: Text.PlainText
    color: snapCard.fg
    opacity: 0.88
    font.family: snapCard.fontFamily
    font.pixelSize: Math.max(11, snapCard.s(16))
    font.letterSpacing: snapCard.sf(1.2)
  }

  Rectangle {
    anchors.top: parent.top
    anchors.right: parent.right
    anchors.topMargin: snapCard.s(8)
    anchors.rightMargin: snapCard.s(8)
    width: snapCard.s(84)
    height: snapCard.s(34)
    radius: snapCard.oledRadius
    color: snapCard.oledBg
    border.width: 0

    Item {
      anchors.fill: parent
      layer.enabled: snapCard.bloomOled && GraphicsInfo.api !== GraphicsInfo.Software
      layer.effect: MultiEffect {
        shadowEnabled: true
        shadowHorizontalOffset: 0
        shadowVerticalOffset: 0
        shadowColor: snapCard.oledFg
        shadowOpacity: snapCard.oledGlow
        blurMax: 6
        shadowBlur: 0.8
      }

      Text {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: snapCard.s(3)
        anchors.leftMargin: snapCard.s(6)
        anchors.rightMargin: snapCard.s(6)
        text: snapCard.snap.lineText
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: snapCard.oledFg
        font.family: snapCard.fontFamily
        font.pixelSize: Math.max(8, snapCard.s(10))
        font.bold: true
      }

      Row {
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.bottomMargin: snapCard.s(3)
        anchors.leftMargin: snapCard.s(6)
        spacing: 0

        Text {
          visible: !snapCard.snap.isLive && !snapCard.snap.isLong
          text: TpsModel.formatTime(snapCard.snap.shownPos)
          textFormat: Text.PlainText
          color: snapCard.oledFg
          font.family: snapCard.fontFamily
          font.pixelSize: Math.max(8, snapCard.s(10))
        }

        Text {
          visible: !snapCard.snap.isLive && !snapCard.snap.isLong && snapCard.snap.trackLen > 0
          text: "/" + TpsModel.formatTime(snapCard.snap.trackLen)
          textFormat: Text.PlainText
          color: Util.alpha(snapCard.oledFg, snapCard.bloomOled ? 0.34 : 0.50)
          font.family: snapCard.fontFamily
          font.pixelSize: Math.max(8, snapCard.s(10))
        }

        Text {
          visible: !snapCard.snap.isLive && snapCard.snap.isLong
          text: TpsModel.formatTime(snapCard.snap.trackLen)
          textFormat: Text.PlainText
          color: Util.alpha(snapCard.oledFg, snapCard.bloomOled ? 0.38 : 0.55)
          font.family: snapCard.fontFamily
          font.pixelSize: Math.max(8, snapCard.s(10))
        }

        Text {
          visible: !!snapCard.snap.isLive
          text: "live"
          textFormat: Text.PlainText
          color: Util.alpha(snapCard.oledFg, snapCard.bloomOled ? 0.34 : 0.50)
          font.family: snapCard.fontFamily
          font.pixelSize: Math.max(8, snapCard.s(10))
        }
      }
    }

    OledGlassOverlay {
      z: 3
      anchors.fill: parent
      uiScale: snapCard.uiScale
      radius: snapCard.oledRadius
      hovered: false
      tintColor: snapCard.accentColor
      scanlines: snapCard.oledScanlines
    }
  }

  Text {
    x: snapCard.s(13)
    y: Math.round(snapPlatter.y + snapPlatter.height / 2 - snapCard.s(84) - height / 2)
    text: "▲"
    textFormat: Text.PlainText
    color: snapCard.fg
    opacity: snapCard.snap.canSwitch ? 0.78 : 0.25
    font.family: snapCard.fontFamily
    font.pixelSize: Math.max(8, snapCard.s(10))
  }

  Text {
    x: snapCard.s(13)
    y: Math.round(snapPlatter.y + snapPlatter.height / 2 + snapCard.s(84) - height / 2)
    text: "▼"
    textFormat: Text.PlainText
    color: snapCard.fg
    opacity: snapCard.snap.canSwitch ? 0.78 : 0.25
    font.family: snapCard.fontFamily
    font.pixelSize: Math.max(8, snapCard.s(10))
  }

  Item {
    id: snapPlatter
    width: snapCard.s(242)
    height: width
    x: Math.round((snapCard.width - width) / 2)
    y: snapCard.s(36)

    Canvas {
      anchors.fill: parent
      z: 6
      Component.onCompleted: requestPaint()
      onWidthChanged: requestPaint()
      onHeightChanged: requestPaint()
      onPaint: {
        var ctx = getContext("2d")
        ctx.reset()
        if (width <= 4 || height <= 4) return
        var sc = snapCard.uiScale
        var cx = width / 2
        var cy = height / 2
        var r = width / 2 - 1.5 * sc

        ctx.beginPath()
        ctx.arc(cx, cy, r, 0, Math.PI * 2)
        ctx.lineWidth = Math.max(1.0, 1.0 * sc)
        ctx.strokeStyle = Qt.rgba(snapCard.fg.r, snapCard.fg.g, snapCard.fg.b, 0.30)
        ctx.stroke()

        ctx.beginPath()
        ctx.arc(cx, cy, r - 2.5 * sc, 0, Math.PI * 2)
        ctx.lineWidth = Math.max(0.75, 0.75 * sc)
        ctx.strokeStyle = Qt.rgba(snapCard.fg.r, snapCard.fg.g, snapCard.fg.b, 0.14)
        ctx.stroke()

        if (snapCard.snap.progress > 0.002) {
          var start = -Math.PI / 2
          var end = start + Math.PI * 2 * snapCard.snap.progress
          ctx.beginPath()
          ctx.arc(cx, cy, r, start, end)
          ctx.lineWidth = 1.6 * sc
          ctx.lineCap = "round"
          ctx.strokeStyle = Qt.rgba(snapCard.accentColor.r, snapCard.accentColor.g, snapCard.accentColor.b, 0.92)
          ctx.stroke()
        }
      }
    }

    Item {
      anchors.fill: parent
      anchors.margins: snapCard.s(3)
      rotation: snapCard.snap.angle

      Rectangle {
        width: Math.round(parent.width * 0.26)
        height: width
        x: Math.round(parent.width * 0.295 - width / 2)
        y: Math.round(parent.height * 0.295 - height / 2)
        rotation: 45
        antialiasing: true
        layer.enabled: true
        layer.smooth: true
        color: snapCard.isLightTheme ? Qt.rgba(0, 0, 0, 0.12) : Qt.rgba(0, 0, 0, 0.5)
        border.width: 1
        border.color: Util.alpha(snapCard.fg, 0.25)
        clip: true

        Image {
          anchors.fill: parent
          anchors.margins: 1
          source: snapCard.snap.artUrl
          fillMode: Image.PreserveAspectCrop
          cache: true
          smooth: true
          mipmap: true
          sourceSize: Qt.size(Math.max(96, Math.round(parent.width * 2)), Math.max(96, Math.round(parent.height * 2)))
          visible: source != ""
        }
      }

      Item {
        anchors.centerIn: parent
        width: parent.width - snapCard.s(14)
        height: Math.max(2, snapCard.s(2))
        rotation: -45

        readonly property real innerGap: snapCard.s(7)
        readonly property real segLen: Math.max(0, (width - snapHub.width) / 2 - innerGap)

        Rectangle {
          x: 0
          anchors.verticalCenter: parent.verticalCenter
          width: parent.segLen
          height: Math.max(1, Math.round(snapCard.uiScale))
          antialiasing: true
          color: Util.alpha(snapCard.fg, 0.35)
        }

        Rectangle {
          x: parent.width - width
          anchors.verticalCenter: parent.verticalCenter
          width: parent.segLen
          height: Math.max(1, Math.round(snapCard.uiScale))
          antialiasing: true
          color: Util.alpha(snapCard.fg, 0.35)
        }
      }

      Text {
        text: snapCard.snap.appLabel
        textFormat: Text.PlainText
        color: Util.alpha(snapCard.fg, 0.52)
        font.family: snapCard.fontFamily
        font.pixelSize: Math.max(7, snapCard.s(9))
        font.bold: true
        font.letterSpacing: snapCard.sf(1.4)
        rotation: 45
        x: Math.round(parent.width * 0.695 - width / 2)
        y: Math.round(parent.height * 0.695 - height / 2)
      }
    }

    MetalHub {
      id: snapHub
      z: 2
      anchors.centerIn: parent
      uiScale: snapCard.uiScale
      angle: snapCard.snap.angle
      hovered: false
      tintColor: snapCard.accentColor
      lightMode: snapCard.hubLightMode
    }
  }

  ModeButtonPocket {
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.rightMargin: snapCard.s(2)
    anchors.bottomMargin: snapCard.s(2)
    uiScale: snapCard.uiScale
    fg: snapCard.fg
    accentColor: snapCard.accentColor
    lightMode: snapCard.isLightTheme
    platterCenterX: snapPlatter.x + snapPlatter.width / 2
    platterCenterY: snapPlatter.y + snapPlatter.height / 2
    interactive: false
    shuffleSupported: snapCard.snap.shuffleSupported
    shuffleOn: snapCard.snap.shuffleOn
    loopSupported: snapCard.snap.loopSupported
    loopMode: snapCard.snap.loopMode
  }
}