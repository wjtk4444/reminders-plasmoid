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
    property font nameFont
    property font timeFont
    property real nameWidth

    readonly property bool edited: applet.editedId === reminderId
    readonly property double remaining: due - now
    // The time goes under the name when they do not fit side by side.
    readonly property bool singleLine: width >= nameWidth + times.implicitWidth + buttons.implicitWidth + 2 * Kirigami.Units.largeSpacing

    spacing: 0

    RowLayout {
        Layout.fillWidth: true
        spacing: Kirigami.Units.largeSpacing

        GridLayout {
            Layout.fillWidth: true
            columns: row.singleLine ? 2 : 1
            columnSpacing: Kirigami.Units.largeSpacing
            rowSpacing: 0

            PlasmaComponents.Label {
                id: nameLabel
                Layout.fillWidth: true
                text: row.name
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font: row.nameFont

                HoverHandler {
                    id: nameHover
                }
                PlasmaComponents.ToolTip.text: row.name
                PlasmaComponents.ToolTip.visible: nameHover.hovered && truncated
            }

            // Monospace and padded, so that everything lines up between rows:
            // 02m 29s  today     at 06:32
            // 16h 24m  wednesday at 20:00
            Row {
                id: times
                spacing: timeSpace.width * 2

                TextMetrics {
                    id: timeSpace
                    font: row.timeFont
                    text: "0"
                }

                PlasmaComponents.Label {
                    text: row.remaining > 0 ? row.applet.describeLeft(row.remaining) : "overdue"
                    textFormat: Text.PlainText
                    font: row.timeFont
                    color: [
                        Kirigami.Theme.textColor,
                        Kirigami.Theme.neutralTextColor,
                        Kirigami.Theme.negativeTextColor
                    ][row.applet.urgencyOf(row.remaining)]
                }

                PlasmaComponents.Label {
                    // Depends on the clock too: "tomorrow" turns into "today" at midnight.
                    text: row.now > 0 ? row.applet.describeDay(row.due, 9) : ""
                    textFormat: Text.PlainText
                    font: row.timeFont
                }
            }
        }

        RowLayout {
            id: buttons
            spacing: 0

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
                onClicked: row.applet.editedId = row.edited ? 0 : row.reminderId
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
                        row.applet.editedId = 0;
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
                Keys.onEscapePressed: row.applet.editedId = 0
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
