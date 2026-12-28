/*
    Copyright (c) 2026 Alex Fabri
    https://crtplus.fromhelloworld.com
    https://github.com/hotbit9

    This file is part of CRT Plus.

    CRT Plus is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    (at your option) any later version.

    CRT Plus is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with CRT Plus.  If not, see <http://www.gnu.org/licenses/>.
*/

// The wire protocol between the CRT Plus app and its session daemon.
// The full protocol documentation is kept with the daemon.

#ifndef CRT_PLUS_LOCAL_PROTOCOL_H
#define CRT_PLUS_LOCAL_PROTOCOL_H

#include <cstdint>
#include <cstring>

#include <cstdio>

// Protocol version
inline constexpr uint8_t PROTOCOL_VERSION = 3;

// Version of the protocol between the app and the daemon, checked at HELLO.
inline constexpr uint16_t LOCAL_PROTOCOL_VERSION = 2;

// Size of a message header.
inline constexpr size_t HEADER_SIZE = 5;

// Max message size: 16 MB
inline constexpr uint32_t MAX_MESSAGE_SIZE = 16 * 1024 * 1024;

// Session ID length (UUID string)
inline constexpr size_t SESSION_ID_LEN = 36;

// Pairing code length (6 digits)
inline constexpr int PAIRING_CODE_LEN = 6;

// MSG_COLOR_SCHEME payload size
inline constexpr size_t COLOR_SCHEME_SIZE = 4 + 4 + 256 * 4 + 4;

// HELLO and HELLO_OK TLV tag: the second capability word.
inline constexpr uint8_t TLV_CAPS2            = 0x02;
// HELLO and HELLO_OK TLV tag: the third capability word.
inline constexpr uint8_t TLV_CAPS3            = 0x03;

// -------------------------------------------------------------------
// Message types
// -------------------------------------------------------------------
// Ids this list skips belong to the daemon's other messages.
enum MsgType : uint8_t {
    MSG_CREATE            = 0x01,
    MSG_CREATE_OK         = 0x02,
    MSG_ATTACH            = 0x03,
    MSG_ATTACH_OK         = 0x04,
    MSG_REPLAY_DATA       = 0x05,
    MSG_REPLAY_END        = 0x06,
    MSG_DETACH            = 0x07,
    MSG_DETACH_OK         = 0x08,
    MSG_DESTROY           = 0x09,
    MSG_DESTROY_OK        = 0x0A,
    MSG_RESIZE            = 0x0B,
    MSG_INPUT             = 0x0C,
    MSG_OUTPUT            = 0x0D,
    MSG_LIST              = 0x0E,
    MSG_LIST_OK           = 0x0F,
    MSG_ERROR             = 0x10,
    MSG_SESSION_EXITED    = 0x11,
    MSG_HELLO             = 0x12,
    MSG_HELLO_OK          = 0x13,
    MSG_FG_PROCESS_QUERY  = 0x14,
    MSG_FG_PROCESS_INFO   = 0x15,
    MSG_SEND_SIGNAL       = 0x16,
    MSG_SIGNAL_OK         = 0x17,
    MSG_SET_TERMIOS       = 0x18,
    MSG_FG_PROCESS_UPDATE = 0x19,
    MSG_PING              = 0x1A,
    MSG_PONG              = 0x1B,
    MSG_COLOR_SCHEME      = 0x26,  // Bidirectional: color scheme sync
    MSG_SESSION_META      = 0x27,  // Bidirectional: session grouping metadata
    MSG_PAIRING_CODE_REQ  = 0x28,  // Client -> daemon: request new pairing code
    MSG_PAIRING_CODE      = 0x29,  // Daemon -> client: pairing code response
    MSG_REMOTE_STATUS_REQ = 0x2A,  // Client -> daemon: request remote access status
    MSG_REMOTE_STATUS     = 0x2B,  // Daemon -> client: remote access status
    MSG_REMOTE_CLIENTS_REQ = 0x2C, // Client -> daemon: request list of connected remote clients
    MSG_REMOTE_CLIENTS    = 0x2D,  // Daemon -> client: list of connected remote clients
    MSG_DISCONNECT_CLIENT = 0x2E,  // Client -> daemon: disconnect a remote client by fd
    MSG_PAIRED_DEVICES_REQ = 0x2F, // Client -> daemon: request list of paired devices
    MSG_PAIRED_DEVICES     = 0x30, // Daemon -> local client: list of paired devices
    MSG_REVOKE_DEVICE      = 0x31, // Client -> daemon: revoke a paired device by device_id
    MSG_PAIRING_USED       = 0x32, // Daemon -> local clients: the pairing code was used
    MSG_FONT_INFO          = 0x33, // Bidirectional: font info sync
    MSG_SIZE_CHANGED       = 0x34, // Daemon -> clients: PTY size changed by another client
    MSG_CURSOR_SETTINGS    = 0x35, // Bidirectional: cursor shape & blink sync
    MSG_FONT_DATA          = 0x36, // Bidirectional: font file data sync
    MSG_FONT_HASH          = 0x37, // Mac -> daemon/client: font hash for cache check
    MSG_FONT_DATA_REQ      = 0x38, // Client -> daemon -> Mac: request full font data
    MSG_PROFILE_LIST       = 0x39, // Mac -> daemon -> client: global profile name list
    MSG_PROFILE_SELECT     = 0x3A, // Client -> daemon -> Mac: request profile change for session
    MSG_PROFILE_INDEX      = 0x3B, // Mac -> daemon -> client: per-session active profile index
    MSG_SESSION_CONTROL_STATUS = 0x3C, // Daemon -> local clients: per-session controller state
    MSG_RESTORE_SESSION_CONTROL = 0x3D, // Local client -> daemon: restore control for one session
    MSG_CURSOR_VISIBILITY  = 0x3E, // Bidirectional: runtime cursor visibility (DECTCEM)
    MSG_WINDOW_CONTROL_REQ = 0x3F, // Daemon -> Mac: request window/tab create/close

    MSG_CREATE_WITH_SCROLLBACK = 0x41, // Local client -> daemon: MSG_CREATE with restored scrollback

    MSG_REQUEST_SCROLLBACK      = 0x42, // Daemon -> local Mac: please send your _scrollbackRing for this session
    MSG_PUSH_SCROLLBACK          = 0x43, // Local Mac -> daemon: response with bytes (may be empty)

    MSG_REQUEST_SNAPSHOT_RESYNC = 0x46, // Client -> daemon -> Mac: ask for a scrollback snapshot

    MSG_PUSH_SCROLLBACK_AUTH = 0x47, // Mac -> daemon: Mac-authoritative scrollback push

    MSG_PUSH_ACTIVE_SCREEN_SEED_AUTH = 0x48, // Mac -> daemon: Mac-authoritative active-screen seed

    MSG_REQUEST_FINGERPRINT    = 0x4D, // Daemon -> Mac: build a transcript fingerprint for a session
    MSG_TRANSCRIPT_FINGERPRINT = 0x4E, // Mac -> daemon: a session's transcript fingerprint

    MSG_AUTO_ANSWER_POLICY     = 0x4F, // Bidirectional: a session's auto-answer policy

    MSG_AUTO_ANSWER_PHRASES    = 0x51, // Mac -> daemon: the auto-answer trigger phrases

    MSG_AUTO_ANSWER_SESSION_PHRASES = 0x52, // Bidirectional: a session's armed trigger phrases

    MSG_SESSION_RUNTIME_STATE = 0x53, // Mac -> daemon -> client: a session's runtime state

    MSG_SESSION_NOTE       = 0x55, // Bidirectional: a session, tab or window note

    MSG_SESSION_NOTE_STATE = 0x56, // Daemon -> client: a note's state, as an answer or a push

    MSG_NOTE_PREFS         = 0x58, // Bidirectional: note preferences shared by every client

    MSG_TAB_OPEN_REQ       = 0x59, // Helper -> daemon -> Mac: open a tab and run something in it

    MSG_TAB_OPEN_RESP      = 0x5A, // Mac -> daemon -> helper: answer to MSG_TAB_OPEN_REQ

    MSG_TAB_READ_REQ       = 0x5B, // Helper -> daemon -> Mac: read what a tab shows

    MSG_TAB_READ_RESP      = 0x5C, // Mac -> daemon -> helper: answer to MSG_TAB_READ_REQ

    MSG_TAB_PREFS          = 0x5F, // Mac -> daemon: what the person allows AI tools to do in other tabs

    MSG_TAB_RULES          = 0x64, // Mac -> daemon: the questions AI tools may answer, ticked rows only

    MSG_TAB_PREF_SET       = 0x71, // Daemon -> Mac: turn one MSG_TAB_PREFS switch

    MSG_TAB_RULE_LIST      = 0x72, // Mac -> daemon: the whole list of questions AI tools may answer

    MSG_TAB_RULE_SET       = 0x73, // Daemon -> Mac: tick or untick one MSG_TAB_RULE_LIST row

    MSG_AUTO_ANSWER_PHRASE_SET = 0x74, // Daemon -> Mac: turn one trigger phrase's default
    MSG_TAB_HANDOVER_ASK   = 0x77, // Daemon -> Mac: one tab handover ask to show. Mac -> daemon: an ask of its own
    MSG_TAB_HANDOVER_ANSWER = 0x78, // Mac -> daemon: the answer to a tab handover ask. Daemon -> Mac: to its own
    MSG_TAB_HANDOVER_DONE  = 0x79, // Daemon -> Mac: a tab handover ask has ended. Mac -> daemon: its own has
    MSG_TAB_HANDOVER_STATE = 0x7A, // Daemon -> Mac: every tab handed over now
    MSG_TAB_HANDOVER_REVOKE = 0x7B, // Mac -> daemon: take a handed-over tab back

