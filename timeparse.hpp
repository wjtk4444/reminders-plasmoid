// Parser of "<time> [name]", "0 <name>", "every <duration> [x4] [name]" and "start [name]", as typed in KRunner, in the list and in the notification.
#pragma once

#include <QDateTime>
#include <QRegularExpression>
#include <QStringList>

#include <cmath>
#include <optional>

namespace timeparse
{

struct Result {
    QDateTime due;
    QString name;
    bool noisy = false;
    qint64 every = 0; // msecs between the rounds of a repeating timer
    int rounds = 0; // how many of them, 0: no limit
    bool stopwatch = false;
    bool undated = false; // no time yet, "due" is now
    QString error; // empty on success
};

inline const QTime defaultTime{9, 0};
inline constexpr int maxYears = 10;
inline constexpr qint64 minEvery = 10000;

namespace detail
{

struct Unit {
    int rank; // s = 0 ... w = 4
    qint64 seconds;
};

inline std::optional<Unit> unitFromWord(const QString &word)
{
    static const QList<QPair<QStringList, Unit>> units{
        {{"s", "sec", "secs", "second", "seconds"}, {0, 1}},
        {{"m", "min", "mins", "minute", "minutes"}, {1, 60}},
        {{"h", "hr", "hrs", "hour", "hours"}, {2, 3600}},
        {{"d", "day", "days"}, {3, 86400}},
        {{"w", "week", "weeks"}, {4, 604800}},
    };
    for (const auto &[words, unit] : units) {
        if (words.contains(word)) {
            return unit;
        }
    }
    return std::nullopt;
}

inline double toNumber(QString text)
{
    return text.replace(',', '.').toDouble();
}

// Sum of units, applied to a date. Whole days and weeks keep the wall clock
// time across a DST change, everything else is elapsed time.
struct Duration {
    double seconds = 0;
    qint64 days = 0;
    int lastRank = 5;

