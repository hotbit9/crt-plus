#!/bin/sh
# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com
# https://github.com/hotbit9

# Rebuilds crtplus-mic.jar, the helper CRT Plus runs on an Android emulator to
# feed its microphone (AndroidMicFeed), from CrtMic.java in this folder. The
# app embeds the jar as it is (androidmic.qrc): qmake has no step that builds
# it, so run this after changing CrtMic.java, and commit what it writes. Needs
# the Android SDK (ANDROID_HOME, ANDROID_SDK_ROOT or ~/Library/Android/sdk)
# with a platform and build-tools, and a JDK: JAVA_HOME, else the one in
# Android Studio. Override the tools' paths with JAVAC, D8 and ANDROID_JAR.
set -eu

HERE=$(cd "$(dirname "$0")" && pwd)
SDK=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}
if [ -z "${JAVA_HOME:-}" ]; then
    for home in "/Applications/Android Studio.app/Contents/jbr/Contents/Home" \
                "/Applications/Android Studio.app/Contents/jre/Contents/Home"; do
        if [ -x "$home/bin/javac" ]; then JAVA_HOME=$home; break; fi
    done
fi
JAVAC=${JAVAC:-${JAVA_HOME:+$JAVA_HOME/bin/javac}}
JAVAC=${JAVAC:-$(command -v javac)}
# d8 is a script that runs java, which it looks for in JAVA_HOME.
if [ -n "${JAVA_HOME:-}" ]; then export JAVA_HOME; fi
# The newest of each the SDK has: the helper uses nothing newer than API 26,
# and reaches what is hidden from apps by reflection.
ANDROID_JAR=${ANDROID_JAR:-$(ls -d "$SDK"/platforms/android-*/android.jar | sort -t- -k2 -n | tail -n 1)}
D8=${D8:-$(ls -d "$SDK"/build-tools/*/d8 | sort -t/ -k1 -V | tail -n 1)}

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
mkdir "$WORK/classes" "$WORK/dex"
"$JAVAC" -source 8 -target 8 -Xlint:-options -cp "$ANDROID_JAR" -d "$WORK/classes" "$HERE/CrtMic.java"
"$D8" --release --min-api 26 --lib "$ANDROID_JAR" --output "$WORK/dex" "$WORK"/classes/*.class
rm -f "$HERE/crtplus-mic.jar"
(cd "$WORK/dex" && zip -q -X "$HERE/crtplus-mic.jar" classes.dex)
ls -l "$HERE/crtplus-mic.jar"
