import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Dialogs
import QtQuick.Layouts
import org.kde.kcmutils as KCMUtils
import org.kde.kirigami as Kirigami
import org.kde.kquickcontrols as KQuickControls
import org.kde.plasma.workspace.dbus as DBus

// The daemon keeps the settings, because the widget is not always loaded.
KCMUtils.SimpleKCM {
    id: page

    // Enables "Apply" in the settings window, which then calls saveConfig().
    signal configurationChanged

    property string sound: ""
    property var sounds: []
    readonly property string service: "io.github.wjtk4444.Remind"

    function call(member, args, callback) {
        DBus.SessionBus.asyncCall({
            service: service,
            path: "/remind",
            iface: service,
            member: member,
            signature: args.length > 0 ? "(s)" : "",
            arguments: args.map(text => new DBus.string(text))
        }, reply => {
            if (callback) {
                callback(String(reply.value));
            }
        }, reply => {
            message.text = "The reminder daemon does not answer: " + reply.error.message;
        });
    }

    function saveConfig() {
        const levels = [];
        for (let i = 0; i < colors.count; ++i) {
            const { active, minutes, color } = colors.get(i);
            levels.push({ active, minutes, color });
        }
        message.text = "";
        [
            ["SetSound", sound],
            ["SetRepeat", String(repeat.checked)],
            ["SetRepeatTimes", String(repeatTimes.value)],
            ["SetPostpone", String(postpone.value)],
            ["SetClickToClose", String(clickToClose.checked)],
            ["SetAlwaysOnTop", String(alwaysOnTop.checked)],
            ["SetColors", JSON.stringify(levels)]
        ].forEach(([member, value]) => call(member, [value], error => {
            message.text = message.text || error;
        }));
    }

    function loadColors(json) {
        colors.clear();
        JSON.parse(json).forEach(level => colors.append(level));
    }

    function changeColor(index, role, value) {
        colors.setProperty(index, role, value);
        configurationChanged();
    }

    // Rows: active, minutes (0: overdue), color
    ListModel {
        id: colors
    }

    function choose(chosen) {
        if (chosen !== sound) {
            sound = chosen;
            configurationChanged();
        }
    }

    Component.onCompleted: {
        call("Postpone", [], minutes => postpone.value = Number(minutes));
        call("Repeat", [], enabled => repeat.checked = enabled === "true");
        call("RepeatTimes", [], times => repeatTimes.value = Number(times));
        call("ClickToClose", [], enabled => clickToClose.checked = enabled === "true");
        call("AlwaysOnTop", [], enabled => alwaysOnTop.checked = enabled === "true");
        call("Colors", [], loadColors);
        call("Sound", [], current => {
            sound = current;
            call("Sounds", [], list => sounds = JSON.parse(list));
        });
    }

    Kirigami.FormLayout {
        RowLayout {
            Kirigami.FormData.label: "Sound:"

            QQC2.ComboBox {
                id: box
                Layout.preferredWidth: Kirigami.Units.gridUnit * 16
                // The current one is always there, also when it is a file.
                model: page.sounds.includes(page.sound) ? page.sounds : [page.sound, ...page.sounds]
                currentIndex: model.indexOf(page.sound)
                displayText: page.sound.split("/").pop()
                onActivated: index => page.choose(model[index])
            }

            QQC2.Button {
                icon.name: "media-playback-start-symbolic"
                text: "Test"
                onClicked: page.call("TestSound", [page.sound])
            }

            QQC2.Button {
                icon.name: "document-open-symbolic"
                text: "File..."
                onClicked: dialog.open()
            }
        }

        QQC2.Label {
            Layout.maximumWidth: Kirigami.Units.gridUnit * 24
            text: "Used by reminders with sound on: -n in KRunner or the speaker in the list."
            wrapMode: Text.WordWrap
            font: Kirigami.Theme.smallFont
        }

        RowLayout {
            QQC2.CheckBox {
                id: repeat
                text: "Repeat"
                onToggled: page.configurationChanged()
            }

            QQC2.SpinBox {
                id: repeatTimes
                enabled: repeat.checked
                from: 0
                to: 999
                editable: true
                textFromValue: value => value === 0 ? "0 (until answered)" : value + " times"
                valueFromText: text => parseInt(text) || 0
                onValueModified: page.configurationChanged()
            }
        }

        QQC2.SpinBox {
            id: postpone
            Kirigami.FormData.label: "Quick postpone:"
            from: 1
            to: 24 * 60
            value: 3
            textFromValue: value => value + " min"
            valueFromText: text => parseInt(text) || 1
            onValueModified: page.configurationChanged()
        }

        QQC2.CheckBox {
            id: clickToClose
            Kirigami.FormData.label: "Notification:"
            text: "Click to close, without the Close button"
            onToggled: page.configurationChanged()
        }

        QQC2.CheckBox {
            id: alwaysOnTop
            Kirigami.FormData.label: "List in a window:"
            text: "Always on top"
            onToggled: page.configurationChanged()
        }

        ColumnLayout {
            Kirigami.FormData.label: "Colors:"
            Kirigami.FormData.labelAlignment: Qt.AlignTop

            Repeater {
                model: colors

                RowLayout {
                    id: level

                    required property int index
                    required property bool active
                    required property int minutes
                    required property string color

                    QQC2.CheckBox {
                        Layout.preferredWidth: Kirigami.Units.gridUnit * 6
                        text: level.minutes > 0 ? "Less than" : "Overdue"
                        checked: level.active
                        onToggled: page.changeColor(level.index, "active", checked)
                    }

                    KQuickControls.ColorButton {
                        enabled: level.active
                        showAlphaChannel: false
                        color: level.color
                        onAccepted: color => page.changeColor(level.index, "color", String(color))
                    }

                    QQC2.SpinBox {
                        visible: level.minutes > 0
                        enabled: level.active
                        from: 1
                        to: 7 * 24 * 60
                        value: level.minutes
                        editable: true
                        textFromValue: value => value + " min"
                        valueFromText: text => parseInt(text) || 1
                        onValueModified: page.changeColor(level.index, "minutes", value)
                    }
                }
            }

            QQC2.Button {
                text: "Default colors"
                icon.name: "edit-undo-symbolic"
                onClicked: page.call("DefaultColors", [], json => {
                    page.loadColors(json);
                    page.configurationChanged();
                })
            }
        }

        QQC2.Label {
            id: message
            Layout.maximumWidth: Kirigami.Units.gridUnit * 24
            visible: text !== ""
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: Kirigami.Theme.negativeTextColor
        }
    }

    FileDialog {
        id: dialog
        nameFilters: ["Sounds (*.oga *.ogg *.wav *.flac)", "All files (*)"]
        onAccepted: page.choose(decodeURIComponent(String(selectedFile).replace(/^file:\/\//, "")))
    }
}