    bool add(double value, Unit unit)
    {
        // Units have to go from the largest to the smallest: 1d 2h, not 2h 1d.
        if (unit.rank >= lastRank) {
            return false;
        }
        lastRank = unit.rank;
        if (unit.rank >= 3 && value == std::floor(value) && value < 1e6) {
            days += qint64(value) * (unit.seconds / 86400);
        } else {
            seconds += value * unit.seconds;
        }
        return true;
    }
};

// Add a token made only of numbers with units, like "20s" or "1d2h".
inline bool addDurationToken(const QString &token, Duration &duration)
{
    static const QRegularExpression whole(R"(^(\d+([.,]\d+)?[a-z]+)+$)");
    static const QRegularExpression part(R"((\d+(?:[.,]\d+)?)([a-z]+))");
    if (!whole.match(token).hasMatch()) {
        return false;
    }
    Duration sum = duration;
    for (auto it = part.globalMatch(token); it.hasNext();) {
        const auto match = it.next();
        const auto unit = unitFromWord(match.captured(2));
        if (!unit || !sum.add(toNumber(match.captured(1)), *unit)) {
            return false;
        }
    }
    duration = sum;
    return true;
}

inline std::optional<QTime> parseClock(const QString &token)
{
    static const QRegularExpression regex(R"(^(\d{1,2}):(\d{2})$)");
    const auto match = regex.match(token);
    const QTime time(match.captured(1).toInt(), match.captured(2).toInt());
    if (!match.hasMatch() || !time.isValid()) {
        return std::nullopt;
    }
    return time;
}

inline int weekdayFromWord(const QString &word)
{
    static const QList<QStringList> days{
        {"mon", "monday"},
        {"tue", "tues", "tuesday"},
        {"wed", "wednesday"},
        {"thu", "thur", "thurs", "thursday"},
        {"fri", "friday"},
        {"sat", "saturday"},
        {"sun", "sunday"},
    };
    for (int i = 0; i < days.size(); ++i) {
        if (days[i].contains(word)) {
            return i + 1;
        }
    }
    return 0;
}

} // namespace detail

// Parse a whole entry, with -n / --noisy allowed anywhere.
inline Result parse(const QString &input, const QDateTime &now = QDateTime::currentDateTime())
{
    using namespace detail;

    Result result;
    const auto fail = [&result](const QString &error) {
        result.error = error;
        return result;
    };

    QStringList words = input.simplified().split(' ', Qt::SkipEmptyParts);
    result.noisy = words.removeAll("-n") + words.removeAll("--noisy") > 0;

    qsizetype pos = 0;
    const auto word = [&words, &pos] {
        return pos < words.size() ? words[pos].toLower() : QString();
    };
    const auto skip = [&](const QStringList &fillers) {
        if (pos + 1 < words.size() && fillers.contains(word())) {
            ++pos;
        }
    };

    if (word() == "start") {
        result.stopwatch = true;
        result.noisy = false;
        result.due = now;
        result.name = words.mid(1).join(' ').left(500);
        return result;
    }
    const bool repeating = word() == "every";
    if (repeating) {
        ++pos;
    } else {
        skip({"in", "at", "on"});
    }
    if (word().isEmpty()) {
        return fail("No time given");
    }

    static const QRegularExpression number(R"(^\d+([.,]\d+)?$)");
    static const QRegularExpression shortDate(R"(^(\d{1,2})\.(\d{2})(?:\.(\d{4}))?$)");
    static const QRegularExpression isoDate(R"(^(\d{4})-(\d{2})-(\d{2})$)");

    const QString first = word();
    const QDate today = now.date();

    // Optional clock time after a day. Moves pos past it.
    const auto clockAfterDay = [&] {
        const auto before = pos;
        skip({"at"});
        if (const auto time = parseClock(word())) {
            ++pos;
            return *time;
        }
        pos = before;
        return defaultTime;
    };

    const auto dateMatch = shortDate.match(first);
    const int day = dateMatch.captured(1).toInt();
    const int month = dateMatch.captured(2).toInt();
    const auto isoMatch = isoDate.match(first);
    Duration duration;

    static const QRegularExpression durationStart(R"(^\d+([.,]\d+)?([a-z].*)?$)");
    if (repeating && !durationStart.match(first).hasMatch()) {
        return fail("Not a duration: " + first);
    }

    if (const auto time = repeating ? std::nullopt : parseClock(first)) {
        ++pos;
        result.due = QDateTime(today, *time);
        if (result.due <= now) {
            result.due = QDateTime(today.addDays(1), *time);
        }
    } else if (first.contains(':')) {
        return fail("Not a valid hour: " + first);
    } else if (first == "today" || first == "tomorrow") {
        ++pos;
        result.due = QDateTime(today.addDays(first == "tomorrow"), clockAfterDay());
    } else if (const int weekday = weekdayFromWord(first)) {
        ++pos;
        const QDate date = today.addDays((weekday - today.dayOfWeek() + 7) % 7);
        const QTime time = clockAfterDay();
        result.due = QDateTime(date, time);
        if (result.due <= now) {
            result.due = QDateTime(date.addDays(7), time);
        }
    } else if (isoMatch.hasMatch()) {
        ++pos;
        const QDate date(isoMatch.captured(1).toInt(), isoMatch.captured(2).toInt(), isoMatch.captured(3).toInt());
        if (!date.isValid()) {
            return fail("Not a valid date: " + first);
        }
        result.due = QDateTime(date, clockAfterDay());
    } else if (!repeating && dateMatch.hasMatch() && (dateMatch.hasCaptured(3) || (day >= 1 && month >= 1 && month <= 12))) {
        ++pos;
        const QTime time = clockAfterDay();
        if (dateMatch.hasCaptured(3)) {
            result.due = QDateTime(QDate(dateMatch.captured(3).toInt(), month, day), time);
        } else {
            // The next such day. Up to 8 years ahead because of 29.02.
            for (int year = today.year(); year <= today.year() + 8; ++year) {
                result.due = QDateTime(QDate(year, month, day), time);
                if (result.due.isValid() && result.due > now) {
                    break;
                }
            }
        }
        if (!result.due.isValid()) {
            return fail("Not a valid date: " + first);
        }
    } else {
        if (number.match(first).hasMatch()) {
            ++pos;
            Unit unit{1, 60}; // minutes by default
            if (const auto named = unitFromWord(word())) {
                unit = *named;
                ++pos;
            }
            duration.add(toNumber(first), unit);
        } else {
            while (addDurationToken(word(), duration)) {
                ++pos;
            }
            if (duration.lastRank == 5) {
                return fail("Not a time: " + first);
            }
        }
        if (duration.seconds > maxYears * 366.0 * 86400 || duration.days > maxYears * 366) {
            return fail("Too far ahead");
        }
        if (!repeating && duration.days == 0 && duration.seconds == 0) {
            result.undated = true;
            result.due = now;
            result.name = words.mid(pos).join(' ').left(500);
            return result;
        }
        result.due = now.addDays(duration.days).addMSecs(std::llround(duration.seconds * 1000));
        if (repeating) {
            result.every = duration.days * 86400000 + std::llround(duration.seconds * 1000);
            if (result.every < minEvery) {
                return fail("Repeating needs at least 10 seconds");
            }
            static const QRegularExpression times(R"(^(?:x(\d{1,4})|(\d{1,4})x)$)");
            if (const auto match = times.match(word()); match.hasMatch()) {
                ++pos;
                result.rounds = (match.captured(1) + match.captured(2)).toInt();
                if (result.rounds == 0) {
                    return fail("Not a number of rounds: " + match.captured());
                }
            }
        }
    }

    if (result.due <= now) {
        return fail("This time has already passed");
    }
    if (result.due > now.addYears(maxYears)) {
        return fail("Too far ahead");
    }
    result.name = words.mid(pos).join(' ').left(500);
    return result;
}

// Parse a new entry. Without a time there has to be a name.
inline Result parseEntry(const QString &input, const QDateTime &now = QDateTime::currentDateTime())
{
    Result result = parse(input, now);
    if (result.undated && result.name.isEmpty()) {
        result.error = "Without a time it needs a name";
    }
    return result;
}

// Parse a time alone, with nothing left after it.
inline Result parseTimeOnly(const QString &input, const QDateTime &now = QDateTime::currentDateTime())
{
    Result result = parse(input, now);
    if (result.error.isEmpty() && (result.stopwatch || !result.name.isEmpty())) {
        result.error = "Not a time: " + (result.stopwatch ? input.simplified() : result.name);
    }
    return result;
}

// "today at 15:30", "thursday at 09:00", "12.02 at 20:00"
inline QString describeDay(const QDateTime &due, const QDateTime &now = QDateTime::currentDateTime())
{
    const qint64 days = now.date().daysTo(due.date());
    QString day;
    if (days == 0) {
        day = "today";
    } else if (days == 1) {
        day = "tomorrow";
    } else if (days == -1) {
        day = "yesterday";
    } else if (days > 1 && days < 7) {
        day = QLocale::c().dayName(due.date().dayOfWeek()).toLower();
    } else {
        // The year matters only when the date alone could be misread.
        day = due.toString(days > -300 && days < 300 ? "dd.MM" : "dd.MM.yyyy");
    }
    return day + " at " + due.toString("HH:mm");
}

// All units that are not zero: "5m", "1h 30m"
inline QString describeInterval(qint64 msecs)
{
    static const QList<QPair<qint64, QString>> units{{86400, "d"}, {3600, "h"}, {60, "m"}, {1, "s"}};
    qint64 left = msecs / 1000;
    QStringList parts;
    for (const auto &[size, name] : units) {
        if (left >= size) {
            parts << QString::number(left / size) + name;
            left %= size;
        }
    }
    return parts.join(' ');
}

// Two largest units: "02h 10m"
inline QString describeLeft(qint64 msecs)
{
    static const QList<QPair<qint64, QString>> units{{604800, "w"}, {86400, "d"}, {3600, "h"}, {60, "m"}, {1, "s"}};
    qint64 left = (std::max<qint64>(msecs, 0) + 999) / 1000;
    for (qsizetype i = 0; i + 1 < units.size(); ++i) {
        if (left >= units[i].first) {
            const auto [size, name] = units[i];
            const auto [nextSize, nextName] = units[i + 1];
            return QString("%1%2 %3%4").arg(left / size, 2, 10, QChar('0')).arg(name).arg(left % size / nextSize, 2, 10, QChar('0')).arg(nextName);
        }
    }
    return QString("%1s").arg(left, 2, 10, QChar('0'));
}

} // namespace timeparse
