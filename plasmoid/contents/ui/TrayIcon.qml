import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.ksvg as KSvg
import org.kde.kirigami as Kirigami

// Like the default icon of a widget, but colored when a reminder is close.
Kirigami.Icon {
    id: icon

    required property var applet

    source: "chronometer-symbolic"
    active: mouseArea.containsMouse
    isMask: true
    color: applet.urgencyColor || Kirigami.Theme.textColor

    // Square, also when placed on a panel outside of the tray.
    Layout.minimumWidth: Plasmoid.formFactor === PlasmaCore.Types.Horizontal ? height : 0
    Layout.minimumHeight: Plasmoid.formFactor === PlasmaCore.Types.Vertical ? width : 0

    activeFocusOnTab: true
    Keys.onPressed: event => {
        if ([Qt.Key_Space, Qt.Key_Enter, Qt.Key_Return, Qt.Key_Select].includes(event.key)) {
            Plasmoid.activated();
            event.accepted = true;
        }
    }

    // The mark of an open popup, which the tray draws only for its own.
    KSvg.FrameSvgItem {
        anchors.fill: parent
        z: -1
        visible: icon.applet.panelOpen
        imagePath: "widgets/tabbar"
        prefix: {
            const edges = {
                [PlasmaCore.Types.LeftEdge]: "west",
                [PlasmaCore.Types.TopEdge]: "north",
                [PlasmaCore.Types.RightEdge]: "east"
            };
            const name = (edges[Plasmoid.location] ?? "south") + "-active-tab";
            return hasElementPrefix(name) ? name : "active-tab";
        }
    }

    Accessible.name: applet.toolTipMainText
    Accessible.description: applet.toolTipSubText
    Accessible.role: Accessible.Button

    MouseArea {
        id: mouseArea

        property bool wasOpen: false

        anchors.fill: parent
        hoverEnabled: true
        onPressed: wasOpen = icon.applet.panelOpen
        onClicked: icon.applet.setPanelOpen(!wasOpen)
    }
}