    MSG_TAB_READ_ACK_REQ   = 0x83, // Helper -> daemon -> app: read a tab and clear its attention badge

    MSG_PANE_OPEN_REQ      = 0x84, // Helper -> daemon -> app: split a pane and run something in the new one

    MSG_PANE_OPEN_RESP     = 0x85, // App -> daemon -> helper: answer to MSG_PANE_OPEN_REQ

    MSG_WINDOW_CONTROL_REFUSED = 0x86, // App -> daemon: a helper's close the app did not carry out

    MSG_PANE_ARRANGE_REQ   = 0x89, // Helper -> daemon -> app: swap panes, turn a split or move a divider

    MSG_PANE_ARRANGE_RESP  = 0x8A, // App -> daemon -> helper: answer to MSG_PANE_ARRANGE_REQ

    MSG_PROFILE_REQ        = 0x8D, // Helper -> daemon -> app: profiles and how panes look

    MSG_PROFILE_RESP       = 0x8E, // App -> daemon -> helper: answer to MSG_PROFILE_REQ
    MSG_TAB_HANDOVER_GROUP      = 0x91, // Daemon -> Mac: the tab handover asks of one request

    MSG_PANE_RENAME             = 0x92, // Daemon -> app: name one pane, or give it its automatic name back

    MSG_PANE_SPLIT              = 0x93, // Daemon -> app: split one pane

    MSG_PANE_AI_SESSION         = 0x94, // App -> daemon: the AI session the app holds for one pane

    MSG_PANE_AI_RESUME          = 0x95, // Daemon -> app: resume a pane's AI session

    MSG_PANE_AI_ASK             = 0x96, // App -> daemon: the app's question about a pane's new AI session

    MSG_PANE_AI_ANSWER          = 0x97, // Daemon -> app: the answer to MSG_PANE_AI_ASK

    MSG_CLOSED_TABS             = 0x98, // App -> daemon: the app's Recently Closed list

    MSG_CLOSED_TAB_REOPEN       = 0x99, // Daemon -> app: reopen one Recently Closed entry

    MSG_REMOTE_ACTION_RESP      = 0x9A, // App -> daemon: the outcome of a request the daemon passed on

    MSG_CLOSED_TAB_DELETE       = 0x9B, // Daemon -> app: remove one Recently Closed entry for good

    MSG_BROWSER_REQ             = 0x9E, // Helper -> daemon -> app: an AI tool's action in a browser or simulator pane
    MSG_BROWSER_RESP            = 0x9F, // App -> daemon -> helper: answer to MSG_BROWSER_REQ

    MSG_TAB_ACTION_REQ          = 0xA0, // Helper -> daemon -> app: an AI tool's action on a tab or pane
    MSG_TAB_ACTION_RESP         = 0xA1, // App -> daemon -> helper: answer to MSG_TAB_ACTION_REQ

    MSG_BROWSER_PANES           = 0xA2, // App -> daemon: the app's browser panes

    MSG_REMOTE_BROWSER_REQ      = 0xA3, // Daemon -> app: open, navigate or close a browser pane

    MSG_WEB_SETTINGS            = 0xA4, // App -> daemon: the app's web settings

    MSG_BROWSING_DATA           = 0xA5, // App -> daemon: the app's browsing history and bookmarks

    MSG_REMOTE_BROWSING_REQ     = 0xA6, // Daemon -> app: change the app's bookmarks

    MSG_TAB_NOTICE              = 0xA7, // App -> daemon: a notice for a session's AI tool

    MSG_TAB_TURN                = 0xA8, // Daemon -> app: whether a hook-reported turn is under way

    MSG_PROMPT_SOURCE           = 0xA9, // Daemon -> app: who typed the prompts Claude Code was given in a session

    MSG_DEVICE_RENAME           = 0xAA, // App -> daemon: the name the person gives a paired device on this Mac

    MSG_TAB_LINK                = 0xB0, // Daemon -> app: one tab acted on or wrote to another, not what it said

    MSG_CLEAR_HISTORY           = 0xB1, // App -> daemon: a session's history cleared, its screen kept

    MSG_CHAT_OPEN               = 0xB2, // Daemon -> app: show a session's chat, or start it afresh
    MSG_CHAT_CLOSE              = 0xB3, // Daemon -> app: a session's chat is shown no more
    MSG_CHAT_FEED               = 0xB4, // App -> daemon: what a session's chat shows
    MSG_CHAT_ACTION             = 0xB5, // Daemon -> app: a prompt, a stop, an answer to a question

    MSG_TAB_COMPACT             = 0xB8, // Daemon -> app: Claude Code compacted a session's conversation in a turn
};

inline constexpr uint32_t TAB_TURN_LEN = SESSION_ID_LEN + 1;  // 37

// MSG_TAB_COMPACT: [36B session_id][8B unix_ms][1B flags][8B before][8B after].
inline constexpr uint32_t TAB_COMPACT_AT_MS     = SESSION_ID_LEN;             // 36
inline constexpr uint32_t TAB_COMPACT_AT_FLAGS  = TAB_COMPACT_AT_MS + 8;      // 44
inline constexpr uint32_t TAB_COMPACT_AT_BEFORE = TAB_COMPACT_AT_FLAGS + 1;   // 45
inline constexpr uint32_t TAB_COMPACT_AT_AFTER  = TAB_COMPACT_AT_BEFORE + 8;  // 53
inline constexpr uint32_t TAB_COMPACT_LEN       = TAB_COMPACT_AT_AFTER + 8;   // 61
enum TabCompactFlags : uint8_t {
    TAB_COMPACT_AUTO     = 0x01,  // Claude Code compacted by itself; without it, the person asked (/compact)
    TAB_COMPACT_REMINDED = 0x02,  // the pane is its tab's Orchestrator, and its Claude Code was told so again
};

// MSG_TAB_LINK: [36B from][36B to][1B kind][8B unix_ms].
inline constexpr uint32_t TAB_LINK_LEN = SESSION_ID_LEN * 2 + 1 + 8;  // 81
enum TabLinkKind : uint8_t {
    TAB_LINK_SEND    = 0x01,  // a line typed in it (send_to_tab, send_to_pane, a queued line)
    TAB_LINK_KEYS    = 0x02,  // keys pressed in it
    TAB_LINK_RUN     = 0x03,  // a program started in it
    TAB_LINK_MESSAGE = 0x04,  // a message put in its inbox (post_message)
    TAB_LINK_REPORT  = 0x05,  // a message to the tab that opened it (report)
    TAB_LINK_READ    = 0x06,  // its screen read
    TAB_LINK_TASK    = 0x07,  // opened with instructions for it
    TAB_LINK_NOTICE  = 0x08,  // CRT Plus told `to` of `from`: it asks for attention, or went quiet
};
inline constexpr uint8_t TAB_LINK_KIND_LAST = TAB_LINK_NOTICE;

// MSG_PROMPT_SOURCE: [36B session_id][1B op][2B count], then each prompt
// [4B seq][8B unix_ms][1B flags][1B name_len][name][2B text_len][text].
inline constexpr uint32_t PROMPT_SOURCE_FIXED       = SESSION_ID_LEN + 1 + 2;   // 39
inline constexpr uint32_t PROMPT_SOURCE_ENTRY_FIXED = 4 + 8 + 1 + 1 + 2;        // 16
inline constexpr uint8_t  PROMPT_SOURCE_LIST        = 0x01;   // all the session keeps: the app's list is these
inline constexpr uint8_t  PROMPT_SOURCE_ADD         = 0x02;   // one more, after those
inline constexpr uint8_t  PROMPT_FROM_DEVICE        = 0x01;   // a paired device typed it; name is the device's
inline constexpr uint8_t  PROMPT_TEXT_WHOLE         = 0x02;   // text is all of the prompt, not only its start
inline constexpr uint8_t  PROMPT_SOURCE_FLAGS_ALL   = PROMPT_FROM_DEVICE | PROMPT_TEXT_WHOLE;
inline constexpr size_t   PROMPT_SOURCE_MAX         = 200;    // prompts a session keeps, the oldest dropped
inline constexpr size_t   PROMPT_SOURCE_TEXT_MAX    = 512;    // bytes of a prompt's text, UTF-8
inline constexpr size_t   PROMPT_SOURCE_NAME_MAX    = 127;    // bytes of a device's name, UTF-8

inline constexpr uint32_t PANE_SPLIT_LEN = SESSION_ID_LEN + 1;  // 37

// MSG_PANE_OPEN_REQ and MSG_PANE_SPLIT direction.
inline constexpr uint8_t PANE_SPLIT_RIGHT = 0x01;  // side by side: the new pane on the right
inline constexpr uint8_t PANE_SPLIT_DOWN  = 0x02;  // stacked: the new pane below
// MSG_PANE_OPEN_REQ only, with CAP2_ORCHESTRATOR: the app picks the spot.
inline constexpr uint8_t PANE_SPLIT_SIDE  = 0x03;  // on the pane named, the side its shape leaves best
inline constexpr uint8_t PANE_SPLIT_ANY   = 0x04;  // that pane, or one of its tab the asking tool opened

