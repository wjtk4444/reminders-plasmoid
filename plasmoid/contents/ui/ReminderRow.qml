import QtQuick
import QtQuick.Layouts
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami

ColumnLayout {
    id: row

    required property int reminderId
    required property string name
    required property double due
    required property bool noisy
    required property bool fired
    required property string repeat
    required property bool stopwatch
    required property double elapsed
    required property double since

    property var applet
    property double now
    property var reminderList

    readonly property bool edited: reminderList.editedId === reminderId
    readonly property bool paused: elapsed >= 0
    spacing: 0

    RowLayout {
        Layout.fillWidth: true
        spacing: row.reminderList.columnSpacing

        PlasmaComponents.Label {
            Layout.fillWidth: true
            text: row.name || "<unnamed>"
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font: row.name ? row.reminderList.nameFont : row.reminderList.unnamedFont
            opacity: row.name ? 1 : 0.6

            HoverHandler {
                id: nameHover
            }
            PlasmaComponents.ToolTip.text: row.name
            PlasmaComponents.ToolTip.visible: nameHover.hovered && truncated
        }

        Kirigami.Icon {
            visible: row.repeat !== "" || row.stopwatch
            Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
            Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
            source: row.stopwatch ? "chronometer-symbolic" : "media-playlist-repeat-symbolic"
            opacity: 0.7
        }

        PlasmaComponents.Label {
            Layout.preferredWidth: row.reminderList.leftWidth
            text: row.applet.describeTime(row, row.now)
            textFormat: Text.PlainText
            font: row.reminderList.timeFont
            color: (row.applet.isPlain(row) && row.applet.colorOf(row.due - row.now)) || Kirigami.Theme.textColor
        }

        PlasmaComponents.Label {
            Layout.preferredWidth: row.reminderList.dueWidth
            // Depends on the clock too: "tomorrow" turns into "today" at midnight.
            text: row.now > 0 ? row.applet.describeWhen(row) : ""
            textFormat: Text.PlainText
            font: row.reminderList.timeFont
        }

        RowLayout {
            id: buttons
            spacing: 0
            Layout.preferredWidth: row.reminderList.actionsWidth

            // Keeps the buttons to the right, in the same columns in every row.
            Item {
                Layout.fillWidth: true
            }

            PlasmaComponents.ToolButton {
                visible: row.repeat !== "" && !row.fired
                icon.name: "view-refresh-symbolic"
                display: PlasmaComponents.AbstractButton.IconOnly
                text: "Restart this round"
                PlasmaComponents.ToolTip.text: text
                PlasmaComponents.ToolTip.visible: hovered
                onClicked: row.applet.reset(row.reminderId)
            }

            PlasmaComponents.ToolButton {
                visible: row.stopwatch
                icon.name: row.paused ? "media-playback-start-symbolic" : "media-playback-pause-symbolic"
                display: PlasmaComponents.AbstractButton.IconOnly
                text: row.paused ? "Resume" : "Pause"
                PlasmaComponents.ToolTip.text: text
                PlasmaComponents.ToolTip.visible: hovered
                onClicked: row.applet.setPaused(row.reminderId, !row.paused)
            }

            PlasmaComponents.ToolButton {
                visible: row.stopwatch
                icon.name: "view-refresh-symbolic"
                display: PlasmaComponents.AbstractButton.IconOnly
                text: "Reset"
                PlasmaComponents.ToolTip.text: text
                PlasmaComponents.ToolTip.visible: hovered
                onClicked: row.applet.reset(row.reminderId)
            }

            PlasmaComponents.ToolButton {
                visible: !row.stopwatch
                icon.name: row.noisy ? "audio-volume-high-symbolic" : "audio-volume-muted-symbolic"
                display: PlasmaComponents.AbstractButton.IconOnly
                text: row.noisy ? "Sound on" : "Sound off"
                opacity: row.noisy ? 1 : 0.5
                PlasmaComponents.ToolTip.text: text
                PlasmaComponents.ToolTip.visible: hovered
                onClicked: row.applet.setNoisy(row.reminderId, !row.noisy)
            }

            PlasmaComponents.ToolButton {
                visible: !row.stopwatch
                icon.name: "document-edit-symbolic"
                display: PlasmaComponents.AbstractButton.IconOnly
                text: "Change time"
                checked: row.edited
                PlasmaComponents.ToolTip.text: text
                PlasmaComponents.ToolTip.visible: hovered
                onClicked: row.reminderList.editedId = row.edited ? 0 : row.reminderId
            }

            PlasmaComponents.ToolButton {
                onImplicitWidthChanged: row.reminderList.buttonWidth = implicitWidth
                icon.name: "edit-delete-symbolic"
                display: PlasmaComponents.AbstractButton.IconOnly
                text: "Delete"
                PlasmaComponents.ToolTip.text: text
                PlasmaComponents.ToolTip.visible: hovered
                onClicked: row.applet.remove(row.reminderId)
            }
        }
    }

    Loader {
        Layout.fillWidth: true
        active: row.edited
        visible: active

        sourceComponent: RowLayout {
            id: editor

            // Result of the daemon's Preview: a description or "!error"
            property string preview: ""

            // A repeating timer keeps repeating: only the interval is typed.
            function entered() {
                const text = field.text.trim();
                return row.repeat !== "" && text !== "" && !/^every\b/i.test(text) ? "every " + text : text;
            }

            function save() {
                row.applet.setTime(row.reminderId, entered(), error => {
                    if (error) {
                        editor.preview = "!" + error;
                    } else {
                        row.reminderList.editedId = 0;
                    }
                });
            }

            spacing: Kirigami.Units.largeSpacing

            PlasmaComponents.TextField {
                id: field
                Layout.preferredWidth: Kirigami.Units.gridUnit * 10
                placeholderText: row.repeat !== "" ? "10m, 5m x4" : "15m, 18:30, friday 9:00"
                onTextChanged: {
                    const asked = editor.entered();
                    if (asked === "") {
                        editor.preview = "";
                        return;
                    }
                    row.applet.preview(asked, result => {
                        if (editor.entered() === asked) {
                            editor.preview = result;
                        }
                    });
                }
                onAccepted: editor.save()
                Keys.onEscapePressed: row.reminderList.editedId = 0
                Component.onCompleted: forceActiveFocus()
            }

            PlasmaComponents.Label {
                Layout.fillWidth: true
                readonly property bool isError: editor.preview.startsWith("!")
                text: isError ? editor.preview.slice(1) : editor.preview
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font: Kirigami.Theme.smallFont
                color: isError ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor
            }

            PlasmaComponents.ToolButton {
                icon.name: "dialog-ok-symbolic"
                display: PlasmaComponents.AbstractButton.IconOnly
                text: "Save"
                enabled: editor.preview !== "" && !editor.preview.startsWith("!")
                PlasmaComponents.ToolTip.text: text
                PlasmaComponents.ToolTip.visible: hovered
                onClicked: editor.save()
            }
        }
    }
}
