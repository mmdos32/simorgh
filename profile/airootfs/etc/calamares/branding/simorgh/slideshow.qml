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
            color: "#10222b"
            Text
            {
                anchors.centerIn: parent
                text: "Simorgh\nKDE Plasma · Btrfs · Persian support"
                color: "#ffffff"
                font.pixelSize: 28
                horizontalAlignment: Text.AlignHCenter
            }
        }
    }
}