// MSG_PANE_AI_SESSION flags.
inline constexpr uint8_t PANE_AI_PRESENT   = 0x01;  // the pane holds an AI session: its fields follow
inline constexpr uint8_t PANE_AI_RUNNING   = 0x02;  // that AI runs in the pane's foreground now
inline constexpr uint8_t PANE_AI_RESUMABLE = 0x04;  // the app has a command to resume it
inline constexpr uint8_t PANE_AI_FLAGS_ALL = PANE_AI_PRESENT | PANE_AI_RUNNING | PANE_AI_RESUMABLE;

// MSG_PANE_AI_RESUME choice: where the session is resumed.
inline constexpr uint8_t PANE_AI_RESUME_HERE       = 0x01;  // at the pane's own shell prompt
inline constexpr uint8_t PANE_AI_RESUME_TAB        = 0x02;  // in a new tab
inline constexpr uint8_t PANE_AI_RESUME_PANE_RIGHT = 0x03;  // in a new pane on the pane's right
inline constexpr uint8_t PANE_AI_RESUME_PANE_DOWN  = 0x04;  // in a new pane below it

// MSG_PANE_AI_ANSWER answer.
inline constexpr uint8_t PANE_AI_ANSWER_QUIT_AI = 0x00;  // keep the old session; the new AI is asked to quit
inline constexpr uint8_t PANE_AI_ANSWER_UPDATE  = 0x01;  // the new session becomes the pane's

// MSG_CLOSED_TABS entry kind.
inline constexpr uint8_t CLOSED_TAB_KIND_TAB    = 0x01;
inline constexpr uint8_t CLOSED_TAB_KIND_PANE   = 0x02;
inline constexpr uint8_t CLOSED_TAB_KIND_WINDOW = 0x03;

// Entries in MSG_CLOSED_TABS; the app keeps fewer.
inline constexpr size_t CLOSED_TABS_MAX = 32;

// MSG_PANE_AI_RESUME and MSG_PANE_AI_ANSWER: the bytes before the ai id.
inline constexpr uint32_t PANE_AI_REQ_FIXED      = 4 + SESSION_ID_LEN + 1 + 1;  // 42
inline constexpr uint32_t CLOSED_TAB_REOPEN_LEN  = 4 + SESSION_ID_LEN;          // 40
inline constexpr uint32_t REMOTE_ACTION_RESP_LEN = 4 + 1;

// MSG_REMOTE_ACTION_RESP status.
enum RemoteActionStatus : uint8_t {
    REMOTE_ACTION_OK            = 0x00,  // done
    REMOTE_ACTION_GONE          = 0x01,  // what was named is gone, or has changed
    REMOTE_ACTION_BUSY          = 0x02,  // too many asked for at once, or the app cannot now; ask again shortly
    REMOTE_ACTION_AI_RUNNING    = 0x03,  // that AI runs in the pane already
    REMOTE_ACTION_NOT_AT_PROMPT = 0x04,  // the pane's shell is not at its prompt
    REMOTE_ACTION_LINE_WAITING  = 0x05,  // a line may sit unsent at the pane's prompt
    REMOTE_ACTION_FAILED        = 0x06,  // the app tried and could not
    REMOTE_ACTION_NO_APP        = 0x07,  // CRT Plus is not connected, or cannot do this
    REMOTE_ACTION_UNKNOWN       = 0x08,  // no answer in time: it may or may not have happened
};

// MSG_BROWSER_PANES: the most entries, an entry's fixed bytes, and its flags.
inline constexpr size_t   BROWSER_PANES_MAX        = 64;
inline constexpr uint32_t BROWSER_PANE_ENTRY_FIXED = 3 * SESSION_ID_LEN + 1 + 2 + 2;   // 113
inline constexpr uint8_t  BROWSER_PANE_AI          = 0x01;   // an AI tool's page: one opened by, or handed over to, one
inline constexpr uint8_t  BROWSER_PANE_FLAGS_ALL   = BROWSER_PANE_AI;

// The longest address the browser messages carry, in bytes.
inline constexpr size_t REMOTE_BROWSER_URL_MAX = 4096;

// MSG_REMOTE_BROWSER_REQ: the bytes before the url, and its action.
inline constexpr uint32_t REMOTE_BROWSER_REQ_FIXED = 4 + 1 + 2 * SESSION_ID_LEN + 2;   // 79
enum RemoteBrowserAction : uint8_t {
    // session_id, url or empty; browser_id NULs. A browser pane beside that pane shows url.
    REMOTE_BROWSER_OPEN     = 0x01,
    // browser_id and url; session_id NULs. That pane opens url.
    REMOTE_BROWSER_NAVIGATE = 0x02,
    // browser_id; session_id NULs, url empty. That pane closes.
    REMOTE_BROWSER_CLOSE    = 0x03,
};

// MSG_WEB_SETTINGS: sizes, the zoom's range, and the flags.
inline constexpr uint32_t WEB_SETTINGS_MIN        = 2 + 1 + 1 + 2 + 1;   // empty home page, 1-byte key
inline constexpr size_t   WEB_SEARCH_ENGINE_MAX   = 32;
inline constexpr uint16_t WEB_ZOOM_MIN_PERCENT    = 25;
inline constexpr uint16_t WEB_ZOOM_MAX_PERCENT    = 500;
inline constexpr uint8_t  WEB_SETTINGS_BLOCK_ADS  = 0x01;   // pages do not load from known ad and tracker hosts
inline constexpr uint8_t  WEB_SETTINGS_FLAGS_ALL  = WEB_SETTINGS_BLOCK_ADS;

// MSG_BROWSING_DATA: limits, a node's kind, and a top-level node's parent.
inline constexpr size_t   BROWSING_HISTORY_MAX   = 100;
inline constexpr size_t   BROWSING_NODES_MAX     = 2000;
inline constexpr size_t   BROWSING_ID_MAX        = 32;
inline constexpr uint8_t  BROWSING_NODE_FOLDER   = 0x01;
inline constexpr uint8_t  BROWSING_NODE_BOOKMARK = 0x02;
inline constexpr uint16_t BROWSING_TOP_LEVEL     = 0xFFFF;
inline constexpr uint32_t BROWSING_DATA_MAX      = 1024 * 1024;   // the whole payload, in bytes

// MSG_REMOTE_BROWSING_REQ: its fixed bytes, the end index, and its ops.
inline constexpr uint32_t REMOTE_BROWSING_REQ_FIXED = 4 + 1 + 1 + 1 + 2 + 2 + 2;   // 13
inline constexpr uint16_t BROWSING_INDEX_END        = 0xFFFF;
enum RemoteBrowsingOp : uint8_t {
    BROWSING_ADD_BOOKMARK    = 0x01,   // url, text (title), folder_id (empty: top level)
    BROWSING_REMOVE_BOOKMARK = 0x02,   // url: every bookmark with it
    BROWSING_RENAME          = 0x03,   // id, text (not empty)
    BROWSING_ADD_FOLDER      = 0x04,   // text (not empty), folder_id (empty: top level)
    BROWSING_DELETE          = 0x05,   // id: a folder with its contents, or a bookmark
    BROWSING_MOVE            = 0x06,   // id, folder_id (empty: top level), index (BROWSING_INDEX_END: last)
};

// MSG_PANE_ARRANGE_REQ op.
inline constexpr uint8_t PANE_ARRANGE_SWAP   = 0x01;  // pane and other_pane trade places in the split tree
inline constexpr uint8_t PANE_ARRANGE_ROTATE = 0x02;  // pane's parent split: side by side <-> stacked, ratio kept
inline constexpr uint8_t PANE_ARRANGE_SIZE   = 0x03;  // a split around pane: pane's side gets percent % (CAP2_PANE_SIZE)

// A SIZE's percent, and its axis: which split's divider moves.
inline constexpr uint8_t PANE_SIZE_MIN_PERCENT = 5;
inline constexpr uint8_t PANE_SIZE_MAX_PERCENT = 95;
inline constexpr uint8_t PANE_SIZE_AXIS_OWN    = 0x00;  // the pane's parent split, whichever way it lies
inline constexpr uint8_t PANE_SIZE_AXIS_WIDTH  = 0x01;  // the nearest split above the pane with its sides side by side
inline constexpr uint8_t PANE_SIZE_AXIS_HEIGHT = 0x02;  // the nearest split above the pane with its sides stacked
inline constexpr uint32_t PANE_ARRANGE_APP_LEN = 4 + 1 + SESSION_ID_LEN + SESSION_ID_LEN + SESSION_ID_LEN;      // 113
inline constexpr uint32_t PANE_ARRANGE_RESP_LEN = 4 + 1;

// Answer to a MSG_PANE_ARRANGE_REQ.
enum PaneArrangeStatus : uint8_t {
    // Sent by the app:
    PANE_ARRANGE_OK          = 0x00,  // done, and the METAs of every pane of the tab went first
    PANE_ARRANGE_NOT_SPLIT   = 0x01,  // no split to turn, or for SIZE none along that axis
    PANE_ARRANGE_TAB_CHANGED = 0x02,  // a pane named is not in the tab meant; nothing changed
    PANE_ARRANGE_REFUSED     = 0x03,  // the app holds a pane named in no tab, or cannot now
    // Sent by the daemon, which never forwards these to the app:
    PANE_ARRANGE_NO_SESSION  = 0x04,  // no such pane
    PANE_ARRANGE_NOT_YOURS   = 0x05,  // a pane named is not the helper's own, opened by it or handed over to it
    PANE_ARRANGE_NO_APP      = 0x06,  // CRT Plus is not connected, or cannot rearrange panes
    PANE_ARRANGE_UNKNOWN     = 0x07,  // no answer in time; the panes may have moved
    PANE_ARRANGE_BUSY        = 0x08,  // too many asked for at once; ask again shortly
};

