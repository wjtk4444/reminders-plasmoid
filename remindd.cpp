// Reminder daemon. Keeps the reminders on disk, shows them as notifications,
// answers KRunner ("rmd 10 tea") and serves the list to the Plasma widget.

#include "timeparse.hpp"

#include <QCoreApplication>
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusContext>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusServiceWatcher>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMap>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSettings>
#include <QSocketNotifier>
#include <QStandardPaths>
#include <QTimer>

#include <canberra.h>
#include <cerrno>
#include <cstring>
#include <sys/timerfd.h>
#include <unistd.h>

const QString busName = "io.github.wjtk4444.Remind";
// Owned only while there are reminders: the system tray loads the widget when
// it appears and unloads it when it goes away.
const QString activeBusName = busName + ".Active";
const QString notifyName = "org.freedesktop.Notifications";
const QString notifyPath = "/org/freedesktop/Notifications";
const QString iconName = "chronometer-symbolic";
constexpr int maxPostponeMinutes = 24 * 60;
constexpr int maxRepeatTimes = 999;
constexpr int maxColorMinutes = 7 * 24 * 60;

// Settings live in ~/.config/remindrc
namespace settings
{

const QString configDir = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation);

// The setters return an error, empty on success.
QString write(const QString &key, const QVariant &value)
{
    QSettings file(configDir + "/remindrc", QSettings::IniFormat);
    file.setValue(key, value);
    file.sync();
    return file.status() == QSettings::NoError ? QString() : "Could not write " + file.fileName();
}

// Name from the sound theme or a path to a file.
QString sound()
{
    return QSettings(configDir + "/remindrc", QSettings::IniFormat).value("sound", "alarm-clock-elapsed").toString();
}

QString setSound(const QString &sound)
{
    if (sound.isEmpty()) {
        return "No sound given";
    }
    if (sound.startsWith('/') && !QFileInfo(sound).isFile()) {
        return "No such file: " + sound;
    }
    return write("sound", sound);
}

QString soundTheme()
{
    return QSettings(configDir + "/kdeglobals", QSettings::IniFormat).value("Sounds/Theme", "ocean").toString();
}

// Whether the sound is played again until the reminder is answered.
bool repeat()
{
    return QSettings(configDir + "/remindrc", QSettings::IniFormat).value("repeat", false).toBool();
}

QString setRepeat(bool enabled)
{
    return write("repeat", enabled);
}

// How many times at most, 0: no limit.
int repeatTimes()
{
    const int times = QSettings(configDir + "/remindrc", QSettings::IniFormat).value("repeatTimes", 0).toInt();
    return times >= 0 && times <= maxRepeatTimes ? times : 0;
}

QString setRepeatTimes(const QString &text)
{
    bool ok = false;
    const int times = text.toInt(&ok);
    if (!ok || times < 0 || times > maxRepeatTimes) {
        return QString("Repeat has to be 0 to %1 times").arg(maxRepeatTimes);
    }
    return write("repeatTimes", times);
}

// Minutes added by the quick button in the notification.
int postpone()
{
    const int minutes = QSettings(configDir + "/remindrc", QSettings::IniFormat).value("postpone", 3).toInt();
    return minutes >= 1 && minutes <= maxPostponeMinutes ? minutes : 3;
}

QString setPostpone(int minutes)
{
    if (minutes < 1 || minutes > maxPostponeMinutes) {
        return QString("Postpone has to be 1 to %1 minutes").arg(maxPostponeMinutes);
    }
    return write("postpone", minutes);
}

// Clicking the notification finishes the reminder, instead of a button.
bool clickToClose()
{
    return QSettings(configDir + "/remindrc", QSettings::IniFormat).value("clickToClose", false).toBool();
}

QString setClickToClose(bool enabled)
{
    return write("clickToClose", enabled);
}

// For the list opened in a window.
bool alwaysOnTop()
{
    return QSettings(configDir + "/remindrc", QSettings::IniFormat).value("alwaysOnTop", true).toBool();
}

QString setAlwaysOnTop(bool enabled)
{
    return write("alwaysOnTop", enabled);
}

// The panel of the tray icon: whether it stays open and its size, "650x440".
bool panelPinned()
{
    return QSettings(configDir + "/remindrc", QSettings::IniFormat).value("panelPinned", false).toBool();
}

QString setPanelPinned(bool enabled)
{
    return write("panelPinned", enabled);
}

QString checkPanelSize(const QString &size)
{
    static const QRegularExpression pattern("^[1-9][0-9]{1,4}x[1-9][0-9]{1,4}$");
    return pattern.match(size).hasMatch() ? QString() : "Not a size: " + size;
}

QString panelSize()
{
    // Not "panelSize": the first version saved a size there that nobody chose.
    const QString size = QSettings(configDir + "/remindrc", QSettings::IniFormat).value("panelUserSize").toString();
    return checkPanelSize(size).isEmpty() ? size : "650x440";
}

QString setPanelSize(const QString &size)
{
    const QString error = checkPanelSize(size);
    return error.isEmpty() && size != panelSize() ? write("panelUserSize", size) : error;
}

// Colors of the tray icon and of the list, used when less than "minutes" are
// left. The last one is for overdue reminders.
const QString defaultColors = R"([{"active":true,"minutes":10,"color":"#f0d000"},)"
                              R"({"active":true,"minutes":5,"color":"#f67400"},)"
                              R"({"active":true,"minutes":3,"color":"#da4453"},)"
                              R"({"active":true,"minutes":0,"color":"#a75fe0"}])";

