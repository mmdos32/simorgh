import QtQuick 2.0
import calamares.slideshow 1.0

Presentation
{
    id: presentation

    Slide
    {
        Rectangle
        {
            anchors.fill: parent
            color: "#1a1025"
            Image
            {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: -50
                source: "logo.png"
                width: 140
                height: 140
                fillMode: Image.PreserveAspectFit
            }
            Text
            {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: 60
                text: "Simorgh\nKDE Plasma · Btrfs snapshots · Persian support"
                color: "#fff3e8"
                font.pixelSize: 26
                horizontalAlignment: Text.AlignHCenter
            }
            Rectangle
            {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 36
                width: 220
                height: 4
                radius: 2
                color: "#f59e0b"
            }
        }
    }

    Slide
    {
        Image
        {
            anchors.fill: parent
            source: "welcome.jpg"
            fillMode: Image.PreserveAspectCrop
        }
    }
}