// MSG_PROFILE_REQ op.
inline constexpr uint8_t PROFILE_OP_LIST        = 0x01;  // every profile, in Settings order
inline constexpr uint8_t PROFILE_OP_READ        = 0x02;  // one profile's appearance settings
inline constexpr uint8_t PROFILE_OP_APPEARANCE  = 0x03;  // what a pane shows now, and its profile
inline constexpr uint8_t PROFILE_OP_APPLY       = 0x04;  // a profile onto the target, as the Profiles menu
inline constexpr uint8_t PROFILE_OP_SET         = 0x05;  // single settings onto the target, no profile saved
inline constexpr uint8_t PROFILE_OP_CREATE      = 0x06;  // a new custom profile
inline constexpr uint8_t PROFILE_OP_UPDATE      = 0x07;  // a custom profile's saved settings
inline constexpr uint8_t PROFILE_OP_RENAME      = 0x08;  // a custom profile's name
inline constexpr uint8_t PROFILE_OP_DELETE      = 0x09;  // a custom profile no window, tab or pane uses
inline constexpr uint8_t PROFILE_OP_SET_DEFAULT = 0x0A;  // the profile new windows start with

// MSG_PROFILE_REQ scope: what the target reaches.
inline constexpr uint8_t PROFILE_SCOPE_NONE   = 0x00;  // no target
inline constexpr uint8_t PROFILE_SCOPE_PANE   = 0x01;  // the pane named
inline constexpr uint8_t PROFILE_SCOPE_TAB    = 0x02;  // every pane of the tab
inline constexpr uint8_t PROFILE_SCOPE_WINDOW = 0x03;  // every pane of every tab of the tab's window

inline constexpr uint32_t PROFILE_NAME_MAX_BYTES = 256;    // the app allows 64 characters
inline constexpr uint32_t PROFILE_SETTINGS_MAX   = 8192;
inline constexpr uint32_t PROFILE_PANES_MAX      = 512;    // session ids the daemon sends the app at most
inline constexpr uint32_t PROFILE_TEXT_MAX       = 32768;  // the app's answer text

// Answer to a MSG_PROFILE_REQ.
enum ProfileStatus : uint8_t {
    // Sent by the app:
    PROFILE_OK          = 0x00,  // done; the text is the answer
    PROFILE_REFUSED     = 0x01,  // nothing changed; the text says why (a name, a key, a value, a use)
    PROFILE_TAB_CHANGED = 0x02,  // the target's panes are not the ones checked; nothing changed
    // Sent by the daemon, which never forwards these to the app:
    PROFILE_NO_SESSION  = 0x04,  // no such pane, or no such tab
    PROFILE_NOT_YOURS   = 0x05,  // a pane the target reaches is not the helper's own, opened by it or handed over
    PROFILE_NO_APP      = 0x06,  // CRT Plus is not connected, or cannot do this
    PROFILE_UNKNOWN     = 0x07,  // no answer in time; it may have been done
    PROFILE_BUSY        = 0x08,  // too many asked for at once; ask again shortly
    PROFILE_NOT_ALLOWED = 0x09,  // the person has not turned on TAB_PREF_AI_PROFILES
};

// The pane block's fixed bytes (MSG_SESSION_META, CAP2_PANES).
inline constexpr size_t PANE_BLOCK_MIN  = SESSION_ID_LEN + 2 + 2 + 2 + 2 + 2;
inline constexpr uint8_t PANE_BLOCK_MAIN = 0x01;   // the tab's main pane: the one it was split from
// It is the tab's Orchestrator, by whoever made it that: the app's word to the daemon.
inline constexpr uint8_t PANE_BLOCK_ORCHESTRATOR = 0x02;         // the person
inline constexpr uint8_t PANE_BLOCK_ORCHESTRATOR_BY_AI = 0x04;   // an AI tool
inline constexpr size_t PANE_PLACE_MAX  = 32;
inline constexpr size_t PANE_NAME_MAX   = 255;   // longer names are cut at a character boundary
inline constexpr uint16_t PANE_COUNT_MAX = 256;

// The most source panes one NOTE_OP_TAB_ADOPT may name.
inline constexpr size_t TAB_ADOPT_MAX_SOURCES = 64;

// MSG_PAIRED_DEVICES: whether the daemon has saved the list yet.
enum PairedStoreState : uint8_t {
    PAIRED_STORE_SAVED    = 0,  // every change is on disk
    PAIRED_STORE_SAVING   = 1,  // a change is being written
    PAIRED_STORE_RETRYING = 2,  // the last save failed; the daemon tries again
};

// MSG_DEVICE_RENAME: the longest name the person may give a paired device, in
// bytes of UTF-8 -- as long as a prompt's tag carries (PROMPT_SOURCE_NAME_MAX).
inline constexpr size_t PAIRED_DEVICE_NAME_MAX = 127;

// MSG_PAIRING_USED: why a device that proved it knew the code is not paired.
enum PairingOutcome : uint8_t {
    PAIRING_PAIRED      = 0,  // sent as an empty payload
    PAIRING_NOT_SAVED   = 1,  // the Mac could not save the device
    PAIRING_DEVICE_LEFT = 2,  // the device went away before its save finished
};

// MSG_SESSION_RUNTIME_STATE flags.
inline constexpr uint8_t RUNTIME_FLAG_ALT_SCREEN = 0x01;
inline constexpr uint8_t RUNTIME_FLAG_ATTENTION  = 0x02;

// -------------------------------------------------------------------
// Mac-authoritative scrollback push: kind discriminator and prefix sizes.
// -------------------------------------------------------------------
// MSG_PUSH_SCROLLBACK_AUTH push kind.
enum RenderedPushKind : uint8_t {
    RENDERED_PUSH_KIND_SNAPSHOT     = 0x01,
    RENDERED_PUSH_KIND_DELTA_APPEND = 0x02,
};

// Size of MSG_PUSH_SCROLLBACK_AUTH's prefix after the session id.
inline constexpr size_t AUTHORITATIVE_SCROLLBACK_PREFIX_LEN = 1 + 8 + 8 + 8;

// -------------------------------------------------------------------
// Wire-format constants for rendered scrollback
// -------------------------------------------------------------------
// Per-cell attribute bits.
inline constexpr uint8_t ATTR_BOLD          = 0x01;
inline constexpr uint8_t ATTR_ITALIC        = 0x02;
inline constexpr uint8_t ATTR_UNDERLINE     = 0x04;
inline constexpr uint8_t ATTR_STRIKETHROUGH = 0x08;
inline constexpr uint8_t ATTR_INVERSE       = 0x10;
inline constexpr uint8_t ATTR_BLINK         = 0x20;
inline constexpr uint8_t ATTR_DIM           = 0x40;
inline constexpr uint8_t ATTR_HIDDEN        = 0x80;

// Color kind discriminator.
inline constexpr uint8_t COLOR_KIND_DEFAULT = 0;
inline constexpr uint8_t COLOR_KIND_ANSI    = 1;  // an ANSI color, 0..15
inline constexpr uint8_t COLOR_KIND_PALETTE = 2;  // a palette color, 0..255
inline constexpr uint8_t COLOR_KIND_RGB     = 3;  // an RGB color

// Wide-cell flags.
inline constexpr uint8_t WIDE_LEADING = 0x01;
inline constexpr uint8_t WIDE_TRAILER = 0x02;

// MSG_PUSH_SCROLLBACK kind discriminator.
inline constexpr uint8_t PUSH_SCROLLBACK_LEGACY   = 0x00;  // raw bytes
inline constexpr uint8_t PUSH_SCROLLBACK_RENDERED = 0x01;  // serialized cells

// -------------------------------------------------------------------
// Error codes
// -------------------------------------------------------------------
// Values this list skips belong to the daemon's other error codes.
enum ErrorCode : uint8_t {
    ERR_SESSION_NOT_FOUND   = 0x01,
    ERR_SESSION_BUSY        = 0x02,
    ERR_OUT_OF_MEMORY       = 0x03,
    ERR_TOO_MANY_SESSIONS   = 0x04,
    ERR_PROTOCOL_ERROR      = 0x05,
    ERR_INVALID_SESSION_ID  = 0x06,
    ERR_PERMISSION_DENIED   = 0x07,
    ERR_SHELL_NOT_FOUND     = 0x08,
    ERR_INTERNAL_ERROR      = 0x09,
    ERR_NOT_AVAILABLE       = 0x0D,
};