QString checkColors(const QString &json)
{
    static const QRegularExpression colorPattern("^#[0-9a-fA-F]{6}$");
    const QJsonArray levels = QJsonDocument::fromJson(json.toUtf8()).array();
    if (levels.size() != 4) {
        return "Expected 4 colors";
    }
    for (int i = 0; i < levels.size(); ++i) {
        const QJsonObject level = levels[i].toObject();
        const int minutes = level["minutes"].toInt(-1);
        if (!level["active"].isBool()) {
            return "A color has to be active or not";
        }
        if (i < 3 ? minutes < 1 || minutes > maxColorMinutes : minutes != 0) {
            return QString("The time of a color has to be 1 to %1 minutes").arg(maxColorMinutes);
        }
        if (!colorPattern.match(level["color"].toString()).hasMatch()) {
            return "Not a color: " + level["color"].toString();
        }
    }
    return {};
}

QString colors()
{
    const QString json = QSettings(configDir + "/remindrc", QSettings::IniFormat).value("colors", defaultColors).toString();
    return checkColors(json).isEmpty() ? json : defaultColors;
}

QString setColors(const QString &json)
{
    const QString error = checkColors(json);
    return error.isEmpty() ? write("colors", json) : error;
}

// Names Plasma can play: from the chosen sound theme and its fallback.
QStringList availableSounds()
{
    QStringList names;
    for (const QString &name : {soundTheme(), QString("freedesktop")}) {
        const auto dirs = QStandardPaths::locateAll(QStandardPaths::GenericDataLocation, "sounds/" + name + "/stereo", QStandardPaths::LocateDirectory);
        for (const QString &dir : dirs) {
            for (const QFileInfo &file : QDir(dir).entryInfoList({"*.oga", "*.ogg", "*.wav"}, QDir::Files)) {
                names << file.completeBaseName();
            }
        }
    }
    names.removeDuplicates();
    names.sort();
    return names;
}

} // namespace settings

struct Reminder {
    int id = 0;
    QString name;
    QDateTime due;
    bool noisy = false;
    bool fired = false; // its time has come, waiting for an answer

    // Repeating timer: "due" is the end of the current round. The next one
    // starts by itself, only the last one is fired and waits for an answer.
    qint64 every = 0; // msecs, 0: does not repeat
    int rounds = 0; // 0: no limit
    int round = 1; // the current one

    // Stopwatch: counts up from "due", which moves forward by every pause.
    bool stopwatch = false;
    qint64 elapsed = -1; // msecs when paused, -1: running
    QDateTime since; // when it was started or reset

    // No time yet, it only waits on the list. "due" is when it was added.
    bool undated = false;

    // "every 5m, 2/4", empty for anything else than a repeating timer
    QString describeRepeat() const
    {
        if (every == 0) {
            return {};
        }
        const QString count = rounds > 0 ? QString("%1/%2").arg(round).arg(rounds) : QString("round %1").arg(round);
        return "every " + timeparse::describeInterval(every) + ", " + count;
    }
};

class Reminders : public QObject
{
    Q_OBJECT

public:
    explicit Reminders(QObject *parent = nullptr)
        : QObject(parent)
        , m_path(QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + "/remind/reminders.json")
    {
        // The wall clock keeps the timer right across suspend and clock changes.
        m_timer = timerfd_create(CLOCK_REALTIME, TFD_NONBLOCK | TFD_CLOEXEC);
        if (m_timer < 0) {
            qFatal("[!] timerfd_create: %s", strerror(errno));
        }
        auto *notifier = new QSocketNotifier(m_timer, QSocketNotifier::Read, this);
        connect(notifier, &QSocketNotifier::activated, this, [this] {
            quint64 expirations;
            [[maybe_unused]] const auto size = read(m_timer, &expirations, sizeof expirations);
            fireDue();
        });
    }

    ~Reminders() override
    {
        close(m_timer);
    }

    void start()
    {
        load();
        Q_EMIT changed();
        fireDue();
    }

    QList<Reminder> list() const
    {
        QList<Reminder> all = m_items.values();
        std::stable_sort(all.begin(), all.end(), [](const Reminder &a, const Reminder &b) {
            // Stopwatches go first, in the order they were started.
            if (a.stopwatch != b.stopwatch) {
                return a.stopwatch;
            }
            // Those without a time go last, in the order they were added.
            if (a.undated != b.undated) {
                return b.undated;
            }
            return a.stopwatch ? a.since < b.since : a.due < b.due;
        });
        return all;
    }

    std::optional<Reminder> find(int id) const
    {
        const auto it = m_items.constFind(id);
        return it == m_items.cend() ? std::nullopt : std::optional(*it);
    }

    // The functions below return an error, empty on success.

    QString add(const QString &text)
    {
        const auto parsed = timeparse::parseEntry(text);
        if (!parsed.error.isEmpty()) {
            return parsed.error;
        }
        Reminder item;
        item.id = m_items.isEmpty() ? 1 : m_items.lastKey() + 1;
        item.name = parsed.name;
        item.due = parsed.due;
        item.noisy = parsed.noisy;
        item.every = parsed.every;
        item.rounds = parsed.rounds;
        item.stopwatch = parsed.stopwatch;
        item.undated = parsed.undated;
        item.since = parsed.stopwatch ? parsed.due : QDateTime();
        return replace(item);
    }

    QString setTime(int id, const QString &text)
    {
        auto item = find(id);
        if (!item) {
            return "No such reminder";
        }
        if (text.trimmed().isEmpty()) {
            return "No time given";
        }
        return edit(id, item->name, text);
    }

