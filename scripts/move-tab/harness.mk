# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com -- hotbit9 on GitHub
#
# Builds what scripts/test-move-tab.sh runs from the objects `make` left, with
# the flags and libraries of qmake's own Makefiles. WORK is a scratch folder
# (the path of the sources may hold spaces, so here they are named from app/):
#   make -C qmltermwidget -o Makefile -f ../scripts/move-tab/harness.mk plugin WORK=...
#   make -C app -o Makefile -f ../scripts/move-tab/harness.mk harness WORK=...
# -o: as it is, whatever is newer than it.
include Makefile

QMLTERM = $(WORK)/imports/QMLTermWidget
MOCEXE := $(shell qmake6 -query QT_HOST_LIBEXECS)/moc
QTGUI := $(shell qmake6 -query QT_INSTALL_LIBS)/QtGui.framework/Headers/$(shell qmake6 -query QT_VERSION)

# The terminal's plugin, with the DaemonClient.cpp in WORK for the app's: it
# talks to the socket the test names, and never to the running app's daemon.
plugin:
	$(CXX) -c $(CXXFLAGS) $(INCPATH) -o $(WORK)/DaemonClient.o $(WORK)/DaemonClient.cpp
	$(LINK) $(LFLAGS) -install_name $(QMLTERM)/libqmltermwidget.dylib -o $(QMLTERM)/libqmltermwidget.dylib \
	    $(filter-out DaemonClient.o,$(OBJECTS)) $(WORK)/DaemonClient.o $(LIBS)

# The app without its main(), and without what starts and stops its daemon.
harness:
	$(MOCEXE) ../scripts/move-tab/harness.mm -o $(WORK)/harness.moc
	$(CXX) -c $(CXXFLAGS) $(INCPATH) -I$(WORK) -I$(QTGUI) -I$(QTGUI)/QtGui -o $(WORK)/harness.o ../scripts/move-tab/harness.mm
	$(LINK) $(LFLAGS) "-Wl,-rpath,$$PWD/../third_party/Sparkle" -o $(WORK)/movetab-harness $(WORK)/harness.o \
	    $(filter-out main.o daemonlauncher.o,$(OBJECTS)) -L$(QMLTERM) $(LIBS)

.PHONY: plugin harness