// -------------------------------------------------------------------
// Capability bits
// -------------------------------------------------------------------
inline constexpr uint32_t CAP_PERSISTENT_TERMIOS  = (1u << 0);
inline constexpr uint32_t CAP_FG_PROCESS_UPDATES  = (1u << 1);
inline constexpr uint32_t CAP_SIGNAL_FORWARDING   = (1u << 2);
inline constexpr uint32_t CAP_REPLAY_CHUNKED      = (1u << 3);
inline constexpr uint32_t CAP_COLOR_SCHEME        = (1u << 4);
inline constexpr uint32_t CAP_SESSION_LIST        = (1u << 5);
inline constexpr uint32_t CAP_SESSION_GROUPING    = (1u << 6);
inline constexpr uint32_t CAP_PROFILES            = (1u << 7);
inline constexpr uint32_t CAP_WINDOW_CONTROL      = (1u << 8);
inline constexpr uint32_t CAP_CREATE_WITH_SCROLLBACK = (1u << 9);
// Local client can answer MSG_REQUEST_SCROLLBACK with MSG_PUSH_SCROLLBACK.
inline constexpr uint32_t CAP_PUSH_SCROLLBACK         = (1u << 10);
// Client understands cursor/margin state for byte-stream scrollback replay.
inline constexpr uint32_t CAP_SCROLLBACK_STATE        = (1u << 11);
// Both ends speak rendered-cell scrollback forwarding.
inline constexpr uint32_t CAP_RENDERED_SCROLLBACK     = (1u << 12);
// Mac is the source of truth for scrollback content.
inline constexpr uint32_t CAP_AUTHORITATIVE_SCROLLBACK = (1u << 13);
// Claude Code transcript streaming, in the daemon's own messages.
inline constexpr uint32_t CAP_CLAUDE_TRANSCRIPT = (1u << 14);
// LOCAL (Mac) client can answer MSG_REQUEST_FINGERPRINT.
inline constexpr uint32_t CAP_TRANSCRIPT_FINGERPRINT = (1u << 15);
// Daemon accepts MSG_AUTO_ANSWER_POLICY.
inline constexpr uint32_t CAP_AUTO_ANSWER_POLICY = (1u << 16);

// Client can decode the daemon's compressed rendered scrollback.
inline constexpr uint32_t CAP_COMPRESSED_SCROLLBACK = (1u << 17);

// Client can receive MSG_AUTO_ANSWER_PHRASES.
inline constexpr uint32_t CAP_AUTO_ANSWER_PHRASES = (1u << 18);

// Peer speaks MSG_AUTO_ANSWER_SESSION_PHRASES: the per-session armed subset.
inline constexpr uint32_t CAP_AUTO_ANSWER_SESSION_PHRASES = (1u << 19);

// Per-session runtime state (MSG_SESSION_RUNTIME_STATE).
inline constexpr uint32_t CAP_SESSION_RUNTIME_STATE = (1u << 20);

// Attention reporting (RUNTIME_FLAG_ATTENTION).
inline constexpr uint32_t CAP_SESSION_ATTENTION = (1u << 21);

// Session/window notes (MSG_SESSION_NOTE, MSG_SESSION_NOTE_STATE).
inline constexpr uint32_t CAP_SESSION_NOTE = (1u << 22);

// A remote client's foreground state, in the daemon's own messages.
inline constexpr uint32_t CAP_CLIENT_VISIBILITY = (1u << 23);

// Shared note preferences (MSG_NOTE_PREFS).
inline constexpr uint32_t CAP_NOTE_PREFS = (1u << 24);

// Opening a tab on request (MSG_TAB_OPEN_REQ, MSG_TAB_OPEN_RESP).
inline constexpr uint32_t CAP_TAB_CONTROL = (1u << 25);

// Reading a tab's screen on request (MSG_TAB_READ_REQ, MSG_TAB_READ_RESP).
inline constexpr uint32_t CAP_TAB_READ = (1u << 26);

// Typing into a tab on request, and MSG_TAB_PREFS and MSG_TAB_PREF_SET.
inline constexpr uint32_t CAP_TAB_KEYS = (1u << 27);

// Tabs writing to each other, in the daemon's own messages.
inline constexpr uint32_t CAP_TAB_INBOX = (1u << 28);

// The questions an AI tool may answer (MSG_TAB_RULES and the like).
inline constexpr uint32_t CAP_TAB_RULES = (1u << 29);

// Typing an instruction into another tab's AI, in the daemon's own messages.
inline constexpr uint32_t CAP_TAB_SEND = (1u << 30);

// Pasting an image from a paired device, in the daemon's own messages.
inline constexpr uint32_t CAP_IMAGE_PASTE = (1u << 31);

// The most phrases a MSG_AUTO_ANSWER_PHRASES list may declare.
inline constexpr uint16_t MAX_AUTO_ANSWER_PHRASES = 256;

// All capabilities supported by this daemon
inline constexpr uint32_t DAEMON_CAPABILITIES =
    CAP_PERSISTENT_TERMIOS | CAP_FG_PROCESS_UPDATES |
    CAP_SIGNAL_FORWARDING  | CAP_REPLAY_CHUNKED |
    CAP_COLOR_SCHEME       | CAP_SESSION_LIST |
    CAP_SESSION_GROUPING   | CAP_PROFILES |
    CAP_WINDOW_CONTROL     | CAP_CREATE_WITH_SCROLLBACK |
    CAP_PUSH_SCROLLBACK    | CAP_SCROLLBACK_STATE |
    CAP_RENDERED_SCROLLBACK | CAP_AUTHORITATIVE_SCROLLBACK |
    CAP_CLAUDE_TRANSCRIPT   | CAP_TRANSCRIPT_FINGERPRINT |
    CAP_AUTO_ANSWER_POLICY  | CAP_COMPRESSED_SCROLLBACK |
    CAP_AUTO_ANSWER_PHRASES | CAP_AUTO_ANSWER_SESSION_PHRASES |
    CAP_SESSION_RUNTIME_STATE | CAP_SESSION_ATTENTION |
    CAP_SESSION_NOTE | CAP_CLIENT_VISIBILITY | CAP_NOTE_PREFS |
    CAP_TAB_CONTROL | CAP_TAB_READ | CAP_TAB_KEYS | CAP_TAB_INBOX | CAP_TAB_RULES |
    CAP_TAB_SEND | CAP_IMAGE_PASTE;

// Second capability word (TLV_CAPS2).

// Panes as parts of a tab: tab ids and pane blocks.
inline constexpr uint32_t CAP2_PANES = (1u << 0);

// Who asked for a close the daemon passes to the app.
inline constexpr uint32_t CAP2_CONTROL_ORIGIN = (1u << 1);

// The tab a close or a split the daemon passes to the app was judged in.
inline constexpr uint32_t CAP2_APP_TAB_CHECK = (1u << 3);

// Swapping two panes and turning a split on a helper's behalf.
inline constexpr uint32_t CAP2_PANE_ARRANGE = (1u << 5);

// Moving a split's divider on a helper's behalf.
inline constexpr uint32_t CAP2_PANE_SIZE = (1u << 7);

// Profiles and how panes look, on a helper's behalf.
inline constexpr uint32_t CAP2_PROFILES = (1u << 8);

// A pane's AI session, for remote clients to show and resume.
inline constexpr uint32_t CAP2_PANE_AI_RESUME = (1u << 13);

// The app's question about a pane's AI session, for remote clients to answer.
inline constexpr uint32_t CAP2_PANE_AI_ASK = (1u << 14);

// The app's Recently Closed list, for remote clients to show and reopen.
inline constexpr uint32_t CAP2_CLOSED_TABS = (1u << 15);

// Removing a Recently Closed entry for good, from a remote client.
inline constexpr uint32_t CAP2_CLOSED_TAB_DELETE = (1u << 16);

// The quiet wait after MSG_TAB_PREFS' flags.
inline constexpr uint32_t CAP2_QUIET_NOTICE = (1u << 17);

// Browser panes for AI tools: MSG_BROWSER_REQ and MSG_BROWSER_RESP.
inline constexpr uint32_t CAP2_BROWSER = (1u << 19);

// Actions on tabs and panes for AI tools: MSG_TAB_ACTION_REQ and MSG_TAB_ACTION_RESP.
inline constexpr uint32_t CAP2_TAB_ACTION = (1u << 20);

// The app's browser panes, for remote clients.
inline constexpr uint32_t CAP2_REMOTE_BROWSER = (1u << 21);

// The app's browsing history and bookmarks, for remote clients.
inline constexpr uint32_t CAP2_REMOTE_BROWSING = (1u << 22);

// CRT Plus's own notices (MSG_TAB_NOTICE) and hook-reported turns (MSG_TAB_TURN).
inline constexpr uint32_t CAP2_APP_NOTICE = (1u << 23);

// Who typed the prompts Claude Code was given in a session: MSG_PROMPT_SOURCE.
inline constexpr uint32_t CAP2_PROMPT_SOURCE = (1u << 24);

// One tab acting on or writing to another, without what it said: MSG_TAB_LINK.
inline constexpr uint32_t CAP2_TAB_LINK = (1u << 27);

// Who asks for a pane to open or close, and which tabs their holder opened
// itself, for the app to hold an Orchestrator to its rules and to pick a new
// pane's spot. Also a compact Claude Code made in the middle of a turn, which a
// helper reports (MSG_TAB_HOOK) and the app is told of (MSG_TAB_COMPACT).
inline constexpr uint32_t CAP2_ORCHESTRATOR = (1u << 31);

// The app's Clear History of one pane: MSG_CLEAR_HISTORY,
// [36B session_id][8B LE output drawn][the screen, as the bytes that draw it].
// The output drawn counts the MSG_OUTPUT bytes for the session the app had
// drawn when it took the screen, since its CREATE_OK or ATTACH_OK. The
// session's replay holds only the screen then, and the output the daemon sent
// after those bytes. A daemon from before it does not grant it, and an app
// that was not granted it sends none.
inline constexpr uint32_t CAP2_CLEAR_HISTORY = (1u << 29);
inline constexpr uint32_t CLEAR_HISTORY_HEADER_LEN = SESSION_ID_LEN + 8;  // 44