    // An empty time leaves the time as it is.
    QString edit(int id, const QString &name, const QString &text)
    {
        auto item = find(id);
        if (!item) {
            return "No such reminder";
        }
        const bool sameTime = text.trimmed().isEmpty();
        if (item->stopwatch && !sameTime) {
            return "A stopwatch has no time to set";
        }
        const auto parsed = sameTime ? timeparse::Result() : timeparse::parseTimeOnly(text);
        if (!parsed.error.isEmpty()) {
            return parsed.error;
        }
        item->name = name.simplified().left(500);
        if (item->name.isEmpty() && (sameTime ? item->undated : parsed.undated)) {
            return "Without a time it needs a name";
        }
        if (sameTime) {
            return replace(*item);
        }
        item->due = parsed.due;
        item->undated = parsed.undated;
        item->noisy = item->noisy || parsed.noisy;
        item->fired = false;
        // A new interval starts from the first round, with the old limit
        // unless there is a new one.
        item->rounds = parsed.every == 0 ? 0 : parsed.rounds > 0 ? parsed.rounds : item->rounds;
        item->every = parsed.every;
        item->round = 1;
        return replace(*item);
    }

    QString setPaused(int id, bool paused)
    {
        auto item = find(id);
        if (!item || !item->stopwatch) {
            return "No such stopwatch";
        }
        const auto now = QDateTime::currentDateTime();
        if (paused && item->elapsed < 0) {
            item->elapsed = std::max<qint64>(item->due.msecsTo(now), 0);
        } else if (!paused && item->elapsed >= 0) {
            item->due = now.addMSecs(-item->elapsed);
            item->elapsed = -1;
        }
        return replace(*item);
    }

    // A repeating timer starts its current round again. A stopwatch goes back
    // to zero, a paused one stays paused.
    QString reset(int id)
    {
        auto item = find(id);
        if (item && item->every > 0 && !item->fired) {
            item->due = afterRounds(*item, QDateTime::currentDateTime(), 1);
            return replace(*item);
        }
        if (!item || !item->stopwatch) {
            return "Nothing to reset";
        }
        item->due = item->since = QDateTime::currentDateTime();
        item->elapsed = item->elapsed < 0 ? -1 : 0;
        return replace(*item);
    }

    QString setNoisy(int id, bool noisy)
    {
        auto item = find(id);
        if (!item) {
            return "No such reminder";
        }
        item->noisy = noisy;
        return replace(*item);
    }

    QString remove(int id)
    {
        auto items = m_items;
        if (!items.remove(id)) {
            return "No such reminder";
        }
        return commit(items);
    }

    // The same, but undo() can bring it back until forgetRemoved().
    QString removeWithUndo(int id)
    {
        const auto item = find(id);
        if (item) {
            m_removed.append(*item);
        }
        const QString error = remove(id);
        if (item && !error.isEmpty()) {
            m_removed.removeLast();
        }
        return error;
    }

    // Bring back the one removed last.
    QString undo()
    {
        if (m_removed.isEmpty()) {
            return "Nothing to undo";
        }
        Reminder item = m_removed.takeLast();
        if (m_items.contains(item.id)) {
            item.id = m_items.lastKey() + 1; // taken by a new one meanwhile
        }
        const QString error = replace(item);
        if (!error.isEmpty()) {
            m_removed.append(item);
        } else if (item.fired) {
            Q_EMIT fired(item); // its notification was closed
        }
        return error;
    }

    void forgetRemoved()
    {
        m_removed.clear();
        Q_EMIT changed();
    }

    bool canUndo() const
    {
        return !m_removed.isEmpty();
    }

Q_SIGNALS:
    void changed();
    void fired(const Reminder &item);

private:
    QString replace(const Reminder &item)
    {
        auto items = m_items;
        items.insert(item.id, item);
        return commit(items);
    }

    // Nothing changes in memory unless it is safely on disk.
    QString commit(const QMap<int, Reminder> &items)
    {
        const QString error = save(items);
        if (!error.isEmpty()) {
            qWarning("[!] Could not save the reminders: %s", qPrintable(error));
            return "Could not save the reminders: " + error;
        }
        m_items = items;
        schedule();
        Q_EMIT changed();
        return {};
    }

    void load()
    {
        QFile file(m_path);
        if (!file.exists()) {
            return;
        }
        QJsonDocument document;
        if (file.open(QIODevice::ReadOnly)) {
            document = QJsonDocument::fromJson(file.readAll());
            file.close();
        }
        if (!document.isArray()) {
            const QString backup = m_path + "." + QDateTime::currentDateTime().toString("yyyyMMdd-HHmmss") + ".bak";
            qWarning("[!] Unreadable reminder file, moving it to %s", qPrintable(backup));
            QFile::rename(m_path, backup);
            return;
        }
        const QJsonArray array = document.array();
        for (const auto &value : array) {
            const QJsonObject object = value.toObject();
            Reminder item;
            item.id = object["id"].toInt();
            item.name = object["name"].toString();
            item.due = QDateTime::fromMSecsSinceEpoch(object["due"].toInteger());
            item.noisy = object["noisy"].toBool();
            item.fired = object["fired"].toBool();
            item.every = std::max<qint64>(object["every"].toInteger(), 0);
            item.rounds = object["rounds"].toInt();
            item.round = object["round"].toInt(1);
            item.stopwatch = object["stopwatch"].toBool();
            item.undated = object["undated"].toBool();
            item.elapsed = object["elapsed"].toInteger(-1);
            item.since = QDateTime::fromMSecsSinceEpoch(object["since"].toInteger());
            if (item.id > 0 && object["due"].toInteger() > 0) {
                m_items.insert(item.id, item);
            }
        }
    }

