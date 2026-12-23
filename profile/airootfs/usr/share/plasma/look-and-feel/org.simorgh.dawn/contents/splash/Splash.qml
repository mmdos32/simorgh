import QtQuick 2.15

Rectangle {
    id: root
    color: "#1a1025"
    property int stage

    Image {
        id: logo
        source: "file:///usr/share/pixmaps/simorgh-logo.png"
        width: 160
        height: 160
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -40
        fillMode: Image.PreserveAspectFit
        opacity: 0
        Behavior on opacity { NumberAnimation { duration: 600 } }
    }

    Text {
        text: "Simorgh"
        color: "#fff3e8"
        font.pixelSize: 34
        font.bold: true
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: logo.bottom
        anchors.topMargin: 16
        opacity: logo.opacity
    }

    Rectangle {
        width: 220
        height: 4
        radius: 2
        color: "#3a2c48"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 90

        Rectangle {
            height: parent.height
            radius: 2
            color: "#f59e0b"
            width: parent.width * Math.min(1, Math.max(0, (root.stage - 1) / 5))
            Behavior on width { NumberAnimation { duration: 300 } }
        }
    }

    onStageChanged: {
        if (stage >= 2)
            logo.opacity = 1;
    }
}
