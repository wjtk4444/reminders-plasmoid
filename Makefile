CXX      ?= g++
CXXFLAGS ?= -O2 -Wall -Wextra
PKG      := Qt6DBus Qt6Core libcanberra
PLUGIN   := plasmoid/contents/ui/native/libremindwindow.so
# -isystem: no warnings from the Qt headers
QTFLAGS  := $(patsubst -I%,-isystem %,$(shell pkg-config --cflags $(PKG)))
MOC      := $(shell pkg-config --variable=libexecdir Qt6Core)/moc

PREFIX   := $(HOME)/.local
DATA     := $(PREFIX)/share
UNITS    := $(HOME)/.config/systemd/user
WIDGET   := io.github.wjtk4444.remind

# Compare the content, not the dates: sources unpacked over an older version may
# be dated before the binary built from it, and make would keep that binary.
SUM      := $(shell cat remindd.cpp timeparse.hpp window.cpp | cksum)
ifneq ($(SUM),$(shell cat .sources 2>/dev/null))
$(shell rm -f remindd remindd.moc window.moc $(PLUGIN); echo "$(SUM)" > .sources)
endif

all: remindd $(PLUGIN)

remindd: remindd.cpp timeparse.hpp remindd.moc
	$(CXX) -std=c++20 -fPIC $(CXXFLAGS) $(QTFLAGS) -I. $< -o $@ $(LDFLAGS) $(shell pkg-config --libs $(PKG))

remindd.moc: remindd.cpp
	$(MOC) $< -o $@

$(PLUGIN): window.cpp window.moc
	$(CXX) -std=c++20 -fPIC -shared $(CXXFLAGS) $(patsubst -I%,-isystem %,$(shell pkg-config --cflags Qt6Qml Qt6Gui)) -I. $< -o $@ $(LDFLAGS) $(shell pkg-config --libs Qt6Qml Qt6Gui)

window.moc: window.cpp
	$(MOC) $(shell pkg-config --cflags-only-I Qt6Qml) $< -o $@

test: test_timeparse
	./test_timeparse

test_timeparse: test_timeparse.cpp timeparse.hpp
	$(CXX) -std=c++20 -fPIC $(CXXFLAGS) $(QTFLAGS) $< -o $@ $(LDFLAGS) $(shell pkg-config --libs $(PKG))

# No sudo. The bus and KRunner have to be told about the new files; the first
# install also needs a plasmashell restart, which stays up to you.
install: all
	install -Dm755 remindd $(PREFIX)/bin/remindd
	install -Dm644 remindd.service $(UNITS)/remindd.service
	install -Dm644 io.github.wjtk4444.Remind.service $(DATA)/dbus-1/services/io.github.wjtk4444.Remind.service
	install -Dm644 remind-runner.desktop $(DATA)/krunner/dbusplugins/remind-runner.desktop
	install -Dm644 $(WIDGET).desktop $(DATA)/applications/$(WIDGET).desktop
	rm -rf $(DATA)/plasma/plasmoids/$(WIDGET)
	mkdir -p $(DATA)/plasma/plasmoids/$(WIDGET)
	cp -r plasmoid/. $(DATA)/plasma/plasmoids/$(WIDGET)/
	systemctl --user daemon-reload
	busctl --user call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus ReloadConfig
	systemctl --user enable remindd.service
	systemctl --user restart remindd.service
	systemctl --user restart plasma-krunner.service
	@echo "[x] installed, now run: systemctl --user restart plasma-plasmashell.service"

# Keeps the reminders in ~/.local/share/remind
uninstall:
	-systemctl --user disable --now remindd.service
	rm -f $(PREFIX)/bin/remindd $(UNITS)/remindd.service $(DATA)/applications/$(WIDGET).desktop
	rm -f $(DATA)/dbus-1/services/io.github.wjtk4444.Remind.service $(DATA)/krunner/dbusplugins/remind-runner.desktop
	rm -rf $(DATA)/plasma/plasmoids/$(WIDGET)
	systemctl --user daemon-reload
	-systemctl --user restart plasma-krunner.service

clean:
	rm -f remindd remindd.moc window.moc $(PLUGIN) test_timeparse .sources

.PHONY: all test install uninstall clean