    QString save(const QMap<int, Reminder> &items) const
    {
        QJsonArray array;
        for (const Reminder &item : items) {
            QJsonObject object{
                {"id", item.id},
                {"name", item.name},
                {"due", item.due.toMSecsSinceEpoch()},
                {"noisy", item.noisy},
                {"fired", item.fired},
            };
            if (item.every > 0) {
                object["every"] = item.every;
                object["rounds"] = item.rounds;
                object["round"] = item.round;
            }
            if (item.stopwatch) {
                object["stopwatch"] = true;
                object["elapsed"] = item.elapsed;
                object["since"] = item.since.toMSecsSinceEpoch();
            }
            if (item.undated) {
                object["undated"] = true;
            }
            array.append(object);
        }
        QDir().mkpath(QFileInfo(m_path).path());
        QSaveFile file(m_path);
        if (!file.open(QIODevice::WriteOnly)) {
            return file.errorString();
        }
        file.setPermissions(QFile::ReadOwner | QFile::WriteOwner);
        file.write(QJsonDocument(array).toJson());
        if (!file.flush() || fsync(file.handle()) != 0 || !file.commit()) {
            return file.errorString();
        }
        return {};
    }

    void schedule()
    {
        qint64 next = 0;
        for (const Reminder &item : std::as_const(m_items)) {
            const qint64 due = item.due.toMSecsSinceEpoch();
            if (!item.fired && !item.stopwatch && !item.undated && (next == 0 || due < next)) {
                next = due;
            }
        }
        // All zeros disarm the timer. A time in the past fires at once.
        itimerspec spec{};
        spec.it_value.tv_sec = next / 1000;
        spec.it_value.tv_nsec = next % 1000 * 1000000;
        if (timerfd_settime(m_timer, TFD_TIMER_ABSTIME, &spec, nullptr) != 0) {
            qWarning("[!] timerfd_settime: %s", strerror(errno));
        }
    }

    void fireDue()
    {
        const auto now = QDateTime::currentDateTime();
        QList<Reminder> due;
        for (Reminder &item : m_items) {
            if (item.fired || item.stopwatch || item.undated || item.due > now) {
                continue;
            }
            if (item.every > 0) {
                nextRound(item, now);
            } else {
                item.fired = true;
            }
            due.append(item);
        }
        if (!due.isEmpty()) {
            // Shown even if this fails. After a restart it would be shown again.
            const QString error = save(m_items);
            if (!error.isEmpty()) {
                qWarning("[!] Could not save the reminders: %s", qPrintable(error));
            }
            Q_EMIT changed();
            for (const Reminder &item : std::as_const(due)) {
                Q_EMIT fired(item);
            }
        }
        schedule();
    }

    static QDateTime afterRounds(const Reminder &item, const QDateTime &from, qint64 rounds)
    {
        // Whole days keep the hour across a DST change.
        constexpr qint64 day = 86400000;
        return item.every % day == 0 ? from.addDays(rounds * (item.every / day)) : from.addMSecs(rounds * item.every);
    }

    // Rounds that ended while the computer was off or asleep count as well.
    static void nextRound(Reminder &item, const QDateTime &now)
    {
        qint64 ended = item.due.msecsTo(now) / item.every + 1;
        if (item.rounds > 0 && item.round + ended > item.rounds) {
            item.fired = true;
            ended = item.rounds - item.round;
        }
        item.round += ended;
        item.due = afterRounds(item, item.due, ended);
        if (!item.fired && item.due <= now) {
            item.due = now.addMSecs(item.every);
        }
    }

    QString m_path;
    QMap<int, Reminder> m_items;
    QList<Reminder> m_removed;
    int m_timer = -1;
};

// Plays with libcanberra, as Plasma does for its notifications. Plasma plays a
// sound only once, when a notification appears, so it cannot repeat it.
class Player : public QObject
{
    Q_OBJECT

public:
    ~Player() override
    {
        reset();
    }

    void play(const QString &sound)
    {
        stop();
        if (!m_context && ca_context_create(&m_context) != CA_SUCCESS) {
            m_context = nullptr;
        }
        ca_proplist *props = nullptr;
        ca_proplist_create(&props);
        const char *key = sound.startsWith('/') ? CA_PROP_MEDIA_FILENAME : CA_PROP_EVENT_ID;
        ca_proplist_sets(props, key, QFile::encodeName(sound).constData());
        ca_proplist_sets(props, CA_PROP_CANBERRA_XDG_THEME_NAME, settings::soundTheme().toUtf8().constData());
        ca_proplist_sets(props, CA_PROP_APPLICATION_NAME, "Remind");

        ++m_current;
        const int result = m_context ? ca_context_play_full(m_context, m_current, props, onFinished, this) : CA_ERROR_NOTAVAILABLE;
        ca_proplist_destroy(props);
        if (result != CA_SUCCESS) {
            finish(m_current, result);
        }
    }

    void stop()
    {
        if (m_context) {
            ca_context_cancel(m_context, m_current);
        }
        ++m_current;
    }

Q_SIGNALS:
    void finished(bool ok);

private:
    // Called from a thread of libcanberra, which must not be called back there.
    static void onFinished(ca_context *, uint32_t id, int result, void *player)
    {
        static_cast<Player *>(player)->finish(id, result);
    }

