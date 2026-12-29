import QtQuick
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.workspace.dbus as DBus

PlasmoidItem {
    id: root

    readonly property string service: "io.github.wjtk4444.Remind"
    readonly property string path: "/remind"

    // Grows with every change of the reminders.
    property int revision: 0

    // Color of the soonest reminder, for the tray icon. "": the usual one
    property string urgencyColor: ""

    // [{active, minutes, color}], from the settings
    property var colors: []
    onColorsChanged: updateUrgency()

    // How many deleted reminders can be brought back, until the panel closes.
    property int undoCount: 0

    // Whether the panel is open, or was a moment ago: a click on the icon also
    // takes the focus away and closes it, and should not open it again.
    property bool panelOpen: false

    // The list in a window of its own, null when it is closed.
    property var listWindow: null
    property bool alwaysOnTop: true

    Plasmoid.icon: "chronometer-symbolic"
    Plasmoid.status: reminders.count > 0 || undoCount > 0 ? PlasmaCore.Types.ActiveStatus : PlasmaCore.Types.PassiveStatus

    // The menu of the icon
    Plasmoid.contextualActions: [
        PlasmaCore.Action {
            text: "Open in a window"
            icon.name: "window-new-symbolic"
            onTriggered: root.openWindow()
        }
    ]

    toolTipMainText: "Reminders"
    toolTipSubText: ""

    compactRepresentation: TrayIcon {
        applet: root
    }

    // Always the icon, also with a lot of room.
    preferredRepresentation: compactRepresentation

    // Not used: the popup of the tray is replaced with a panel of our own.
    fullRepresentation: Item {
    }
    activationTogglesExpanded: false
    Plasmoid.onActivated: setPanelOpen(!panelOpen)
    onExpandedChanged: {
        if (expanded) {
            Qt.callLater(() => {
                expanded = false;
                setPanelOpen(true);
            });
        }
    }

    ReminderPanel {
        id: panel
        applet: root
        model: reminders
        visualParent: root.compactRepresentationItem ?? root
        onVisibleChanged: {
            if (!visible) {
                panelClosed.restart();
            }
        }
        onResized: size => root.call("SetPanelSize", "(s)", [new DBus.string(size.width + "x" + size.height)])
        onPinToggled: pinned => {
            panel.pinned = pinned;
            root.call("SetPanelPinned", "(s)", [new DBus.string(String(pinned))]);
        }
    }

    Timer {
        id: panelClosed
        interval: 100
        onTriggered: root.panelOpen = panel.visible
    }

    function setPanelOpen(open) {
        if (open) {
            panel.open();
        } else {
            panel.visible = false;
        }
        panelOpen = open;
    }

    onPanelOpenChanged: {
        if (panelOpen) {
            return;
        }
        if (undoCount > 0) {
            undoCount = 0;
            call("ForgetRemoved", "", []);
        }
    }

    Component {
        id: windowComponent

        ListWindow {
            applet: root
            model: reminders
            onClosing: {
                root.listWindow = null;
                destroy();
            }
        }
    }

    // Rows: reminderId and the rest as in List() of the daemon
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

        function dbusColorsChanged(colors) {
            root.colors = JSON.parse(String(colors));
        }

        function dbusAlwaysOnTopChanged(enabled) {
            root.alwaysOnTop = String(enabled) === "true";
        }
    }

    // A check costs next to nothing, and it stays right after a suspend.
    Timer {
        interval: 1000
        repeat: true
        running: reminders.count > 0
        onTriggered: {
            root.updateUrgency();
            root.updateToolTip();
        }
    }

    function openWindow() {
        setPanelOpen(false);
        if (listWindow) {
            listWindow.requestActivate();
            return;
        }
        // Ask first, so that the window does not start with an old setting.
        call("AlwaysOnTop", "", [], enabled => {
            alwaysOnTop = enabled === "true";
            if (!listWindow) {
                listWindow = windowComponent.createObject(root);
            }
        });
    }

    function updateUrgency() {
        // The soonest one is first.
        for (let i = 0; i < reminders.count; ++i) {
            if (isPlain(reminders.get(i))) {
                urgencyColor = colorOf(reminders.get(i).due - Date.now());
                return;
            }
        }
        urgencyColor = "";
    }

    // Repeating timers, stopwatches and those without a time have no colors.
    function isPlain(item) {
        return !item.stopwatch && !item.undated && item.repeat === "";
    }

    // Color of the closest limit that was crossed, "" if none was.
    function colorOf(remaining) {
        let closest = null;
        for (const level of colors) {
            // 0 minutes: overdue
            const crossed = level.minutes > 0 ? remaining < level.minutes * 60000 : remaining <= 0;
            if (level.active && crossed && (!closest || level.minutes < closest.minutes)) {
                closest = level;
            }
        }
        return closest ? closest.color : "";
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

    function edit(id, name, time, callback) {
        call("Edit", "(iss)", [new DBus.int32(id), new DBus.string(name), new DBus.string(time)], callback);
    }

    function setNoisy(id, noisy) {
        call("SetNoisy", "(ib)", [new DBus.int32(id), new DBus.bool(noisy)]);
    }

    function setPaused(id, paused) {
        call("SetPaused", "(ib)", [new DBus.int32(id), new DBus.bool(paused)]);
    }

    function reset(id) {
        call("Reset", "(i)", [new DBus.int32(id)]);
    }

    function remove(id) {
        call("Remove", "(i)", [new DBus.int32(id)]);
    }

    function removeWithUndo(id) {
        call("RemoveWithUndo", "(i)", [new DBus.int32(id)], error => {
            if (!error) {
                ++undoCount;
            }
        });
    }

    function undo() {
        call("Undo", "", [], error => {
            undoCount = error ? 0 : Math.max(undoCount - 1, 0);
        });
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
                fired: item.fired,
                repeat: item.repeat,
                stopwatch: item.stopwatch,
                elapsed: item.elapsed,
                since: item.since,
                undated: item.undated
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
        ++revision;
        updateUrgency();
        updateToolTip();
    }

    // The next reminder, one that does not wait for its time only when there is nothing else.
    function updateToolTip() {
        let next = reminders.count > 0 ? reminders.get(0) : null;
        for (let i = 0; i < reminders.count; ++i) {
            const item = reminders.get(i);
            if (!item.stopwatch && !item.undated) {
                next = item;
                break;
            }
        }
        toolTipSubText = next ? [next.name, describeNext(next)].filter(text => text !== "").join(", ") : "No reminders";
    }

    // "in 5 min", "in 2h 30m, at 15:30", "in 3 days, friday at 09:00"
    function describeNext(item) {
        if (item.stopwatch || item.undated) {
            return describeWhen(item);
        }
        if (item.repeat !== "") {
            return (item.fired ? "done" : describeIn(Math.max(item.due - Date.now(), 1))) + ", " + item.repeat;
        }
        const left = item.due - Date.now();
        if (left <= 0) {
            return "overdue";
        }
        // Up to an hour the time left says it all.
        return left <= 59 * 60000 ? describeIn(left) : describeIn(left) + ", " + describeDue(item.due).replace("today ", "");
    }

    function describeIn(msecs) {
        const seconds = Math.ceil(msecs / 1000);
        const minutes = Math.ceil(seconds / 60);
        if (seconds < 60) {
            return "in " + seconds + " s";
        }
        if (minutes < 60) {
            return "in " + minutes + " min";
        }
        if (minutes < 24 * 60) {
            const rest = minutes % 60;
            return "in " + Math.floor(minutes / 60) + "h" + (rest > 0 ? " " + pad(rest) + "m" : "");
        }
        const days = Math.round(minutes / 1440);
        return "in " + days + (days === 1 ? " day" : " days");
    }

    function pad(number) {
        return String(number).padStart(2, "0");
    }

    // Text of the "Time left" column, for a stopwatch the time it has counted
    function describeTime(item, now) {
        if (item.undated) {
            return "-";
        }
        if (item.stopwatch) {
            return describeElapsed(item.elapsed >= 0 ? item.elapsed : now - item.due);
        }
        if (item.repeat !== "") {
            // The daemon starts the next round, a moment after this one ends.
            return item.fired ? "done" : describeLeft(Math.max(item.due - now, 1));
        }
        return describeLeft(item.due - now);
    }

    // Text of the "Due" column
    function describeWhen(item) {
        if (item.undated) {
            return "not set";
        }
        if (item.stopwatch) {
            return item.elapsed >= 0 ? "paused" : "since " + describeDue(item.since).replace("today at ", "");
        }
        return item.repeat || describeDue(item.due);
    }

    // "03m 24s", "01h 03m 24s"
    function describeElapsed(msecs) {
        const seconds = Math.floor(Math.max(msecs, 0) / 1000);
        const minutes = Math.floor(seconds / 60);
        const text = pad(minutes % 60) + "m " + pad(seconds % 60) + "s";
        return minutes < 60 ? text : pad(Math.floor(minutes / 60)) + "h " + text;
    }

    // The two largest units: "03m 24s", "02w 01d"
    function describeLeft(msecs) {
        if (msecs <= 0) {
            return "overdue";
        }
        const units = [[604800, "w"], [86400, "d"], [3600, "h"], [60, "m"], [1, "s"]];
        const left = Math.ceil(msecs / 1000);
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
    function describeDue(msecs) {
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
        return day + " at " + pad(due.getHours()) + ":" + pad(due.getMinutes());
    }

    Component.onCompleted: {
        call("ForgetRemoved", "", []); // left by a plasmashell that is gone
        call("PanelPinned", "", [], pinned => panel.pinned = pinned === "true");
        call("PanelSize", "", [], text => {
            const [width, height] = text.split("x").map(Number);
            panel.savedSize = Qt.size(width, height);
        });
        call("Colors", "", [], list => colors = JSON.parse(list));
        call("List", "", [], update);
    }
}
