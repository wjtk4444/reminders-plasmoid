import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.kirigami as Kirigami

// Like the default icon of a widget, but colored when a reminder is close.
Kirigami.Icon {
    id: icon

    required property var applet

    source: "chronometer-symbolic"
    active: mouseArea.containsMouse
    isMask: true
    color: [
        Kirigami.Theme.textColor,
        Kirigami.Theme.neutralTextColor,
        Kirigami.Theme.negativeTextColor
    ][applet.urgency]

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

    Accessible.name: applet.toolTipMainText
    Accessible.description: applet.toolTipSubText
    Accessible.role: Accessible.Button

    MouseArea {
        id: mouseArea

        property bool wasExpanded: false

        anchors.fill: parent
        hoverEnabled: true
        onPressed: wasExpanded = icon.applet.expanded
        onClicked: icon.applet.expanded = !wasExpanded
    }
}