    void finish(uint32_t id, int result)
    {
        QMetaObject::invokeMethod(this, [this, id, result] {
            if (id != m_current) {
                return; // stopped meanwhile
            }
            if (result != CA_SUCCESS) {
                qWarning("[!] Could not play the sound: %s", ca_strerror(result));
                reset(); // the sound server may have been restarted
            }
            Q_EMIT finished(result == CA_SUCCESS);
        }, Qt::QueuedConnection);
    }

    void reset()
    {
        if (m_context) {
            ca_context_destroy(m_context);
            m_context = nullptr;
        }
    }

    ca_context *m_context = nullptr;
    uint32_t m_current = 0;
};

// Rings for the reminders that wait for an answer, once or repeatedly.
class Ringer : public QObject
{
    Q_OBJECT

public:
    Ringer()
    {
        m_pause.setSingleShot(true);
        connect(&m_pause, &QTimer::timeout, this, &Ringer::ring);
        connect(&m_player, &Player::finished, this, [this](bool ok) {
            for (auto it = m_left.begin(); it != m_left.end();) {
                it = *it == 1 ? m_left.erase(it) : std::next(it);
            }
            for (int &left : m_left) {
                left = std::max(left - 1, 0);
            }
            if (!m_left.isEmpty()) {
                m_pause.start(ok ? 1000 : 5000);
            }
        });
    }

    void start(int id, bool once)
    {
        m_left[id] = settings::repeat() && !once ? settings::repeatTimes() : 1;
        ring();
    }

    void stop(int id)
    {
        if (m_left.remove(id) && m_left.isEmpty()) {
            m_pause.stop();
            m_player.stop();
        }
    }

    void stopAll()
    {
        for (const int id : ringing()) {
            stop(id);
        }
    }

    QList<int> ringing() const
    {
        return m_left.keys();
    }

private:
    void ring()
    {
        m_pause.stop();
        m_player.play(settings::sound());
    }

    Player m_player;
    QTimer m_pause;
    QMap<int, int> m_left; // reminder id -> how many times yet, 0: no limit
};

// One notification per fired reminder, on screen until it is answered. The one
// of a repeating timer is replaced when the next round ends.
class Notifier : public QObject
{
    Q_OBJECT

public:
    explicit Notifier(Reminders &reminders)
        : m_reminders(reminders)
    {
        auto bus = QDBusConnection::sessionBus();
        bus.connect(notifyName, notifyPath, notifyName, "ActionInvoked", this, SLOT(onAction(uint, QString)));
        bus.connect(notifyName, notifyPath, notifyName, "NotificationReplied", this, SLOT(onReply(uint, QString)));
        bus.connect(notifyName, notifyPath, notifyName, "NotificationClosed", this, SLOT(onClosed(uint, uint)));

        // A new server (login, plasmashell restart) knows nothing about the old
        // notifications: show them again.
        auto *watcher = new QDBusServiceWatcher(notifyName, bus, QDBusServiceWatcher::WatchForOwnerChange, this);
        connect(watcher, &QDBusServiceWatcher::serviceOwnerChanged, this, [this](const QString &, const QString &, const QString &owner) {
            m_shown.clear();
            m_ringer.stopAll();
            m_pending.clear();
            ++m_session;
            if (!owner.isEmpty()) {
                showAll();
            }
        });
        connect(&m_reminders, &Reminders::fired, this, [this](const Reminder &item) {
            show(item);
        });
        connect(&m_reminders, &Reminders::changed, this, &Notifier::closeAnswered);
    }

    void showAll()
    {
        for (const Reminder &item : m_reminders.list()) {
            if (item.fired) {
                show(item);
            }
        }
    }

private Q_SLOTS:
    void onAction(uint notification, const QString &action)
    {
        if (!m_shown.contains(notification)) {
            return;
        }
        if (action == "quick") {
            // The number from the button: the setting may have changed since.
            postpone(notification, QString("%1m").arg(m_quickMinutes.value(m_shown.value(notification), settings::postpone())));
        } else if (action == "stop") {
            m_reminders.remove(m_shown.value(notification));
        } else if (action == "close" || action == "default") {
            finish(m_shown.take(notification));
            close(notification);
        }
    }

    void onReply(uint notification, const QString &text)
    {
        if (m_shown.contains(notification)) {
            postpone(notification, text);
        }
    }

    void onClosed(uint notification, uint reason)
    {
        constexpr uint dismissedByUser = 2;
        const auto it = m_shown.constFind(notification);
        if (it == m_shown.cend()) {
            return;
        }
        const int id = *it;
        m_shown.erase(it);
        m_ringer.stop(id);
        // Closed for any other reason, it stays in the widget as overdue.
        if (reason == dismissedByUser) {
            finish(id);
        }
    }

private:
    // The user is done with the notification. A repeating timer goes on.
    void finish(int id)
    {
        m_ringer.stop(id);
        const auto item = m_reminders.find(id);
        if (item && item->fired) {
            m_reminders.remove(id);
        }
    }

    // Whether the notification of a reminder is still up to date.
    bool isCurrent(int id) const
    {
        const auto item = m_reminders.find(id);
        return item && (item->fired || (item->every > 0 && item->round == m_round.value(id)));
    }

    void postpone(uint notification, const QString &text)
    {
        const int id = m_shown.take(notification);
        m_ringer.stop(id);
        const QString error = m_reminders.setTime(id, text);
        close(notification);
        if (!error.isEmpty()) {
            if (const auto item = m_reminders.find(id)) {
                show(*item, error + ". Try 15m, 18:30 or tomorrow 9:00");
            }
        }
    }

