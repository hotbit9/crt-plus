#!/bin/sh
# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com
# https://github.com/hotbit9

# Regenerates the Qt Protobuf and Qt GRPC sources of emulator_controller.proto
# in this folder, which the app builds as they are: qmake has no step that runs
# the generators, so run this after changing the .proto, and commit what it
# writes. Needs protoc and Qt's qtprotobufgen and qtgrpcgen, from the same Qt
# the app builds with (Homebrew's qt and qtgrpc). Override their paths with
# PROTOC, QTPROTOBUFGEN and QTGRPCGEN.
set -eu

HERE=$(cd "$(dirname "$0")" && pwd)
LIBEXEC=$(qmake6 -query QT_INSTALL_LIBEXECS 2>/dev/null || true)
if [ -z "$LIBEXEC" ] || [ ! -x "$LIBEXEC/qtgrpcgen" ]; then
    # Homebrew installs the generators in the qtgrpc keg, not in Qt's own libexec.
    LIBEXEC=$(ls -d /opt/homebrew/Cellar/qtgrpc/*/share/qt/libexec 2>/dev/null | tail -n 1)
fi
PROTOC=${PROTOC:-$(command -v protoc)}
QTPROTOBUFGEN=${QTPROTOBUFGEN:-$LIBEXEC/qtprotobufgen}
QTGRPCGEN=${QTGRPCGEN:-$LIBEXEC/qtgrpcgen}

OUT="$HERE/generated"
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$HERE"
"$PROTOC" --plugin=protoc-gen-qtprotobuf="$QTPROTOBUFGEN" \
    --qtprotobuf_out="$OUT" --qtprotobuf_opt=QML=false \
    -I . emulator_controller.proto
"$PROTOC" --plugin=protoc-gen-qtgrpc="$QTGRPCGEN" \
    --qtgrpc_out="$OUT" \
    -I . emulator_controller.proto
# qtprotobufgen ends the message source with #include "moc_<name>.qpb.cpp".
# qmake only notices that include in a build inside the source tree; in a
# build elsewhere (build-dmg.sh's, in /tmp) it also compiles the moc file on
# its own, which links every moc symbol twice. Without the include qmake
# compiles it once, in every build.
sed -i '' '/^#include "moc_.*\.qpb\.cpp"$/d' "$OUT"/*.qpb.cpp
ls "$OUT"