// A pane's chat with its AI tool, for remote clients.
inline constexpr uint32_t CAP2_CHAT_FEED = (1u << 30);
inline constexpr uint32_t CHAT_FEED_FIXED      = SESSION_ID_LEN + 1 + 4 + 4;   // 45
inline constexpr uint32_t CHAT_FEED_MAX        = 256 * 1024;
inline constexpr uint32_t CHAT_ACTION_FIXED    = 4 + SESSION_ID_LEN + 1;       // 41
enum ChatFeedKind : uint8_t {
    CHAT_FEED_STATE    = 1,
    CHAT_FEED_TURNS    = 2,
    CHAT_FEED_SENT     = 3,
    CHAT_FEED_QUESTION = 4,
    CHAT_FEED_GONE     = 5,
};

// The third word's bits (TLV_CAPS3).
// The app's own asks, for a pane or a device, for remote clients to show and answer.
inline constexpr uint32_t CAP3_PANE_ASKS = (1u << 0);

// MSG_NOTE_PREFS flag: ask before closing a tab, pane or window with a note.
inline constexpr uint8_t NOTE_PREF_CONFIRM_DELETE = 0x01;

enum NoteOp : uint8_t {
    NOTE_OP_SET    = 0x01,
    NOTE_OP_APPEND = 0x02,   // atomic daemon-side; never read-modify-write
    NOTE_OP_GET    = 0x03,
    NOTE_OP_MIGRATE = 0x04, // adopt another session id's SESSION note
    NOTE_OP_DELETE = 0x05, // remove the record outright
    NOTE_OP_GC     = 0x06, // drop every record nothing live can reach
    NOTE_OP_TAB_ADOPT = 0x07, // give a tab its note from its panes', once
};

enum NoteScope : uint8_t {
    NOTE_SCOPE_SESSION = 0x01,
    NOTE_SCOPE_WINDOW  = 0x02,   // applied to every session in the window
    NOTE_SCOPE_TAB     = 0x03, // the tab's note, keyed by the tab id (CAP2_PANES)
};

enum NoteStatus : uint8_t {
    NOTE_OK          = 0x00,
    NOTE_CONFLICT    = 0x01,   // expected_rev did not match; current value returned
    NOTE_TOO_LARGE   = 0x02,
    NOTE_BAD_TEXT    = 0x03,   // control characters other than \n and \t, or invalid UTF-8
    NOTE_NOT_FOUND   = 0x04,   // no such session, or (window scope) no window uuid yet
    NOTE_BAD_REQUEST = 0x05,   // malformed frame / unknown op or scope / an op the sender may not use
    NOTE_STORE_FAIL  = 0x06,   // could not be made durable; NOT acknowledged as written
    NOTE_UNSUPPORTED = 0x07,   // sender did not negotiate CAP_SESSION_NOTE
    NOTE_MIGRATED    = 0x08, // accepted: the answer to a NOTE_OP_MIGRATE
};

// True when this status carries the daemon's current note; the others carry a placeholder.
inline constexpr bool note_status_has_value(uint8_t status) {
    return status == NOTE_OK || status == NOTE_MIGRATED || status == NOTE_CONFLICT ||
           status == NOTE_TOO_LARGE || status == NOTE_BAD_TEXT ||
           status == NOTE_STORE_FAIL;
}

// Revision sentinel: write without checking.
inline constexpr uint32_t NOTE_REV_ANY = 0xFFFFFFFFu;

// The largest note, in bytes.
inline constexpr size_t NOTE_MAX_BYTES = 4096;

// Answer to a MSG_TAB_OPEN_REQ.
enum TabOpenStatus : uint8_t {
    // Sent by the app:
    TAB_OPEN_OK        = 0x00,  // the tab is there, and session_id names it
    TAB_OPEN_REFUSED   = 0x01,  // the app declined: nothing to open a tab in
    TAB_OPEN_FAILED    = 0x02,  // the app tried and could not
    // Sent by the daemon, which never forwards these to the app:
    TAB_OPEN_UNKNOWN   = 0x03,  // no answer in time; the tab may still appear
    TAB_OPEN_NO_ORIGIN = 0x04,  // cannot tell which tab is asking
    TAB_OPEN_NO_APP    = 0x05,  // CRT Plus is not connected, or cannot open tabs
    TAB_OPEN_TAB_CHANGED = 0x06,  // MSG_PANE_OPEN_REQ's target no longer holds; nothing opened
    // Sent by the app (CAP2_ORCHESTRATOR):
    TAB_OPEN_LIMIT     = 0x07,  // an Orchestrator with as many panes open as the person lets it have
    TAB_OPEN_NO_ROOM   = 0x08,  // PANE_SPLIT_ANY: no pane it may split there has room for two
};

// Caps on MSG_TAB_OPEN_REQ's text fields.
inline constexpr size_t TAB_OPEN_MAX_FOLDER = 1024;
inline constexpr size_t TAB_OPEN_MAX_COMMAND = 16 * 1024;
inline constexpr size_t TAB_OPEN_MAX_TITLE = 128;

// MSG_BROWSER_REQ's action.
enum BrowserAction : uint8_t {
    BROWSER_OPEN       = 0x01,
    BROWSER_LIST       = 0x02,
    BROWSER_NAVIGATE   = 0x03,
    BROWSER_READ       = 0x04,
    BROWSER_CLICK      = 0x05,
    BROWSER_TYPE       = 0x06,
    BROWSER_PRESS      = 0x07,
    BROWSER_WAIT       = 0x08,
    BROWSER_EVAL       = 0x09,
    BROWSER_CONSOLE    = 0x0A,
    BROWSER_SCREENSHOT = 0x0B,
    BROWSER_SCROLL     = 0x0C,
    BROWSER_VIEWPORT   = 0x0D,
    BROWSER_SELECT     = 0x0E,
    BROWSER_CLOSE      = 0x0F,
    BROWSER_ASK        = 0x10,
    BROWSER_DIALOG     = 0x11,
    BROWSER_UPLOAD     = 0x12,
    BROWSER_LINK       = 0x13,
    SIMULATOR_OPEN       = 0x14,
    SIMULATOR_LIST       = 0x15,
    SIMULATOR_CLOSE      = 0x16,
    SIMULATOR_ASK        = 0x17,
    SIMULATOR_SCREENSHOT = 0x18,
    SIMULATOR_TAP        = 0x19,
    SIMULATOR_SWIPE      = 0x1A,
    SIMULATOR_LONG_PRESS = 0x1B,
    SIMULATOR_APPEARANCE = 0x1C,
    SIMULATOR_TYPE       = 0x1D,
    SIMULATOR_PRESS      = 0x1E,
    SIMULATOR_DEVICE     = 0x1F,
    SIMULATOR_SHOW       = 0x20,
    SIMULATOR_BORROW       = 0x21,
    SIMULATOR_SHARE_REPLY  = 0x22,
    SIMULATOR_SHARE_STATUS = 0x23,
    SIMULATOR_RETURN       = 0x24,
    SIMULATOR_AUDIO_INPUT  = 0x25,
    SIMULATOR_SETTINGS     = 0x26,
    SIMULATOR_PERFORMANCE  = 0x27,
    SIMULATOR_APP          = 0x28,
    SIMULATOR_LOAD         = 0x29,
    FILE_OPEN   = 0x2A,
    FILE_LIST   = 0x2B,
    FILE_CLOSE  = 0x2C,
    FILE_ASK    = 0x2D,
    FILE_READ   = 0x2E,
    FILE_SHOW   = 0x2F,
    FILE_EDIT   = 0x30,
    FILE_SAVE   = 0x31,
    FILE_RELOAD = 0x32,
    FILE_SET    = 0x33,
    // A tab of browser, simulator, Android or file panes alone: it runs no
    // session, so the daemon's tab list and tab actions do not know it.
    PANE_TAB_LIST   = 0x34,
    PANE_TAB_SHOW   = 0x35,
    PANE_TAB_RESIZE = 0x36,
    PANE_TAB_CLOSE  = 0x37,
    BROWSER_SAVE    = 0x38,
    // 0x39 is PANE_TAB_MOVE (shared/tab_move.h).
    // Every tab with all its panes, how it is split and each pane's size.
    PANE_LIST       = 0x3A,
    // What a pane is told as its tab's Orchestrator, or a pane made that or no
    // longer.
    PANE_ORCHESTRATOR = 0x3B,
};

// How long a holder may ask a borrower to wait, in minutes.
inline constexpr int SIMULATOR_SHARE_WAIT_MAX_MINUTES = 120;

// MSG_BROWSER_RESP status.
enum BrowserStatus : uint8_t {
    BROWSER_OK              = 0,
    BROWSER_NO_APP          = 1,   // no app, or one without CAP2_BROWSER
    BROWSER_NO_ORIGIN       = 2,   // the helper runs in no CRT Plus tab
    BROWSER_NO_PANE         = 3,   // no such browser pane, or none meant
    BROWSER_NOT_HANDED_OVER = 4,   // not the requester's: the person's, or another AI's
    BROWSER_NOT_ALLOWED     = 5,   // a Settings switch is off
    BROWSER_FAILED          = 6,   // the page did not do it: result's "error" says why
    BROWSER_TIMEOUT         = 7,   // not done within timeout_ms
    BROWSER_REFUSED         = 8,   // rate limited, or a request the app does not take (BrowserAction says which)
};

