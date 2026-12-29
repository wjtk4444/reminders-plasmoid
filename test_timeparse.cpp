// make test
#include "timeparse.hpp"

#include <cstdio>

int main()
{
    // A Tuesday
    const QDateTime now(QDate(2026, 12, 29), QTime(7, 30));
    struct Case {
        const char *input;
        const char *due; // empty: has to be rejected
        const char *name = "";
        bool noisy = false;
    };
    const Case cases[]{
        {"5 tea", "2026-12-29 07:35:00", "tea"},
        {"1m", "2026-12-29 07:31:00"},
        {"0.5m", "2026-12-29 07:30:30"},
        {"0,5m", "2026-12-29 07:30:30"},
        {"1.5", "2026-12-29 07:31:30"},
        {"0.25", "2026-12-29 07:30:15"},
        {"3m 20s", "2026-12-29 07:33:20"},
        {"3m 20s Tea Time", "2026-12-29 07:33:20", "Tea Time"},
        {"1d2h", "2026-12-30 09:30:00"},
        {"1d 2h x", "2026-12-30 09:30:00", "x"},
        {"2w1d", "2027-01-13 07:30:00"},
        {"5 minutes eggs", "2026-12-29 07:35:00", "eggs"},
        {"2 days", "2026-12-31 07:30:00"},
        {"in 10 min tea", "2026-12-29 07:40:00", "tea"},
        {"5m 10m run", "2026-12-29 07:35:00", "10m run"},
        {"5 10 apples", "2026-12-29 07:35:00", "10 apples"},
        {"15:30", "2026-12-29 15:30:00"},
        {"at 15:30 call", "2026-12-29 15:30:00", "call"},
        {"7:00", "2026-12-30 07:00:00"},
        {"07:30", "2026-12-30 07:30:00"},
        {"tomorrow 20:00 x", "2026-12-30 20:00:00", "x"},
        {"tomorrow", "2026-12-30 09:00:00"},
        {"tomorrow at 8:15 gym", "2026-12-30 08:15:00", "gym"},
        {"today 20:00", "2026-12-29 20:00:00"},
        {"today 6:00", ""},
        {"friday 09:00 Grandpa", "2027-01-01 09:00:00", "Grandpa"},
        {"Fri", "2027-01-01 09:00:00"},
        {"tue 7:00", "2027-01-05 07:00:00"},
        {"tue 8:00", "2026-12-29 08:00:00"},
        {"23.01 20:00", "2027-01-23 20:00:00"},
        {"30.12 Party", "2026-12-30 09:00:00", "Party"},
        {"1.02", "2027-02-01 09:00:00"},
        {"29.02 10:00", "2028-02-29 10:00:00"},
        {"23.01.2028 20:00", "2028-01-23 20:00:00"},
        {"2027-01-15 12:00", "2027-01-15 12:00:00"},
        {"-n 10 tea", "2026-12-29 07:40:00", "tea", true},
        {"10 --noisy tea", "2026-12-29 07:40:00", "tea", true},
        {"10 tea -n", "2026-12-29 07:40:00", "tea", true},
        {"", ""},
        {"-n", ""},
        {"tea", ""},
        {"5x", ""},
        {"0", ""},
        {"25:00", ""},
        {"12:75", ""},
        {"31.02", ""},
        {"32.01.2028", ""},
        {"01.01.2020", ""},
        {"99999999999999999999", ""},
        {"9999w", ""},
        {"999999999999d", ""},
        {"in", ""},
    };

    int failed = 0;
    for (const Case &test : cases) {
        const auto result = timeparse::parse(test.input, now);
        const QString due = result.error.isEmpty() ? result.due.toString("yyyy-MM-dd HH:mm:ss") : QString();
        const bool ok = due == test.due && (due.isEmpty() || (result.name == test.name && result.noisy == test.noisy));
        if (!ok) {
            ++failed;
            printf("[!] \"%s\": got \"%s\" \"%s\" (%s), expected \"%s\" \"%s\"\n", test.input, qPrintable(due), qPrintable(result.name),
                   qPrintable(result.error), test.due, test.name);
        }
    }
    printf("[%s] %zu cases, %d failed\n", failed ? "!" : "x", std::size(cases), failed);
    return failed != 0;
}
