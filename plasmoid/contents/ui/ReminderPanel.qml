import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.extras as PlasmaExtras
import org.kde.ksvg as KSvg
import org.kde.kirigami as Kirigami

// The popup of the tray icon. The system tray shows all widgets in one popup of
// its own, with one size and one pin for all of them. This one is separate, set
// up like the popup of a widget placed directly on a panel.
PlasmaCore.AppletPopup {
    id: panel

    required property var applet
    property alias model: list.model

    // Kept by the daemon, see main.qml
    property bool pinned: false
    property size savedSize: Qt.size(0, 0)

    signal pinToggled(bool pinned)
    signal resized(size size)

    // Size of the window as set here. A different one comes from the user.
    property size givenSize: Qt.size(0, 0)

    function setSize(newWidth, newHeight) {
        width = Math.max(minimumWidth, newWidth);
        height = Math.max(minimumHeight, newHeight);
        givenSize = Qt.size(width, height);
    }

    function open() {
        if (!visible) {
            const screen = list.Screen;
            setSize(Math.min(savedSize.width + leftPadding + rightPadding, screen.width * 0.95),
                Math.min(savedSize.height + topPadding + bottomPadding, screen.height * 0.95));
        }
        visible = true;
    }

    minimumWidth: Math.ceil(Math.max(620, list.tightWidth) + leftPadding + rightPadding)
    minimumHeight: Math.ceil(440 + topPadding + bottomPadding)
    onMinimumWidthChanged: {
        if (visible && width < minimumWidth) {
            setSize(minimumWidth, height);
        }
    }

    readonly property bool floatingPanel: Plasmoid.containmentDisplayHints & PlasmaCore.Types.ContainmentPrefersFloatingApplets

    popupDirection: {
        switch (Plasmoid.location) {
        case PlasmaCore.Types.TopEdge:
            return Qt.BottomEdge;
        case PlasmaCore.Types.LeftEdge:
            return Qt.RightEdge;
        case PlasmaCore.Types.RightEdge:
            return Qt.LeftEdge;
        default:
            return Qt.TopEdge;
        }
    }
    margin: floatingPanel ? Kirigami.Units.largeSpacing : 0
    floating: Plasmoid.location === PlasmaCore.Types.Floating
    removeBorderStrategy: floating ? PlasmaCore.AppletPopup.AtScreenEdges : PlasmaCore.AppletPopup.AtScreenEdges | PlasmaCore.AppletPopup.AtPanelEdges
    backgroundHints: Plasmoid.containmentDisplayHints & PlasmaCore.Types.ContainmentPrefersOpaqueBackground ? PlasmaCore.AppletPopup.SolidBackground : PlasmaCore.AppletPopup.StandardBackground
    hideOnWindowDeactivate: !pinned

    onVisibleChanged: {
        if (visible) {
            requestActivate();
        } else if (width !== givenSize.width || height !== givenSize.height) {
            savedSize = Qt.size(Math.round(list.width), Math.round(list.height));
            resized(savedSize);
        }
    }

    // Not the mainItem: the window would go back to the size preferred by it
    // on any change inside, also while the user resizes it.
    ReminderList {
        id: list

        anchors {
            fill: parent
            leftMargin: panel.leftPadding
            rightMargin: panel.rightPadding
            topMargin: panel.topPadding
            bottomMargin: panel.bottomPadding
        }

        applet: panel.applet
        shown: panel.visible
        canUndo: true
        focus: true
        enabled: panel.visible

        Keys.onEscapePressed: panel.applet.setPanelOpen(false)

        header: PlasmaExtras.PlasmoidHeading {
            contentItem: RowLayout {
                spacing: 0

                Kirigami.Heading {
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                    level: 1
                    text: "Reminders"
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                }

                HeaderButton {
                    visible: panel.applet.undoCount > 0
                    icon.name: "edit-undo-symbolic"
                    text: "Undo delete"
                    onClicked: panel.applet.undo()
                }

                HeaderButton {
                    icon.name: "window-new-symbolic"
                    text: "Open in a window"
                    onClicked: panel.applet.openWindow()
                }

                HeaderButton {
                    icon.name: "configure"
                    text: "Configure"
                    onClicked: {
                        if (!panel.pinned) {
                            panel.applet.setPanelOpen(false);
                        }
                        Plasmoid.internalAction("configure").trigger();
                    }
                }

                HeaderButton {
                    icon.name: "window-pin"
                    text: "Keep open"
                    checkable: true
                    checked: panel.pinned
                    onToggled: panel.pinToggled(checked)
                }
            }
        }
    }

    // The line between the popup and the panel, as other popups have.
    KSvg.SvgItem {
        readonly property int location: Plasmoid.location
        readonly property bool horizontal: location === PlasmaCore.Types.TopEdge || location === PlasmaCore.Types.BottomEdge

        visible: !panel.margin && (horizontal || location === PlasmaCore.Types.LeftEdge || location === PlasmaCore.Types.RightEdge)
        z: 999
        x: location === PlasmaCore.Types.RightEdge ? parent.width - 1 : 0
        y: location === PlasmaCore.Types.BottomEdge ? parent.height - 1 : 0
        width: horizontal ? parent.width : 1
        height: horizontal ? 1 : parent.height
        imagePath: "widgets/line"
        elementId: horizontal ? "horizontal-line" : "vertical-line"
    }

    component HeaderButton: PlasmaComponents.ToolButton {
        display: PlasmaComponents.AbstractButton.IconOnly
        PlasmaComponents.ToolTip.text: text
        PlasmaComponents.ToolTip.visible: hovered
    }
}
