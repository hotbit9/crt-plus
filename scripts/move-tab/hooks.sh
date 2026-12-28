#!/bin/bash
# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com -- hotbit9 on GitHub
#
# A stand-in for Claude Code in a pane, for the tests that need its hooks one at
# a time (compact.qml): a shell the test names claude, which runs `crtplus hook`
# for each event the test asks for, as Claude Code would, and stays in the
# pane's foreground meanwhile.
#   (exec -a claude /bin/bash hooks.sh <the daemon's folder> <its own folder> <crtplus>)
# The test writes an event's name to <its own folder>/ask<n>, n from 1; what the
# hook printed is then in said<n>, "end" after it. Each hook is given
# transcript.jsonl there as its conversation's transcript. "quit" ends it.
sockets=$1 own=$2 helper=$3 n=1
while :; do
    until [ -s "$own/ask$n" ]; do sleep 0.1; done
    event=$(cat "$own/ask$n")
    [ "$event" != quit ] || exit 0
    { printf '{"hook_event_name":"%s","transcript_path":"%s"}' "$event" "$own/transcript.jsonl" |
          CRT_SESSIOND_SOCKET_DIR="$sockets" "$helper" hook; echo end; } > "$own/said$n.part"
    mv "$own/said$n.part" "$own/said$n"
    n=$((n + 1))
done