// MSG_BROWSER_REQ's timeouts, and its most bytes of args and of a result.
inline constexpr uint32_t BROWSER_MAX_TIMEOUT_MS    = 60000;
inline constexpr uint32_t BROWSER_DEFAULT_TIMEOUT_MS = 10000;
inline constexpr uint32_t BROWSER_TIMEOUT_MARGIN_MS = 3000;
inline constexpr uint32_t BROWSER_MAX_ARGS          = 256 * 1024;
inline constexpr uint32_t BROWSER_MAX_RESULT        = 4 * 1024 * 1024;
// BROWSER_SCREENSHOT's longest side, in pixels.
inline constexpr uint32_t BROWSER_SCREENSHOT_MAX_SIDE = 8000;
// BROWSER_VIEWPORT's width and height, in CSS pixels.
inline constexpr uint32_t BROWSER_VIEWPORT_MIN_SIDE = 200;
inline constexpr uint32_t BROWSER_VIEWPORT_MAX_SIDE = 4000;
// BROWSER_UPLOAD: the most files one action sets, and their size together.
inline constexpr uint32_t BROWSER_UPLOAD_MAX_FILES = 20;
inline constexpr uint32_t BROWSER_UPLOAD_MAX_BYTES = 50 * 1024 * 1024;
// BROWSER_SAVE: the most bytes one action saves.
inline constexpr uint32_t BROWSER_SAVE_MAX_BYTES = 1024 * 1024 * 1024;
// SIMULATOR_SWIPE's and SIMULATOR_LONG_PRESS's duration_ms at most.
inline constexpr uint32_t SIMULATOR_MAX_GESTURE_MS = 5000;
// SIMULATOR_TYPE's text at most, in characters, and its times.
inline constexpr uint32_t SIMULATOR_TYPE_MAX_CHARS = 500;
inline constexpr uint32_t SIMULATOR_KEY_MAX_TIMES = 100;
// FILE_READ's text, in characters: when max_chars is not given, and at most.
inline constexpr uint32_t FILE_READ_DEFAULT_CHARS = 50000;
inline constexpr uint32_t FILE_READ_MAX_CHARS = 500000;

// MSG_TAB_ACTION_REQ action.
enum TabAction : uint8_t {
    TAB_ACTION_RENAME_TAB  = 0x01,
    TAB_ACTION_RENAME_PANE = 0x02,
    TAB_ACTION_RESIZE_WINDOW = 0x03,
    TAB_ACTION_SHOW_TAB = 0x04,
};

// TAB_ACTION_RESIZE_WINDOW's width and height, in points.
inline constexpr uint32_t WINDOW_MIN_WIDTH  = 320;
inline constexpr uint32_t WINDOW_MIN_HEIGHT = 240;
inline constexpr uint32_t WINDOW_MAX_SIDE   = 10000;

// MSG_TAB_ACTION_REQ facts, from the daemon to the app.
inline constexpr uint8_t TAB_ACTION_FACT_OWNS_PANE = 0x01;  // the target is the requester's, as close_pane judges a pane
inline constexpr uint8_t TAB_ACTION_FACT_OWNS_TAB  = 0x02;  // its whole tab is, as close_tab judges a tab
inline constexpr uint8_t TAB_ACTION_FACT_OWN_PANE  = 0x04;  // the target is the session the requester runs in
inline constexpr uint8_t TAB_ACTION_FACT_OWN_TAB   = 0x08;  // the requester runs in the target's tab

// MSG_TAB_ACTION_RESP status.
enum TabActionStatus : uint8_t {
    TAB_ACTION_OK          = 0,
    TAB_ACTION_NO_APP      = 1,   // no app, or one without CAP2_TAB_ACTION
    TAB_ACTION_NO_SESSION  = 2,   // no such pane
    TAB_ACTION_TAB_CHANGED = 3,   // the pane is not in that tab, or the tab's panes changed
    TAB_ACTION_NOT_YOURS   = 4,   // not the requester's, and the person has not let it reach further
    TAB_ACTION_NOT_ALLOWED = 5,   // a Settings switch is off
    TAB_ACTION_FAILED      = 6,   // the app did not do it: result's "error" says why
    TAB_ACTION_UNKNOWN     = 7,   // no answer in time: it may or may not have happened
    TAB_ACTION_REFUSED     = 8,   // rate limited, or an action or args the app does not take
};

inline constexpr uint32_t TAB_ACTION_MAX_TIMEOUT_MS     = 60000;
inline constexpr uint32_t TAB_ACTION_TIMEOUT_MARGIN_MS  = 3000;
inline constexpr uint32_t TAB_ACTION_MAX_ARGS           = 64 * 1024;
inline constexpr uint32_t TAB_ACTION_MAX_RESULT         = 1024 * 1024;

// How long the daemon waits for the Mac to answer a MSG_TAB_OPEN_REQ.
inline constexpr int TAB_OPEN_TIMEOUT_MS = 5000;

// Answer to a MSG_TAB_READ_REQ.
enum TabReadStatus : uint8_t {
    // Sent by the app:
    TAB_READ_OK        = 0x00,  // text is the tab's screen
    TAB_READ_NOT_SHOWN = 0x01,  // the session exists, but no terminal in the app shows it
    // Sent by the daemon, which never forwards these to the app:
    TAB_READ_NO_SESSION = 0x02, // no such tab
    TAB_READ_UNKNOWN    = 0x03, // the app did not answer in time
    TAB_READ_NO_APP     = 0x04, // CRT Plus is not connected, or cannot read tabs
    TAB_READ_BUSY       = 0x05, // too many reads at once; ask again shortly
    // For MSG_TAB_READ_ACK_REQ only:
    TAB_READ_ACKNOWLEDGED = 0x06, // read, and the tab's badge is clear
    TAB_READ_QUESTION     = 0x07, // read; a question is on the screen, so nothing was cleared
    TAB_READ_NOT_OWNER    = 0x08, // (daemon) the asker's tab does not own that tab
    TAB_READ_TAB_CHANGED  = 0x09, // (daemon) the target no longer holds; no screen
};

// A read's most history lines and text, and the cursor sentinel.
inline constexpr uint16_t TAB_READ_MAX_HISTORY = 1000;
inline constexpr uint32_t TAB_READ_MAX_TEXT = 256 * 1024;
inline constexpr uint16_t TAB_READ_NO_CURSOR = 0xFFFF;

// MSG_TAB_PREFS flags.
inline constexpr uint8_t TAB_PREF_AI_MAY_TYPE = 0x01;
inline constexpr uint8_t TAB_PREF_NUDGE       = 0x02;
inline constexpr uint8_t TAB_PREF_AUTO_ANSWER = 0x04;
inline constexpr uint8_t TAB_PREF_AI_MAY_SEND = 0x08;
// Whether an AI tool may close tabs, and tabs other than its own.
inline constexpr uint8_t TAB_PREF_AI_MAY_CLOSE     = 0x10;
inline constexpr uint8_t TAB_PREF_AI_MAY_CLOSE_ANY = 0x20;
// Whether a helper outside every CRT Plus tab may use the helper socket.
inline constexpr uint8_t TAB_PREF_OUTSIDE_TOOLS    = 0x40;
// Whether an AI tool may change profiles and how panes look.
inline constexpr uint8_t TAB_PREF_AI_PROFILES      = 0x80;
// MSG_TAB_PREFS' quiet wait: the default and the most, in seconds.
inline constexpr uint16_t TAB_QUIET_NOTICE_DEFAULT_SECS = 60;
inline constexpr uint16_t TAB_QUIET_NOTICE_MAX_SECS = 3600;
inline constexpr size_t TAB_AI_TOOL_MAX = 32;
inline constexpr size_t TAB_AI_ID_MAX = 128;
inline constexpr size_t TAB_LIST_TEXT_MAX = 256;

// MSG_TAB_HANDOVER_STATE entry flags (CAP2_ORCHESTRATOR).
inline constexpr uint8_t TAB_HANDOVER_OPENED = 0x01;  // its owner opened it, and the person did not hand it over

// MSG_TAB_HANDOVER_DONE outcomes.
enum TabHandoverOutcome : uint8_t {
    TAB_HANDOVER_ALLOWED      = 0x00,
    TAB_HANDOVER_REFUSED      = 0x01,  // the person said no
    TAB_HANDOVER_TIMED_OUT    = 0x02,
    TAB_HANDOVER_ENDED        = 0x03,  // cancelled: a tab ended, or the asker went away
};

inline constexpr size_t TAB_HANDOVER_REASON_MAX = 200;
inline constexpr size_t TAB_HANDOVER_TEXT_MAX = 200;
inline constexpr int TAB_HANDOVER_ASK_MS = 120000;        // the person's time to decide
inline constexpr size_t TAB_HANDOVER_GROUP_MAX = 8;       // tabs in one MSG_TAB_HANDOVER_GROUP
inline constexpr int TAB_HANDOVER_DENY_COOLDOWN_MS = 60000; // the same tab asking again for the same tab