    void show(const Reminder &item, const QString &error = {})
    {
        auto bus = QDBusConnection::sessionBus();
        if (m_pending.contains(item.id) || m_shown.values().contains(item.id) || !bus.interface()->isServiceRegistered(notifyName)) {
            return;
        }

        QStringList body;
        if (!error.isEmpty()) {
            body << error.toHtmlEscaped();
        }
        if (item.every > 0) {
            // Round 2 is the current one when the end of round 1 is shown.
            const int ended = item.fired ? item.round : item.round - 1;
            body << (item.rounds > 0 ? QString("Round %1/%2").arg(ended).arg(item.rounds) : QString("Round %1").arg(ended));
        }
        if (item.fired && item.due.secsTo(QDateTime::currentDateTime()) >= 60) {
            body << "Was due " + timeparse::describeDay(item.due);
        }

        QVariantMap hints{
            {"urgency", QVariant::fromValue(uchar(2))},
            {"x-kde-reply-placeholder-text", "15m, 18:30, tomorrow 9:00"},
            {"x-kde-reply-submit-button-text", "Postpone"},
            {"x-kde-reply-submit-button-icon-name", iconName},
            {"suppress-sound", true}, // see Ringer
        };

        // Plasma always puts the inline reply first. "default" is a click on the
        // notification itself, it has no button.
        const int minutes = settings::postpone();
        m_quickMinutes[item.id] = minutes;
        QStringList actions;
        if (item.every == 0) {
            actions << "inline-reply" << "Postpone..." << "quick" << QString("+%1 min").arg(minutes);
        } else if (!item.fired) {
            actions << "stop" << "Stop";
        }
        actions << (settings::clickToClose() ? "default" : "close") << "Close";
        m_round[item.id] = item.round;

        auto call = QDBusMessage::createMethodCall(notifyName, notifyPath, notifyName, "Notify");
        call << "Remind" << 0u << iconName << item.name << body.join('\n') << actions << hints << 0;
        m_pending.insert(item.id);
        const int session = m_session;
        const int id = item.id;
        // The error is an answer to the user, no need to ring again.
        const bool ring = item.noisy && error.isEmpty();
        const bool ringOnce = !item.fired;
        auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(call), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher, id, session, ring, ringOnce] {
            watcher->deleteLater();
            const QDBusPendingReply<uint> reply = *watcher;
            if (session != m_session) {
                return; // sent to a server that is gone
            }
            m_pending.remove(id);
            if (reply.isError()) {
                qWarning("[!] Could not show a notification: %s", qPrintable(reply.error().message()));
                // Plasma refuses the same text twice in a second, as with two
                // reminders without a name.
                if (reply.error().name().endsWith("ExcessNotificationGeneration")) {
                    QTimer::singleShot(1500, this, &Notifier::showAll);
                }
                return;
            }
            m_shown.insert(reply.value(), id);
            if (ring) {
                m_ringer.start(id, ringOnce);
            }
            closeAnswered(); // it may have been answered in the widget meanwhile
        });
    }

    void close(uint notification)
    {
        auto call = QDBusMessage::createMethodCall(notifyName, notifyPath, notifyName, "CloseNotification");
        call << notification;
        QDBusConnection::sessionBus().call(call, QDBus::NoBlock);
    }

    // Close notifications of reminders moved or deleted in the widget.
    void closeAnswered()
    {
        for (const int id : m_ringer.ringing()) {
            const auto item = m_reminders.find(id);
            if (!isCurrent(id) || !item->noisy) {
                m_ringer.stop(id);
            }
        }
        for (auto it = m_shown.begin(); it != m_shown.end();) {
            if (isCurrent(it.value())) {
                ++it;
                continue;
            }
            close(it.key());
            it = m_shown.erase(it);
        }
    }

    Reminders &m_reminders;
    Ringer m_ringer;
    QMap<uint, int> m_shown; // notification id -> reminder id
    QSet<int> m_pending; // reminder ids sent, not confirmed yet
    QMap<int, int> m_round; // reminder id -> its round when it was shown
    QMap<int, int> m_quickMinutes; // reminder id -> minutes on its quick button
    int m_session = 0;
};

// Wire types of org.kde.krunner1.
struct RunnerMatch {
    QString id;
    QString text;
    QString icon;
    int categoryRelevance = 100;
    double relevance = 1;
    QVariantMap properties;
};
Q_DECLARE_METATYPE(RunnerMatch)

struct RunnerAction {
    QString id;
    QString text;
    QString icon;
};
Q_DECLARE_METATYPE(RunnerAction)

QDBusArgument &operator<<(QDBusArgument &argument, const RunnerMatch &match)
{
    argument.beginStructure();
    argument << match.id << match.text << match.icon << match.categoryRelevance << match.relevance << match.properties;
    argument.endStructure();
    return argument;
}

const QDBusArgument &operator>>(const QDBusArgument &argument, RunnerMatch &match)
{
    argument.beginStructure();
    argument >> match.id >> match.text >> match.icon >> match.categoryRelevance >> match.relevance >> match.properties;
    argument.endStructure();
    return argument;
}

QDBusArgument &operator<<(QDBusArgument &argument, const RunnerAction &action)
{
    argument.beginStructure();
    argument << action.id << action.text << action.icon;
    argument.endStructure();
    return argument;
}

const QDBusArgument &operator>>(const QDBusArgument &argument, RunnerAction &action)
{
    argument.beginStructure();
    argument >> action.id >> action.text >> action.icon;
    argument.endStructure();
    return argument;
}

// "every 5m, 4 times"
QString describeEvery(const timeparse::Result &parsed)
{
    const QString text = "every " + timeparse::describeInterval(parsed.every);
    return parsed.rounds > 0 ? text + QString(", %1 times").arg(parsed.rounds) : text;
}

