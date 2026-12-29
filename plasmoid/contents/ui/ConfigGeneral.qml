import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Dialogs
import QtQuick.Layouts
import org.kde.kcmutils as KCMUtils
import org.kde.kirigami as Kirigami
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
        call("SetSound", [sound], soundError => {
            call("SetPostpone", [String(postpone.value)], error => message.text = soundError || error);
        });
    }

    function choose(chosen) {
        if (chosen !== sound) {
            sound = chosen;
            configurationChanged();
        }
    }

    Component.onCompleted: {
        call("Postpone", [], minutes => postpone.value = Number(minutes));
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