// What an ask of the app's own is for (MSG_TAB_HANDOVER_ASK, CAP3_PANE_ASKS).
enum AppAskKind : uint8_t {
    APP_ASK_BROWSER   = 1,  // a browser pane
    APP_ASK_SIMULATOR = 2,  // a simulator pane
    APP_ASK_FILE      = 3,  // an editor pane
    APP_ASK_DEVICE    = 4,  // a simulated device another AI tool holds
};
inline constexpr uint8_t APP_ASK_HELD = 0x01;       // flag: another AI tool has it now
inline constexpr size_t APP_ASK_SHOWING_MAX = 1024; // the address, device or path it shows

// A row whose question may sit a paragraph of the CLI's apart from its list.
inline constexpr uint8_t TAB_RULE_SET_APART = 0x01;
// MSG_TAB_RULE_LIST only: the row is ticked, its checkbox in Settings > AI on.
inline constexpr uint8_t TAB_RULE_ENABLED = 0x02;
// MSG_TAB_RULES only: the daemon does not answer this row by itself in an MCP tool's box.
inline constexpr uint8_t TAB_RULE_NOT_MCP = 0x08;
// The AI a row is for, in its flags (TAB_AI_*).
inline constexpr uint8_t TAB_RULE_AI_SHIFT = 4;
inline constexpr uint8_t TAB_RULE_AI_MASK = 0x70;
inline constexpr uint8_t TAB_AI_ANY = 0;
inline constexpr uint8_t TAB_AI_CLAUDE = 1;
inline constexpr uint8_t TAB_AI_CODEX = 2;
inline constexpr uint8_t TAB_AI_GEMINI = 3;
inline constexpr uint8_t TAB_AI_COPILOT = 4;
inline constexpr uint8_t TAB_AI_ANTIGRAVITY = 5;

inline constexpr size_t TAB_RULES_MAX = 64;
inline constexpr size_t TAB_RULE_TEXT_MAX = 200;
// Rows in MSG_TAB_RULE_LIST at most, ticked or not.
inline constexpr size_t TAB_RULE_LIST_MAX = 256;
// The longest id of a row or a phrase, in bytes.
inline constexpr size_t TAB_RULE_ID_MAX = 64;

// The longest message between tabs, in bytes.
inline constexpr size_t TAB_MSG_MAX = 4096;

enum WindowControlAction : uint8_t {
    WINDOW_CONTROL_NEW_WINDOW = 0x01,
    WINDOW_CONTROL_NEW_TAB    = 0x02,
    WINDOW_CONTROL_CLOSE_WINDOW = 0x03,
    WINDOW_CONTROL_CLOSE_TAB    = 0x04, // close a tab
    WINDOW_CONTROL_CLOSE_PANE   = 0x05, // close one pane of a tab
    WINDOW_CONTROL_DETACH_PANE  = 0x06, // move one pane into a tab of its own
};

// Who asked for a CLOSE_TAB or CLOSE_PANE (CAP2_CONTROL_ORIGIN).
enum WindowControlOrigin : uint8_t {
    WINDOW_CONTROL_FROM_DEVICE = 0x01,  // a person on a paired device
    WINDOW_CONTROL_FROM_HELPER = 0x02,  // an AI tool, past the daemon's guards
};

// MSG_WINDOW_CONTROL_REFUSED reason.
inline constexpr uint8_t WINDOW_CONTROL_REFUSED_LAST_WINDOW = 0x01;  // it would close the last tab of the last window
inline constexpr uint8_t WINDOW_CONTROL_REFUSED_TAB_CHANGED = 0x02;  // the session is not in the tab sent
inline constexpr uint8_t WINDOW_CONTROL_REFUSED_NOT_OPENED  = 0x03;  // an Orchestrator closes only panes it opened
inline constexpr uint8_t WINDOW_CONTROL_REFUSED_NOT_ALLOWED = 0x04;  // the person does not let that AI tool close any

// -------------------------------------------------------------------
// Wire format helpers (little-endian)
// -------------------------------------------------------------------
inline void write_u16_le(uint8_t *dst, uint16_t val) {
    dst[0] = static_cast<uint8_t>(val & 0xFF);
    dst[1] = static_cast<uint8_t>((val >> 8) & 0xFF);
}

inline void write_u32_le(uint8_t *dst, uint32_t val) {
    dst[0] = static_cast<uint8_t>(val & 0xFF);
    dst[1] = static_cast<uint8_t>((val >> 8) & 0xFF);
    dst[2] = static_cast<uint8_t>((val >> 16) & 0xFF);
    dst[3] = static_cast<uint8_t>((val >> 24) & 0xFF);
}

inline void write_u64_le(uint8_t *dst, uint64_t val) {
    for (int i = 0; i < 8; i++)
        dst[i] = static_cast<uint8_t>((val >> (i * 8)) & 0xFF);
}

inline uint16_t read_u16_le(const uint8_t *src) {
    return static_cast<uint16_t>(src[0]) |
           (static_cast<uint16_t>(src[1]) << 8);
}

inline uint32_t read_u32_le(const uint8_t *src) {
    return static_cast<uint32_t>(src[0]) |
           (static_cast<uint32_t>(src[1]) << 8) |
           (static_cast<uint32_t>(src[2]) << 16) |
           (static_cast<uint32_t>(src[3]) << 24);
}

inline uint64_t read_u64_le(const uint8_t *src) {
    uint64_t val = 0;
    for (int i = 0; i < 8; i++)
        val |= static_cast<uint64_t>(src[i]) << (i * 8);
    return val;
}

// Write a length-prefixed string, cut to UINT16_MAX bytes; returns the bytes written.
inline size_t write_string(uint8_t *dst, const char *str, size_t len) {
    if (len > UINT16_MAX) {
#ifdef LOG_WARN
        LOG_WARN("write_string: truncating %zu bytes to %u", len, (unsigned)UINT16_MAX);
#else
        fprintf(stderr, "[WARN] write_string: truncating %zu bytes to %u\n", len, (unsigned)UINT16_MAX);
#endif
        len = UINT16_MAX;
    }
    write_u16_le(dst, static_cast<uint16_t>(len));
    if (len > 0)
        memcpy(dst + 2, str, len);
    return 2 + len;
}

// Read a length-prefixed string; false when src holds too few bytes.
inline bool read_string(const uint8_t *src, size_t available,
                        const char **out, uint16_t *out_len, size_t *consumed) {
    if (available < 2)
        return false;
    uint16_t len = read_u16_le(src);
    if (available < 2u + len)
        return false;
    *out = reinterpret_cast<const char *>(src + 2);
    *out_len = len;
    *consumed = 2 + len;
    return true;
}

// Find the first TLV item tagged `tag` in src[0..available); stops at one that overruns.
inline bool find_tlv(const uint8_t *src, size_t available, uint8_t tag,
                     const uint8_t **value, size_t *value_len) {
    size_t pos = 0;
    while (available - pos >= 2) {
        const size_t len = src[pos + 1];
        if (len > available - pos - 2)
            return false;
        if (src[pos] == tag) {
            *value = src + pos + 2;
            *value_len = len;
            return true;
        }
        pos += 2 + len;
    }
    return false;
}

// True only for about:blank or an http(s) address: no file, script or data URL.
inline bool remote_browser_url_ok(const uint8_t *url, size_t len) {
    if (len == 0 || len > REMOTE_BROWSER_URL_MAX) return false;
    for (size_t i = 0; i < len; ++i)
        if (url[i] <= 0x20 || url[i] >= 0x7f) return false;
    static constexpr char blank[] = "about:blank";
    if (len == sizeof(blank) - 1 && memcmp(url, blank, len) == 0) return true;
    size_t at = 0;
    for (const char *s = "http"; *s; ++s, ++at)
        if (at >= len || (url[at] | 0x20) != static_cast<uint8_t>(*s)) return false;
    if (at < len && (url[at] | 0x20) == 's') ++at;
    if (len - at < 3 || memcmp(url + at, "://", 3) != 0) return false;
    at += 3;
    // A user name, when an '@' comes before the path, the query or the fragment.
    for (size_t i = at; i < len && url[i] != '/' && url[i] != '?' && url[i] != '#'; ++i) {
        if (url[i] == '@') {
            at = i + 1;
            break;
        }
    }
    return at < len && url[at] != ':' && url[at] != '/' && url[at] != '?' && url[at] != '#' && url[at] != '@';
}

// A bookmark node's id: 1..BROWSING_ID_MAX bytes of 0-9, A-Z, a-z, '_' and '-'.
inline bool browsing_id_ok(const uint8_t *p, size_t len) {
    if (len == 0 || len > BROWSING_ID_MAX) return false;
    for (size_t i = 0; i < len; ++i) {
        const uint8_t c = p[i];
        if (!((c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || c == '_' || c == '-'))
            return false;
    }
    return true;
}

// A search engine key: 1..WEB_SEARCH_ENGINE_MAX bytes of a-z, 0-9 and '-'.
inline bool web_search_engine_ok(const uint8_t *key, size_t len) {
    if (len == 0 || len > WEB_SEARCH_ENGINE_MAX) return false;
    for (size_t i = 0; i < len; ++i) {
        const uint8_t c = key[i];
        if (!((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-')) return false;
    }
    return true;
}

// Build a message header (type + payload length) into dst[0..4].
inline void write_header(uint8_t *dst, uint8_t type, uint32_t payload_len) {
    dst[0] = type;
    write_u32_le(dst + 1, payload_len);
}

#endif // CRT_PLUS_LOCAL_PROTOCOL_H
