TEMPLATE = subdirs

CONFIG += ordered

SUBDIRS += qmltermwidget

# The session daemon (crt-sessiond) and its helper (crt-note) build from core/,
# a separate repository checked out there. Its project file is daemon.pro, so
# .file names it; .makefile keeps core/Makefile, the one a qmake run in core/
# writes, where qmake would otherwise write core/Makefile.daemon. Without core/,
# the rest still builds, with no crt-sessiond or crt-note.
exists($$PWD/core/daemon.pro) {
    core.file = core/daemon.pro
    core.makefile = Makefile
    SUBDIRS += core
    SUBDIRS += core/crt-note
} else {
    warning("core/ is missing: building without crt-sessiond and crt-note, which build from the separate core repository checked out at core/")
}

SUBDIRS += app