class Runner : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.kde.krunner1")

public:
    explicit Runner(Reminders &reminders)
        : m_reminders(reminders)
    {
    }

public Q_SLOTS:
    QVariantMap Config()
    {
        return {{"TriggerWords", QStringList{"rmd", "remind"}}};
    }

    QList<RunnerAction> Actions()
    {
        return {{"delete", "Delete reminder", "edit-delete"}};
    }

    QList<RunnerMatch> Match(const QString &query)
    {
        static const QRegularExpression trigger(R"(^\s*(?:rmd|remind)(?:\s+(.*))?$)", QRegularExpression::CaseInsensitiveOption);
        const auto match = trigger.match(query);
        if (!match.hasMatch()) {
            return {};
        }

        const QString text = match.captured(1).trimmed();
        if (text.isEmpty()) {
            QList<RunnerMatch> rows{makeRow("hint", "rmd <time> [name]", "10, 1h30m, 15:30, friday 9:00, 23.01 20:00; every 5m x4; start; 0 for no time; -n for sound")};
            const auto now = QDateTime::currentDateTime();
            for (const Reminder &item : m_reminders.list()) {
                auto row = makeRow(QString("item:%1").arg(item.id), withName(describe(item, now), item.name), {});
                row.properties["actions"] = QStringList{"delete"};
                row.relevance = 0.9 - 0.001 * rows.size();
                rows.append(row);
            }
            return rows;
        }

        const auto now = QDateTime::currentDateTime();
        const auto parsed = timeparse::parseEntry(text, now);
        if (!parsed.error.isEmpty()) {
            return {makeRow("hint", parsed.error, "Examples: 10, 1h30m, 15:30, friday 9:00, 23.01 20:00")};
        }
        // The time comes first: KRunner may cut the text or hide the subtext.
        QString title = "in " + timeparse::describeLeft(now.msecsTo(parsed.due)) + ", " + timeparse::describeDay(parsed.due, now);
        if (parsed.undated) {
            title = "no time yet";
        } else if (parsed.stopwatch) {
            title = "start a stopwatch";
        } else if (parsed.every > 0) {
            title = describeEvery(parsed) + ", first " + timeparse::describeDay(parsed.due, now);
        }
        return {makeRow("add:" + text, withName(title, parsed.name), parsed.noisy ? "with sound" : "")};
    }

    void Run(const QString &matchId, const QString &actionId)
    {
        if (matchId.startsWith("add:")) {
            m_reminders.add(matchId.mid(4));
        } else if (matchId.startsWith("item:") && actionId == "delete") {
            m_reminders.remove(matchId.mid(5).toInt());
        }
    }

    void Teardown()
    {
    }

    void SetActivationToken(const QString &)
    {
    }

private:
    static QString withName(const QString &text, const QString &name)
    {
        return name.isEmpty() ? text : text + ": " + name;
    }

    static QString describe(const Reminder &item, const QDateTime &now)
    {
        if (item.undated) {
            return "no time yet";
        }
        if (item.stopwatch) {
            const bool paused = item.elapsed >= 0;
            return "stopwatch, " + timeparse::describeLeft(paused ? item.elapsed : item.due.msecsTo(now)) + (paused ? ", paused" : "");
        }
        if (item.every > 0) {
            return (item.fired ? QString("done") : timeparse::describeLeft(now.msecsTo(item.due))) + ", " + item.describeRepeat();
        }
        return (item.fired ? QString("overdue") : timeparse::describeLeft(now.msecsTo(item.due))) + ", " + timeparse::describeDay(item.due, now);
    }

    static RunnerMatch makeRow(const QString &id, const QString &text, const QString &subtext)
    {
        RunnerMatch row;
        row.id = id;
        row.text = text;
        row.icon = iconName;
        row.properties = {{"subtext", subtext}, {"category", "Reminders"}, {"actions", QStringList{}}};
        return row;
    }

    Reminders &m_reminders;
};

// Interface of the widget. Strings only, to keep its QML side simple.
class Service : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "io.github.wjtk4444.Remind")

public:
    explicit Service(Reminders &reminders)
        : m_reminders(reminders)
    {
        connect(&m_reminders, &Reminders::changed, this, [this] {
            Q_EMIT Changed(List());

            // The widget has to stay for as long as it offers to undo.
            const bool active = !m_reminders.list().isEmpty() || m_reminders.canUndo();
            if (active != m_active) {
                auto bus = QDBusConnection::sessionBus();
                m_active = active ? bus.registerService(activeBusName) : !bus.unregisterService(activeBusName);
            }
        });
    }

