# remind

Reminders for Plasma 6: set from KRunner, listed in a system tray widget, shown as notifications.

- `remindd` - systemd user service, keeps the reminders in `~/.local/share/remind/reminders.json`
- `remind-runner.desktop` - tells KRunner to ask the daemon
- `plasmoid/` - the tray widget, visible only while there are reminders
- `window.cpp` - a small plugin of the widget, gives the window of the list its own icon

## KRunner

`rmd` or `remind`, then the time and an optional name. `rmd` alone lists the reminders.

| Time | Meaning |
|---|---|
| `10`, `0.5m`, `3m 20s`, `1d2h`, `2w` | from now, a bare number is minutes |
| `15:30` | the next 15:30 |
| `tomorrow 20:00`, `friday 09:00` | day and hour, 09:00 when left out |
| `23.01 20:00`, `23.01.2028`, `2027-01-23` | date, the next one when there is no year |
| `every 5m`, `every 1h30m x4` | repeating timer, without a limit or 4 rounds |
| `start` | stopwatch |
| `0` | no time yet, needs a name; stays at the end of the list until you set a time there |

The rounds of a repeating timer follow each other without waiting for an answer. "Stop" in the notification ends the timer, closing the notification does not. The pencil in the list changes the name and the time, an empty time stays as it was. For a repeating timer it changes the interval and starts from the first round, the reset button only starts the current round again. A stopwatch has pause and reset in the list.

`-n` or `--noisy` turns the sound on. The same syntax works when changing the time in the widget and in "Postpone..." in the notification.

Closing a notification with "Close" (or a click, see the settings) or X finishes the reminder. It stays on screen until then.

A click on the icon opens a panel with a size and a pin of its own, apart from the other popups of the tray. Drag its edge to resize it.

"Undo delete" next to the pin brings back what was deleted since the panel was opened.

The window button next to it opens the list in a window of its own, above the others unless turned off in the settings. It closes with the last reminder and when minimized.

The sound (also repeated, a given number of times or until answered), the quick postpone time, click to close, always on top and the colors are set in the settings of the widget and kept in `~/.config/remindrc`.

## Install

    make && make install
    systemctl --user restart plasma-plasmashell.service

Needs `qt6-base`, `qt6-declarative`, `libcanberra` (all part of a Plasma system) and `pkgconf`. `make test` checks the time parser, `make uninstall` keeps the reminders.
