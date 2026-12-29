import QtQuick
import QtQuick.Layouts
import QtQml.Models
import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager

// The list as an ordinary window, that can be moved and resized.
Window {
    id: window

    property var applet
    property alias model: list.model

    title: "Reminder list"
    color: background.color
    // Otherwise it would belong to the tray popup and hide with it.
    transientParent: null
    minimumWidth: list.Layout.minimumWidth
    minimumHeight: list.Layout.minimumHeight

    Component.onCompleted: {
        // Only now: later the size is up to the user.
        width = list.Layout.preferredWidth;
        height = list.Layout.preferredHeight;
        if (identity.item) {
            identity.item.show(window, "io.github.wjtk4444.remind", "chronometer");
        } else {
            visible = true;
        }
    }

    Loader {
        id: identity
        source: "Identity.qml"
    }

    Rectangle {
        id: background
        anchors.fill: parent
        Kirigami.Theme.inherit: false
        Kirigami.Theme.colorSet: Kirigami.Theme.Window
        color: Kirigami.Theme.backgroundColor

        ReminderList {
            id: list
            anchors.fill: parent
            applet: window.applet
        }
    }

    // On Wayland a window cannot keep itself above the others, Qt ignores
    // WindowStaysOnTopHint there. Plasma may ask KWin for it, the same way as
    // "Keep Above Others" in the menu of the task manager.
    TaskManager.TasksModel {
        id: tasks
        groupMode: TaskManager.TasksModel.GroupDisabled
    }

    Instantiator {
        model: tasks

        delegate: QtObject {
            id: task

            required property int index
            required property var model
            readonly property bool isOurs: String(model.display).startsWith(window.title) && /plasmashell|remind/.test(model.AppId)
            readonly property bool wanted: window.applet.alwaysOnTop

            // Only when the window appears or the setting changes, so that
            // the menu of the window still works.
            function apply() {
                if (isOurs && model.IsKeepAbove !== wanted) {
                    tasks.requestToggleKeepAbove(tasks.makeModelIndex(index));
                }
            }

            // There is a tray icon to open it again, no need for a second place.
            readonly property bool minimized: isOurs && model.IsMinimized
            onMinimizedChanged: {
                if (minimized) {
                    window.close();
                }
            }

            onIsOursChanged: apply()
            onWantedChanged: apply()
            Component.onCompleted: apply()
        }
    }
}