public Q_SLOTS:
    // JSON, stopwatches, then the rest, soonest first, then those without a time.
    // Times are in ms, "due" and "since" are unix times:
    // [{"id", "name", "due", "noisy", "fired", "repeat" ("every 5m, 2/4" or ""),
    //   "stopwatch", "elapsed" (-1 when not paused), "since", "undated"}]
    QString List()
    {
        QJsonArray array;
        for (const Reminder &item : m_reminders.list()) {
            array.append(QJsonObject{
                {"id", item.id},
                {"name", item.name},
                {"due", item.due.toMSecsSinceEpoch()},
                {"noisy", item.noisy},
                {"fired", item.fired},
                {"repeat", item.describeRepeat()},
                {"stopwatch", item.stopwatch},
                {"elapsed", item.elapsed},
                {"since", item.stopwatch ? item.since.toMSecsSinceEpoch() : 0},
                {"undated", item.undated},
            });
        }
        return QJsonDocument(array).toJson(QJsonDocument::Compact);
    }

    // "friday 9:00" -> "friday at 09:00, in 02d 14h", or an error after "!"
    QString Preview(const QString &time)
    {
        const auto now = QDateTime::currentDateTime();
        const auto parsed = timeparse::parseTimeOnly(time, now);
        if (!parsed.error.isEmpty()) {
            return "!" + parsed.error;
        }
        if (parsed.undated) {
            return "no time";
        }
        if (parsed.every > 0) {
            return describeEvery(parsed);
        }
        return timeparse::describeDay(parsed.due, now) + ", in " + timeparse::describeLeft(now.msecsTo(parsed.due));
    }

    // These return an error, empty on success.
    QString Add(const QString &text)
    {
        return m_reminders.add(text);
    }

    QString SetTime(int id, const QString &time)
    {
        return m_reminders.setTime(id, time);
    }

    // An empty time leaves the time as it is.
    QString Edit(int id, const QString &name, const QString &time)
    {
        return m_reminders.edit(id, name, time);
    }

    QString SetNoisy(int id, bool noisy)
    {
        return m_reminders.setNoisy(id, noisy);
    }

    // For stopwatches, Reset also for repeating timers
    QString SetPaused(int id, bool paused)
    {
        return m_reminders.setPaused(id, paused);
    }

    QString Reset(int id)
    {
        return m_reminders.reset(id);
    }

    QString Remove(int id)
    {
        return m_reminders.remove(id);
    }

    QString RemoveWithUndo(int id)
    {
        return m_reminders.removeWithUndo(id);
    }

    QString Undo()
    {
        return m_reminders.undo();
    }

    void ForgetRemoved()
    {
        m_reminders.forgetRemoved();
    }

    QString Sound()
    {
        return settings::sound();
    }

    QString SetSound(const QString &sound)
    {
        return settings::setSound(sound);
    }

    // In minutes, as text like everything here
    QString Postpone()
    {
        return QString::number(settings::postpone());
    }

    QString SetPostpone(const QString &minutes)
    {
        return settings::setPostpone(minutes.toInt());
    }

    // "true" or "false"
    QString ClickToClose()
    {
        return settings::clickToClose() ? "true" : "false";
    }

    QString SetClickToClose(const QString &enabled)
    {
        return settings::setClickToClose(enabled == "true");
    }

    QString AlwaysOnTop()
    {
        return settings::alwaysOnTop() ? "true" : "false";
    }

    QString SetAlwaysOnTop(const QString &enabled)
    {
        const QString error = settings::setAlwaysOnTop(enabled == "true");
        // An open window follows at once.
        Q_EMIT AlwaysOnTopChanged(AlwaysOnTop());
        return error;
    }

    QString PanelPinned()
    {
        return settings::panelPinned() ? "true" : "false";
    }

    QString SetPanelPinned(const QString &enabled)
    {
        return settings::setPanelPinned(enabled == "true");
    }

    QString PanelSize()
    {
        return settings::panelSize();
    }

    QString SetPanelSize(const QString &size)
    {
        return settings::setPanelSize(size);
    }

    // JSON: [{"active", "minutes", "color" ("#rrggbb")}], 4 of them, the last one for overdue
    QString Colors()
    {
        return settings::colors();
    }

    QString DefaultColors()
    {
        return settings::defaultColors;
    }

    QString SetColors(const QString &colors)
    {
        const QString error = settings::setColors(colors);
        Q_EMIT ColorsChanged(Colors());
        return error;
    }

    // JSON: ["alarm-clock-elapsed", ...]
    QString Sounds()
    {
        return QJsonDocument(QJsonArray::fromStringList(settings::availableSounds())).toJson(QJsonDocument::Compact);
    }

    // "true" or "false"
    QString Repeat()
    {
        return settings::repeat() ? "true" : "false";
    }

    QString SetRepeat(const QString &enabled)
    {
        return settings::setRepeat(enabled == "true");
    }

    // 0: until answered
    QString RepeatTimes()
    {
        return QString::number(settings::repeatTimes());
    }

    QString SetRepeatTimes(const QString &times)
    {
        return settings::setRepeatTimes(times);
    }

    void TestSound(const QString &sound)
    {
        m_player.play(sound);
    }

Q_SIGNALS:
    void Changed(const QString &list);
    void AlwaysOnTopChanged(const QString &enabled);
    void ColorsChanged(const QString &colors);

private:
    Reminders &m_reminders;
    Player m_player; // apart from the reminders, a test does not end them
    bool m_active = false;
};

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);

    qDBusRegisterMetaType<RunnerMatch>();
    qDBusRegisterMetaType<QList<RunnerMatch>>();
    qDBusRegisterMetaType<RunnerAction>();
    qDBusRegisterMetaType<QList<RunnerAction>>();

    auto bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        qCritical("[!] No session bus");
        return 1;
    }

    Reminders reminders;
    Notifier notifier(reminders);
    Runner runner(reminders);
    Service service(reminders);

    // The name goes last, a call may come as soon as it is taken. It also makes
    // sure that only one daemon touches the file.
    if (!bus.registerObject("/runner", &runner, QDBusConnection::ExportAllSlots)
        || !bus.registerObject("/remind", &service, QDBusConnection::ExportAllSlots | QDBusConnection::ExportAllSignals)
        || !bus.registerService(busName)) {
        qCritical("[!] Could not register on the bus, is another remindd running?");
        return 1;
    }

    reminders.start();
    notifier.showAll();
    qInfo("[x] ready");
    return app.exec();
}

#include "remindd.moc"
