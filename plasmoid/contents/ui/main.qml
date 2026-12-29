import QtQuick
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.kirigami as Kirigami
import org.kde.plasma.workspace.dbus as DBus

PlasmoidItem {
    id: root

    readonly property string service: "io.github.wjtk4444.Remind"
    readonly property string path: "/remind"

    // Reminder being edited in the list, 0 if none.
    property int editedId: 0

    // Urgency of the soonest reminder, colors the tray icon.
    property int urgency: 0

    Plasmoid.icon: "chronometer-symbolic"
    Plasmoid.status: reminders.count > 0 ? PlasmaCore.Types.ActiveStatus : PlasmaCore.Types.PassiveStatus

    toolTipMainText: "Reminders"
    toolTipSubText: ""

    switchWidth: Kirigami.Units.gridUnit * 12
    switchHeight: Kirigami.Units.gridUnit * 6

    compactRepresentation: TrayIcon {
        applet: root
    }

    fullRepresentation: ReminderList {
        applet: root
        model: reminders
    }

    // Rows: reminderId, name, due (unix time in ms), noisy, fired
    ListModel {
        id: reminders
    }

    DBus.SignalWatcher {
        busType: DBus.BusType.Session
        service: root.service
        path: root.path
        iface: root.service

        function dbusChanged(list) {
            root.update(String(list));
        }
    }

    // A check costs next to nothing, and it stays right after a suspend.
    Timer {
        interval: 1000
        repeat: true
        running: reminders.count > 0
        onTriggered: root.updateUrgency()
    }

    function updateUrgency() {
        // The soonest one is first.
        urgency = reminders.count > 0 ? urgencyOf(reminders.get(0).due - Date.now()) : 0;
    }

    // 0: calm, 1: less than 5 minutes left, 2: less than 3 or overdue
    function urgencyOf(remaining) {
        if (remaining < 3 * 60000) {
            return 2;
        }
        return remaining < 5 * 60000 ? 1 : 0;
    }

    // Call a method of the daemon. The callback gets the returned string.
    function call(member, signature, args, callback) {
        DBus.SessionBus.asyncCall({
            service: root.service,
            path: root.path,
            iface: root.service,
            member: member,
            signature: signature,
            arguments: args
        }, reply => {
            if (callback) {
                callback(String(reply.value));
            }
        }, reply => {
            console.warn("[!] remindd:", member, reply.error.message);
        });
    }

    function setTime(id, text, callback) {
        call("SetTime", "(is)", [new DBus.int32(id), new DBus.string(text)], callback);
    }

    function setNoisy(id, noisy) {
        call("SetNoisy", "(ib)", [new DBus.int32(id), new DBus.bool(noisy)]);
    }

    function remove(id) {
        call("Remove", "(i)", [new DBus.int32(id)]);
    }

    function preview(text, callback) {
        call("Preview", "(s)", [new DBus.string(text)], callback);
    }

    // Change the model row by row, so that a row being edited stays as it is.
    function update(json) {
        const list = JSON.parse(json);
        list.forEach((item, position) => {
            const row = {
                reminderId: item.id,
                name: item.name,
                due: item.due,
                noisy: item.noisy,
                fired: item.fired
            };
            let current = position;
            while (current < reminders.count && reminders.get(current).reminderId !== item.id) {
                ++current;
            }
            if (current === reminders.count) {
                reminders.insert(position, row);
                return;
            }
            if (current !== position) {
                reminders.move(current, position, 1);
            }
            reminders.set(position, row);
        });
        if (reminders.count > list.length) {
            reminders.remove(list.length, reminders.count - list.length);
        }
        updateUrgency();
        toolTipSubText = list.length > 0 ? list[0].name + ", " + describeDay(list[0].due) : "No reminders";
    }

    function pad(number) {
        return String(number).padStart(2, "0");
    }

    // The two largest units: "03m 24s", "02w 01d"
    function describeLeft(msecs) {
        const units = [[604800, "w"], [86400, "d"], [3600, "h"], [60, "m"], [1, "s"]];
        const left = Math.ceil(Math.max(msecs, 0) / 1000);
        for (let i = 0; i + 1 < units.length; ++i) {
            const [size, name] = units[i];
            const [nextSize, nextName] = units[i + 1];
            if (left >= size) {
                return pad(Math.floor(left / size)) + name + " " + pad(Math.floor(left % size / nextSize)) + nextName;
            }
        }
        return "00m " + pad(left) + "s";
    }

    // "today at 07:13", "thursday at 09:00", "12.02 at 20:00"
    // The day can be padded with spaces to a fixed width.
    function describeDay(msecs, dayWidth = 0) {
        const due = new Date(msecs);
        const now = new Date();
        const midnight = date => Date.UTC(date.getFullYear(), date.getMonth(), date.getDate());
        const days = Math.round((midnight(due) - midnight(now)) / 86400000);
        let day;
        if (days === 0) {
            day = "today";
        } else if (days === 1) {
            day = "tomorrow";
        } else if (days === -1) {
            day = "yesterday";
        } else if (days > 1 && days < 7) {
            day = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"][due.getDay()];
        } else {
            day = pad(due.getDate()) + "." + pad(due.getMonth() + 1);
            // The year matters only when the date alone could be misread.
            if (Math.abs(days) >= 300) {
                day += "." + pad(due.getFullYear() % 100);
            }
        }
        return day.padEnd(dayWidth) + " at " + pad(due.getHours()) + ":" + pad(due.getMinutes());
    }

    onExpandedChanged: {
        if (!expanded) {
            editedId = 0;
        }
    }

    Component.onCompleted: call("List", "", [], update)
}
