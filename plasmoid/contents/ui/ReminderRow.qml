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
    required property bool undated

    property var applet
    property double now
    property var reminderList

    readonly property bool edited: reminderList.editedId === reminderId
    readonly property bool paused: elapsed >= 0
    spacing: 0

    component ActionButton: PlasmaComponents.ToolButton {
        icon.width: Kirigami.Units.iconSizes.smallMedium
        icon.height: Kirigami.Units.iconSizes.smallMedium
        display: PlasmaComponents.AbstractButton.IconOnly
        PlasmaComponents.ToolTip.text: text
        PlasmaComponents.ToolTip.visible: hovered
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.minimumHeight: row.reminderList.rowHeight
        spacing: row.reminderList.columnSpacing

        PlasmaComponents.Label {
            Layout.fillWidth: true
            text: row.name || "<unnamed>"
            textFormat: Text.PlainText
            wrapMode: row.name ? Text.Wrap : Text.NoWrap
            maximumLineCount: 2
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
            readonly property string when: row.now > 0 ? row.applet.describeWhen(row) : ""
            Layout.preferredWidth: row.reminderList.dueWidth
            // Depends on the clock too: "tomorrow" turns into "today" at midnight.
            text: row.reminderList.tight ? row.reminderList.inTwoLines(when) : when
            textFormat: Text.PlainText
            font: row.reminderList.timeFont
        }

        RowLayout {
            id: buttons
            spacing: 0
            Layout.fillWidth: false
            Layout.preferredWidth: row.reminderList.actionsWidth

            // Four columns: reset, sound, change or pause, delete. This keeps
            // them in place when there is nothing to reset.
            Item {
                Layout.fillWidth: true
            }

            ActionButton {
                visible: row.stopwatch || (row.repeat !== "" && !row.fired)
                icon.name: "view-refresh-symbolic"
                text: row.stopwatch ? "Reset" : "Restart this round"
                onClicked: row.applet.reset(row.reminderId)
            }

            ActionButton {
                enabled: !row.stopwatch
                icon.name: row.noisy ? "audio-volume-high-symbolic" : "audio-volume-muted-symbolic"
                text: row.noisy ? "Sound on" : "Sound off"
                opacity: row.stopwatch ? 0.25 : row.noisy ? 1 : 0.5
                onClicked: row.applet.setNoisy(row.reminderId, !row.noisy)
            }

            ActionButton {
                visible: row.stopwatch
                icon.name: row.paused ? "media-playback-start-symbolic" : "media-playback-pause-symbolic"
                text: row.paused ? "Resume" : "Pause"
                onClicked: row.applet.setPaused(row.reminderId, !row.paused)
            }

            ActionButton {
                visible: !row.stopwatch
                icon.name: "document-edit-symbolic"
                text: "Edit"
                checked: row.edited
                onClicked: row.reminderList.editedId = row.edited ? 0 : row.reminderId
            }

            ActionButton {
                onImplicitWidthChanged: row.reminderList.buttonWidth = implicitWidth
                icon.name: "edit-delete-symbolic"
                text: "Delete"
                onClicked: {
                    if (row.reminderList.canUndo) {
                        row.applet.removeWithUndo(row.reminderId);
                    } else {
                        row.applet.remove(row.reminderId);
                    }
                }
            }
        }
    }

    Loader {
        Layout.fillWidth: true
        active: row.edited
        visible: active

        sourceComponent: GridLayout {
            id: editor

            // Result of the daemon's Preview: a description or "!error"
            property string preview: ""

            // A repeating timer keeps repeating: only the interval is typed.
            function entered() {
                const text = timeField.text.trim();
                return row.repeat !== "" && text !== "" && !/^every\b/i.test(text) ? "every " + text : text;
            }

            function save() {
                row.applet.edit(row.reminderId, nameField.text, entered(), error => {
                    if (error) {
                        editor.preview = "!" + error;
                    } else {
                        row.reminderList.editedId = 0;
                    }
                });
            }

            columns: 3
            columnSpacing: Kirigami.Units.largeSpacing
            rowSpacing: 0

            PlasmaComponents.TextField {
                id: nameField
                Layout.fillWidth: true
                placeholderText: "Name"
                maximumLength: 500
                onAccepted: editor.save()
                Keys.onEscapePressed: row.reminderList.editedId = 0
                // Not a binding: typing must not be lost when the list changes.
                Component.onCompleted: text = row.name
            }

            PlasmaComponents.TextField {
                id: timeField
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

            ActionButton {
                icon.name: "dialog-ok-symbolic"
                text: "Save"
                enabled: !editor.preview.startsWith("!")
                onClicked: editor.save()
            }

            // Always there, so that the list does not jump.
            PlasmaComponents.Label {
                Layout.columnSpan: 3
                Layout.fillWidth: true
                Layout.bottomMargin: Kirigami.Units.smallSpacing
                readonly property bool isError: editor.preview.startsWith("!")
                text: isError ? editor.preview.slice(1) : editor.preview || "An empty time stays as it is"
                horizontalAlignment: Text.AlignRight
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font: Kirigami.Theme.smallFont
                opacity: editor.preview ? 1 : 0.6
                color: isError ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor
            }
        }
    }
}
