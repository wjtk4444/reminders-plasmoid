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

    property var applet
    property double now
    property var reminderList

    readonly property bool edited: reminderList.editedId === reminderId
    readonly property double remaining: due - now
    spacing: 0

    RowLayout {
        Layout.fillWidth: true
        spacing: row.reminderList.columnSpacing

        PlasmaComponents.Label {
            Layout.fillWidth: true
            text: row.name
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font: row.reminderList.nameFont

            HoverHandler {
                id: nameHover
            }
            PlasmaComponents.ToolTip.text: row.name
            PlasmaComponents.ToolTip.visible: nameHover.hovered && truncated
        }

        PlasmaComponents.Label {
            Layout.preferredWidth: row.reminderList.leftWidth
            text: row.applet.describeLeft(row.remaining)
            textFormat: Text.PlainText
            font: row.reminderList.timeFont
            color: row.applet.colorOf(row.remaining) || Kirigami.Theme.textColor
        }

        PlasmaComponents.Label {
            Layout.preferredWidth: row.reminderList.dueWidth
            // Depends on the clock too: "tomorrow" turns into "today" at midnight.
            text: row.now > 0 ? row.applet.describeDue(row.due) : ""
            textFormat: Text.PlainText
            font: row.reminderList.timeFont
        }

        RowLayout {
            id: buttons
            spacing: 0
            onImplicitWidthChanged: row.reminderList.actionsWidth = implicitWidth

            PlasmaComponents.ToolButton {
                icon.name: row.noisy ? "audio-volume-high-symbolic" : "audio-volume-muted-symbolic"
                display: PlasmaComponents.AbstractButton.IconOnly
                text: row.noisy ? "Sound on" : "Sound off"
                opacity: row.noisy ? 1 : 0.5
                PlasmaComponents.ToolTip.text: text
                PlasmaComponents.ToolTip.visible: hovered
                onClicked: row.applet.setNoisy(row.reminderId, !row.noisy)
            }

            PlasmaComponents.ToolButton {
                icon.name: "document-edit-symbolic"
                display: PlasmaComponents.AbstractButton.IconOnly
                text: "Change time"
                checked: row.edited
                PlasmaComponents.ToolTip.text: text
                PlasmaComponents.ToolTip.visible: hovered
                onClicked: row.reminderList.editedId = row.edited ? 0 : row.reminderId
            }

            PlasmaComponents.ToolButton {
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

            function save() {
                row.applet.setTime(row.reminderId, field.text, error => {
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
                placeholderText: "15m, 18:30, friday 9:00"
                onTextChanged: {
                    const asked = text;
                    if (asked.trim() === "") {
                        editor.preview = "";
                        return;
                    }
                    row.applet.preview(asked, result => {
                        if (field.text === asked) {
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
