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

// The wire protocol between the CRT Plus app and its session daemon: the
// message types, constants, error codes and binary encoding helpers both
// sides use. The daemon's other clients, helpers and remote clients, have
// messages and constants of their own, which the daemon declares apart.

#ifndef CRT_PLUS_LOCAL_PROTOCOL_H
#define CRT_PLUS_LOCAL_PROTOCOL_H

#include <cstdint>
#include <cstring>

#include <cstdio>

// Protocol version
inline constexpr uint8_t PROTOCOL_VERSION = 3;

// The version of what the app and the daemon say to each other, which both
// compile in from this header. Bump it by hand with any change that needs both
// sides changed together: a message either side now writes or reads
// differently, or a new one the other side must know. A daemon refuses an app
// whose HELLO carries another version (MSG_ERROR, ERR_PROTOCOL_ERROR), so the
// two never misread each other.
//
// The app's HELLO: [1B PROTOCOL_VERSION][4B capabilities][4B pid]
// [2B 2][2B LOCAL_PROTOCOL_VERSION], then TLV items (TLV_CAPS2). HELLO_OK to
// the app: [1B PROTOCOL_VERSION][4B capabilities][4B daemon pid][2B len]
// [hardware model][2B 2][2B LOCAL_PROTOCOL_VERSION], then TLV items. A HELLO
// without that field is not checked; a field of any other length, such as the
// git build id apps sent before this version existed, is another version.
//
// Equal versions do not mean equal code, so the daemon also checks its own
// executable whenever the app says HELLO: when the file it was started from now
// holds another build (an update or a reinstall replaced it), the daemon exits
// without answering, launchd starts the new one, and the app reconnects to it.
inline constexpr uint16_t LOCAL_PROTOCOL_VERSION = 1;

// Header: 1 byte type + 4 bytes length (LE) = 5 bytes
inline constexpr size_t HEADER_SIZE = 5;

// Max message size: 16 MB (must accommodate large font files like Iosevka ~13 MB)
inline constexpr uint32_t MAX_MESSAGE_SIZE = 16 * 1024 * 1024;

// Session ID length (UUID string: xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx)
inline constexpr size_t SESSION_ID_LEN = 36;

// Pairing code length (6 digits)
inline constexpr int PAIRING_CODE_LEN = 6;

// Color scheme payload: fg(4) + bg(4) + 256 ANSI colors(256*4) + frame(4) = 1036 bytes
inline constexpr size_t COLOR_SCHEME_SIZE = 4 + 4 + 256 * 4 + 4;

// A second capability word, every bit of the first being taken: 4 bytes, see
// CAP2_PANES. Any client may offer it in HELLO, as a TLV item (find_tlv) after
// the [2B len][bytes] field that follows the pid (the app's local version, see
// LOCAL_PROTOCOL_VERSION). The daemon answers with the bits both support, as a
// TLV item after the [2B len][bytes] field that follows HELLO_OK's hardware
// model, and only to a client that offered it. A missing item means 0. Older
// daemons ignore the item. Tags this header does not define are taken by the
// daemon's other clients.
inline constexpr uint8_t TLV_CAPS2            = 0x02;

// -------------------------------------------------------------------
// Message types
// -------------------------------------------------------------------
// The ids this list skips are taken by the daemon's messages with its other
// clients, helpers and remote clients: a new message needs an id neither uses.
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
    // The app may append [2B length][founding session UUID] after window_uuid.
    // Empty means no founding-session authority. Remotes cannot set it. Older
    // clients omit it; they receive no position-based ownership fallback.
    // With CAP2_PANES the app then appends [2B block_len][pane block]: the
    // pane's tab id, place and name (see PANE_BLOCK_MIN). Absent means
    // unchanged; ignored from remotes; relayed to remotes byte for byte.
    // After the pane block, and only after one, the app may append [3B frame
    // RGB]: the frame's colour as it draws it (the profile's frame tint).
    // Absent means unchanged; ignored from remotes; relayed with the rest. The
    // daemon's own META on attach carries it the same way, after the window
    // trailers and the pane block, to a client granted CAP2_FRAME_TINT.
    MSG_SESSION_META      = 0x27,  // Bidirectional: session grouping metadata
    MSG_PAIRING_CODE_REQ  = 0x28,  // Client -> daemon: request new pairing code
    MSG_PAIRING_CODE      = 0x29,  // Daemon -> client: pairing code response
    MSG_REMOTE_STATUS_REQ = 0x2A,  // Client -> daemon: request remote access status
    MSG_REMOTE_STATUS     = 0x2B,  // Daemon -> client: remote access status
    MSG_REMOTE_CLIENTS_REQ = 0x2C, // Client -> daemon: request list of connected remote clients
    MSG_REMOTE_CLIENTS    = 0x2D,  // Daemon -> client: list of connected remote clients
    MSG_DISCONNECT_CLIENT = 0x2E,  // Client -> daemon: disconnect a remote client by fd
    MSG_PAIRED_DEVICES_REQ = 0x2F, // Client -> daemon: request list of paired devices
    // Daemon -> local client: the paired devices, then how far paired_devices.dat
    // lags behind them:
    //   [2B count] count x { [2B+id][2B+name][8B paired_at][8B last_seen]
    //                        [1B connected][8B connected_since][2B attached][4B fd] }
    //   [1B PairedStoreState][2B+error][2B n] n x { [2B+id][2B+name] }
    // The n devices are revoked and refused, but the file still holds them: a
    // daemon started now would take them back. `error` is why the last save
    // failed (empty while none has). The daemon keeps saving until the file
    // catches up, and sends the list to every local client again when a save
    // of such devices fails, fails for another reason, or succeeds. Daemons
    // from before send no tail.
    MSG_PAIRED_DEVICES     = 0x30,
    MSG_REVOKE_DEVICE      = 0x31, // Client -> daemon: revoke a paired device by device_id
    // Daemon -> local clients: the pairing code was used. Empty when the device is
    // now paired; otherwise it is not, and the payload says why:
    //   [1B PairingOutcome][2B+device name][2B+error]
    MSG_PAIRING_USED       = 0x32,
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
    MSG_WINDOW_CONTROL_REQ = 0x3F, // Remote -> daemon -> Mac: request window/tab create/close

    // Atomic CREATE variant that pre-fills the session's scrollback ring with
    // restored history bytes BEFORE the PTY master fd is polled, guaranteeing
    // [restored bytes][fresh shell prompt] ordering. Used on app relaunch when
    // the daemon no longer has the previously-live session (e.g. daemon died
    // between launches) and the local client needs to push its locally-decrypted
    // scrollback into the new daemon session so remote clients can see it.
    // Payload: identical to MSG_CREATE, followed by [4B scrollback_len LE][bytes].
    // Reply: existing MSG_CREATE_OK.
    MSG_CREATE_WITH_SCROLLBACK = 0x41,

    // Mac scrollback forwarding: when a remote client attaches to a session that
    // a local Mac client also has open, the daemon asks the Mac for its larger,
    // client-side _scrollbackRing so the remote sees the same history Mac has.
    // This is purely additive — if the Mac doesn't respond within a short
    // timeout, the daemon falls back to its own ring snapshot.
    MSG_REQUEST_SCROLLBACK      = 0x42, // Daemon -> local Mac: please send your _scrollbackRing for this session
                                        //   Payload: [36B session_id]
                                        //   With CAP_RENDERED_SCROLLBACK:
                                        //     [36B session_id][1B want_rendered]
                                        //   want_rendered=PUSH_SCROLLBACK_RENDERED asks Mac to reply
                                        //   with PUSH_SCROLLBACK in rendered-cell form;
                                        //   PUSH_SCROLLBACK_LEGACY means legacy bytes.
                                        //   Older Mac builds without the cap byte still reply with bytes.
    MSG_PUSH_SCROLLBACK          = 0x43, // Local Mac -> daemon: response with bytes (may be empty)
                                        //   Legacy payload: [36B session_id][raw bytes]
                                        //   With CAP_SCROLLBACK_STATE:
                                        //     [36B session_id][1B has_state]
                                        //     [optional 12B: row,col,top,bottom,rows,cols as u16 LE]
                                        //     [raw bytes]
                                        //   With CAP_RENDERED_SCROLLBACK — Mac picks the variant by
                                        //   inspecting the remote client's caps via the daemon's
                                        //   MSG_REQUEST_SCROLLBACK trigger:
                                        //     [36B session_id][1B kind=PUSH_SCROLLBACK_RENDERED]
                                        //     [4B row_count][2B cols][rows...]    (see the wire-format constants
                                        //                                          for inner row/cell layout)
                                        //   kind=PUSH_SCROLLBACK_LEGACY means legacy bytes (no kind
                                        //   byte present at all); the kind byte only appears when
                                        //   both ends advertise CAP_RENDERED_SCROLLBACK in HELLO.

    // Mac-authoritative scrollback resync request. Sent by a remote client
    // when its delta-append epoch/sequence validation fails (gap detected,
    // epoch mismatch, missing initial snapshot, etc.). The daemon forwards it
    // to the local Mac client which replies with a SNAPSHOT push via
    // MSG_PUSH_SCROLLBACK_AUTH (same as steady-state pushes). Payload:
    // [36B session_id]. Direction: client → daemon → Mac.
    MSG_REQUEST_SNAPSHOT_RESYNC = 0x46,

    // Mac-authoritative scrollback push (Mac → daemon, fanned out as
    // MSG_PUSH_RENDERED_SCROLLBACK to all attached REMOTE clients with
    // CAP_AUTHORITATIVE_SCROLLBACK negotiated). Body:
    //   [36B session_id]
    //   [1B kind][8B epoch][8B sequence][8B applies_after_output_seq]
    //   [rest = MSG_PUSH_RENDERED_SCROLLBACK rendered cells body
    //          (same format Mac uses for initial-attach scrollback)]
    // The daemon copies the whole post-session_id blob verbatim into the
    // MSG_PUSH_RENDERED_SCROLLBACK payload it forwards to remote clients —
    // it does NOT inspect the kind/epoch/sequence fields. Older clients
    // without CAP_AUTHORITATIVE_SCROLLBACK don't see these messages.
    MSG_PUSH_SCROLLBACK_AUTH = 0x47,

    // Mac-authoritative active-screen seed (Mac → daemon, fanned out as
    // MSG_ACTIVE_SCREEN_SEED to all attached REMOTE clients with
    // CAP_AUTHORITATIVE_SCROLLBACK negotiated). Body:
    //   [36B session_id]
    //   [8B epoch][8B sequence][8B applies_after_output_seq]
    //   [2B rows][2B cols][2B cursor_row][2B cursor_col]
    //   [rows...] each: [2B cell_count][cells...]
    // Cells use the same per-cell wire encoding as MSG_PUSH_RENDERED_SCROLLBACK.
    MSG_PUSH_ACTIVE_SCREEN_SEED_AUTH = 0x48,

    // -------------------------------------------------------------------
    // App-side transcript identification (Mac-rendered-text fingerprint).
    //
    // The daemon cannot reliably identify which Claude .jsonl belongs to a
    // fresh (no --resume) claude session from the PTY byte-stream alone — a
    // fullscreen-TUI repaint mangles the on-screen text (wraps, truncation,
    // status chrome, partial frames) so daemon-side content matching fails,
    // and the start-time heuristic is ambiguous when several claudes launch
    // close together. The Mac app, however, has the CLEAN rendered conversation
    // grid. So the daemon asks the Mac (which owns the session) for a content
    // fingerprint and matches THAT against the candidate transcripts.
    //
    // MSG_REQUEST_FINGERPRINT (daemon -> LOCAL Mac client): please build a
    //   transcript fingerprint for this claude session. Sent on-demand when a
    //   remote client wants the transcript of a session that is is_claude, has
    //   no Tier-1 --resume binding, and is not yet bound. Rate-limited per
    //   session by the daemon so it is not a constant poll.
    //   Payload: [36B session_id].
    //
    // MSG_TRANSCRIPT_FINGERPRINT (Mac client -> daemon): the fingerprint. The
    //   daemon searches the candidate *.jsonl (live-cwd project dir, 24h mtime,
    //   unclaimed) for the fingerprint lines (normalized substring match) and
    //   binds the single clear winner.
    //   Payload: [36B session_id][2B fingerprint_len LE][fingerprint UTF-8].
    //   The fingerprint is several distinctive normalized conversation lines,
    //   one per '\n', each already lowercased + whitespace-collapsed by the app.
    MSG_REQUEST_FINGERPRINT    = 0x4D,
    MSG_TRANSCRIPT_FINGERPRINT = 0x4E,

    // Auto-answer AI permission prompts.
    //
    // MSG_AUTO_ANSWER_POLICY (bidirectional): the effective per-session on/off
    //   policy for auto-answering an AI coding assistant's permission prompts.
    //   The daemon stores it on the session (auto_answer_enabled) as the single
    //   source of truth; prompt detection and answer injection live in the app,
    //   not the daemon.
    //     client -> daemon (SET): sent by the LOCAL Mac client OR any
    //       authenticated REMOTE client to toggle the session's policy. On a
    //       CHANGED value the daemon stores it and pushes the same message to
    //       every OTHER connected client (below). An UNCHANGED value is a no-op
    //       — no store, no push — which terminates cross-client echo loops.
    //     daemon -> clients (PUSH): on a stored change the new value is pushed
    //       to every other connected client (the local Mac client and all
    //       authenticated remote clients), excluding the setter, so a toggle
    //       from any origin is reflected everywhere. Also pushed to a REMOTE
    //       client on attach so it opens with the session's current value.
    //   Default OFF: a fresh or remote-only/detached session (nobody pushed
    //   policy) auto-answers nothing. Gated by CAP_AUTO_ANSWER_POLICY so an
    //   older daemon never receives it.
    //   Payload: [36B session_id][1B enabled].
    MSG_AUTO_ANSWER_POLICY     = 0x4F,

    // Auto-answer trigger PHRASES (Mac -> daemon -> remote clients).
    //
    // WHY: MSG_AUTO_ANSWER_POLICY (0x4F) carries only the per-session on/off
    // boolean, so a remote client can arm auto-answer without being able to see
    // WHAT it will answer. The phrase list is authored and persisted only in the
    // Mac app (appSettings.autoAnswerPhrases; the live matcher is a process-global
    // static in AutoAnswerDetector) and the daemon has no recognizer of its own.
    // This carries that list outward so a remote can display it, and later arm a
    // SUBSET of it per session by id.
    //
    // Mac -> daemon (SET): only a LOCAL client may send. The daemon stores the RAW
    //   payload in one process-global blob -- it never parses the entries -- and
    //   re-broadcasts it byte-for-byte to every authenticated REMOTE client that
    //   negotiated CAP_AUTO_ANSWER_PHRASES, excluding the sender. Other LOCAL
    //   clients are NOT relayed to. Every list the Mac sends is relayed, changed
    //   or not. The list it sends after making a change asked for with
    //   MSG_AUTO_ANSWER_PHRASE_SET is also how the asker hears that it was made.
    // daemon -> client (PUSH/REPLAY): the stored blob is replayed to a REMOTE
    //   client right after it authenticates (BOTH auth paths) and again on attach,
    //   so a client that authenticated while no Mac was connected still gets the
    //   list. The blob is cleared when the last LOCAL client disconnects, so a
    //   remote may legitimately never receive this message -- its absence means
    //   "unknown", NOT "the list is empty". Do not render absence as "no phrases".
    //
    // list_version is monotonic and Mac-authored, so a later per-session arming
    // message can echo it back and be rejected against a stale list. Version GAPS
    // are expected: the Mac increments before its connectivity check, so a push
    // attempted while disconnected burns a number.
    //
    // It also tells the Mac's lists from the daemon's copies. The Mac puts a new
    // list_version on EVERY list it sends -- sendAutoAnswerPhrases in
    // ApplicationSettings.qml adds one before each. The count starts again when
    // the app does, so a client compares list_versions for equality, never order.
    // The daemon's copy on MSG_ATTACH is its stored blob byte for byte, so it
    // repeats the list_version of the last list the Mac sent, which the client
    // has already received. The copy right after auth is the first list a
    // connection gets and may carry a list_version the client has not seen, but
    // it comes before any MSG_TAB_RULE_LIST on the connection -- ahead of the kept
    // one in what the daemon sends after auth, and so ahead of any the Mac sends
    // later -- so no request is out yet (a remote client asks only once a
    // MSG_TAB_RULE_LIST has arrived; see CAP_TAB_KEYS). So while a request is
    // out, a list whose list_version equals that of the last list the client
    // received is the daemon's copy, never an answer, and one whose list_version
    // differs is from the Mac. See MSG_AUTO_ANSWER_PHRASE_SET.
    //
    // Gated by CAP_AUTO_ANSWER_PHRASES. The daemon's dispatch default arm replies
    // ERR_PROTOCOL_ERROR to an unknown type rather than ignoring it, so the sender
    // MUST check the negotiated bit first.
    //
    // Payload: [4B list_version LE][2B count LE]
    //          [per entry: [2B id_len LE][id UTF-8][2B text_len LE][text UTF-8][1B flags]]
    //   flags bit0 = default_enabled -- the DEFAULT a NEW session starts with, not
    //   the attached session's live armed state, which is per-session.
    //   bits 1-7 reserved, MUST be 0.
    //   Ids are unique within a list: the Mac leaves out any phrase whose id an
    //   earlier one has -- the first wins -- as it does for the rows of
    //   MSG_TAB_RULE_LIST. The daemon does not check this, since it never parses
    //   the entries.
    //
    // The receiver MUST clamp `count` against MAX_AUTO_ANSWER_PHRASES before
    // reserving, and MUST bounds-check every string length before indexing.
    MSG_AUTO_ANSWER_PHRASES    = 0x51,

    // Per-session ARMED SUBSET of the phrase list (bidirectional).
    //
    // WHY: MSG_AUTO_ANSWER_PHRASES (0x51) carries WHICH phrases exist; this
    // carries which of them a GIVEN session will actually answer. A remote can
    // narrow a session without touching the Mac-wide list, and the Mac's own
    // seed is echoed here so the daemon's copy is the per-session truth rather
    // than something each client has to infer.
    //
    // Any authenticated client may SET. The daemon stores the body verbatim on
    // the session, relays it to every OTHER authenticated client that negotiated
    // CAP_AUTO_ANSWER_SESSION_PHRASES -- LOCAL ones included, unlike 0x51, since
    // this value is not Mac-authored -- and replays it on attach to both client
    // types.
    //
    // Payload: [36B session_id][4B list_version LE][2B count LE]
    //          [per entry: [2B id_len LE][id UTF-8]]
    //
    // list_version echoes the MSG_AUTO_ANSWER_PHRASES version the selection was
    // made against, so a receiver can discard a selection made against a list it
    // has since replaced.
    //
    // Ids MUST be sorted ascending by raw UTF-8 bytes, deduped, and non-empty.
    // That canonical form is load-bearing: the daemon breaks echo loops by
    // byte-comparing the stored body, which is only sound if equivalent
    // selections serialise identically. It also keeps the daemon from ever
    // having to parse a phrase.
    //
    // An empty stored body means "never set", NOT "nothing armed" -- the
    // clients own that distinction.
    MSG_AUTO_ANSWER_SESSION_PHRASES = 0x52,

    // Mac -> daemon -> client: per-session RUNTIME state a client cannot infer
    // for itself. Payload: [36B session_id][1B flags].
    //
    // A remote client runs its own emulator on the MSG_OUTPUT stream, so it can
    // normally track modes by parsing them. It cannot when it ATTACHES to a
    // session that is already in that state: the enabling sequence was sent
    // before the client existed and is never replayed. That is the same reason
    // MSG_CURSOR_VISIBILITY (0x3E) exists for DECTCEM, and this message is
    // modelled on it -- the daemon holds the last value and replays it on attach.
    //
    // flags bit 0: alternate screen active (a fullscreen TUI holds the screen).
    // flags bit 1: ATTENTION -- the Mac holds an unread badge for this session
    //              (AI attention-title marker, bell, or activity while the pane
    //              was unfocused). Cleared when the Mac clears the badge,
    //              including when a remote client attaches to the session.
    // Remaining bits reserved; mouse-reporting modes are the intended next
    // occupant, since wheel forwarding has the identical attach-time problem.
    MSG_SESSION_RUNTIME_STATE = 0x53,

    // Session / window note. Bidirectional, gated on CAP_SESSION_NOTE.
    //
    //   [36B session_id][1B op][1B scope][4B expected_rev][4B request_id]
    //   [2B len][text UTF-8]
    //
    // op    : NoteOp (SET, APPEND, GET, MIGRATE, DELETE, GC, TAB_ADOPT)
    // scope : NOTE_SCOPE_SESSION | NOTE_SCOPE_WINDOW | NOTE_SCOPE_TAB (CAP2_PANES)
    // expected_rev: the revision the writer believes it is replacing.
    //   NOTE_REV_ANY skips the check. A mismatch is REFUSED and the CURRENT
    //   value is returned, because a note is a paragraph an agent can rewrite
    //   while a human is typing -- last-writer-wins here is silent data loss.
    //   Checked for SET only (APPEND is atomic daemon-side).
    //
    // request_id: echoed back in the answer. Chosen by the sender, non-zero.
    //
    //   This is what makes a reply ATTRIBUTABLE, and it is not optional
    //   bookkeeping. Without it a client cannot tell its own acknowledgement
    //   from a GET answer or from another client's push, so it has to guess with
    //   timers -- and every one of those guesses is a way to lose the user's
    //   text: report a successful save as failed, retire a lineage that never
    //   moved, or leave a draft outstanding forever.
    //
    // The daemon answers every request with MSG_SESSION_NOTE_STATE, and pushes
    // the same message unsolicited to other capable clients on a change.
    MSG_SESSION_NOTE       = 0x55,

    //   [36B session_id][1B scope][1B status][4B revision][4B request_id]
    //   [2B len][text UTF-8]
    // status: see NoteStatus.
    // request_id: the one from the request being answered, or 0 for an
    //   UNSOLICITED push (another client's change). A client must ignore the
    //   request_id of a push -- 0 never matches an outstanding request.
    // On CONFLICT the payload carries the CURRENT text and revision, so the
    // caller can merge without a second round trip.
    MSG_SESSION_NOTE_STATE = 0x56,

    // Note preferences shared by every client, bidirectional, gated on
    // CAP_NOTE_PREFS.
    //   [1B flags]  bit 0 = ask before closing a tab, pane or window with a note
    //               other bits: sent as 0, ignored on receipt
    // The Mac is authoritative: it sends its value on every connect. Remote access
    // only runs while the Mac app does, so a remote never has the only copy. The
    // daemon keeps the last value, gives it to each remote as it authenticates,
    // and forwards every change to all OTHER capable clients. A receiver applies
    // the value without sending it back.
    MSG_NOTE_PREFS         = 0x58,

    // Open a tab and run something in it. Helper -> daemon -> Mac, with the
    // answer coming back the same way as MSG_TAB_OPEN_RESP. Gated on
    // CAP_TAB_CONTROL: the daemon refuses the request unless the connected Mac
    // advertised it, rather than starting something whose result it cannot
    // report.
    //
    //   [4B request_id][36B origin_session][2B cwd_len][cwd]
    //   [2B command_len][command][2B title_len][title]
    //
    // origin_session says WHERE: the tab whose window the new tab opens in
    //   (NOTE_SESSION_THIS_TAB for the asker's own). It does not say WHO. The new
    //   tab's opener is always the tab the helper runs in, from the process
    //   tree, so it cannot be claimed; a helper outside every tab opens a tab
    //   that has no opener. A tab opened this way can open tabs in its turn, and
    //   is then their opener. The new tab starts out handed over to its opener,
    //   with no opener before it (see MSG_TAB_HANDOVER_REQ); one with no opener
    //   is handed over to nobody.
    // request_id: chosen by the sender, non-zero, echoed in the answer.
    //   The daemon does not pass the sender's id on. It puts its OWN id on the
    //   message it gives the Mac and translates back when the answer arrives,
    //   because helpers pick their ids independently and two of them would
    //   otherwise collide in one pending table.
    //
    // origin_session: the tab that is asking, so the new tab opens in the same
    //   window. NOTE_SESSION_THIS_TAB (36 NUL bytes) asks the daemon to work
    //   that out from the process tree, exactly as a note does, and the daemon
    //   replaces the sentinel with the id it resolved -- the Mac only ever sees
    //   a real session id.
    //
    // cwd: working directory for the new tab. Empty means the app's default,
    //   which is what a tab opened by hand gets.
    //
    // command: what to run in it, such as "claude --resume <uuid>". Empty opens
    //   a plain shell. The Mac runs it through the person's login shell
    //   ($SHELL -i -l -c), exactly as if it had been typed into a new tab, so
    //   it sees their PATH and shell syntax works; when it exits the tab stays
    //   open at a shell prompt, the same session throughout.
    //
    // title: the tab's name in the tab bar, so a row of tabs an AI opened can
    //   be told apart -- "Codex", "Gemini", a ticket id. Empty leaves the tab
    //   to name itself from what runs in it, as a tab opened by hand does.
    //
    // cwd is at most TAB_OPEN_MAX_FOLDER bytes, command TAB_OPEN_MAX_COMMAND and
    // title TAB_OPEN_MAX_TITLE; a title may not contain control characters.
    MSG_TAB_OPEN_REQ       = 0x59,

    //   [4B request_id][1B status][36B session_id]
    // status: see TabOpenStatus. session_id names the new tab when the status is
    // TAB_OPEN_OK, and is 36 NUL bytes otherwise.
    // With CAP2_PANES: then [36B tab_id], the new tab's id (NULs when unknown).
    // An app appends it only when the daemon granted CAP2_PANES (an older daemon
    // drops any other length), and the daemon passes it on only to a helper that
    // negotiated CAP2_PANES.
    //
    // The Mac answers when the session has been ALLOCATED, not when the command
    // has run: those are different milestones, and the id is the thing the
    // caller needs in order to write the new tab's note or address it later.
    //
    // TAB_OPEN_UNKNOWN is the daemon's own answer when the Mac stays silent for
    // TAB_OPEN_TIMEOUT_MS. It means the outcome is unknown, NOT that nothing
    // happened: the request may be queued behind work the app is doing, and a
    // caller that treats it as "no" and asks again ends up with two tabs.
    MSG_TAB_OPEN_RESP      = 0x5A,

    // Read what a tab shows. Helper -> daemon -> Mac, answered the same way as
    // MSG_TAB_READ_RESP. Gated on CAP_TAB_READ. Only the Mac has the rendered
    // screen -- the daemon holds raw bytes, and a full-screen AI tool redraws
    // them past recognising -- so the Mac's terminal for that session renders
    // the text.
    //
    //   [4B request_id][36B session_id][2B history_lines]
    //
    // request_id: as for MSG_TAB_OPEN_REQ, including the daemon putting its own
    //   id on the copy it forwards.
    // session_id: the tab to read. NOTE_SESSION_THIS_TAB means the tab the helper
    //   runs in, resolved from the process tree.
    // history_lines: how many lines of scrollback above the screen to include,
    //   at most TAB_READ_MAX_HISTORY; 0 for the screen alone.
    MSG_TAB_READ_REQ       = 0x5B,

    //   [4B request_id][1B status][2B screen_start][2B cursor_row]
    //   [2B cursor_col][4B text_len][text UTF-8]
    // status: see TabReadStatus. The other fields are meaningful for
    //   TAB_READ_OK, TAB_READ_ACKNOWLEDGED and TAB_READ_QUESTION only, and zero
    //   otherwise.
    // text: the history lines, then the visible screen, one row per line with
    //   trailing blanks removed, joined by "\n". At most TAB_READ_MAX_TEXT bytes;
    //   when more would not fit, the OLDEST history lines are left out, never the
    //   screen.
    // screen_start: how many lines of text come before the visible screen.
    // cursor_row / cursor_col: the cursor on the visible screen, 0-based, or
    //   TAB_READ_NO_CURSOR when the terminal has none to report.
    MSG_TAB_READ_RESP      = 0x5C,

    // What the person allows AI tools to do in other tabs. Mac -> daemon,
    // gated on CAP_TAB_KEYS; the Mac is authoritative and sends it on every
    // connect and every change, the daemon keeps the last value. Each value the
    // Mac sends is passed on to every authenticated remote client that negotiated
    // CAP_TAB_KEYS -- every time, since it is also the answer to MSG_TAB_PREF_SET
    // -- and the kept value, once the Mac has sent one since the daemon started, is
    // sent to such a client right after it authenticates. Until then a remote
    // client hears nothing. A remote client's own MSG_TAB_PREFS is ignored; it
    // asks with MSG_TAB_PREF_SET.
    //   [1B flags]  TAB_PREF_AI_MAY_TYPE: an AI may answer questions in other
    //               tabs (MSG_TAB_KEYS).
    //               TAB_PREF_NUDGE: the daemon may tell a tab's AI that a message
    //               is waiting, by typing one fixed line into it (see
    //               MSG_TAB_POST), or through Claude Code's hooks (MSG_TAB_HOOK).
    //               TAB_PREF_AUTO_ANSWER: the daemon answers a listed question
    //               (MSG_TAB_RULES) by itself, in tabs an AI tool opened; only
    //               together with TAB_PREF_AI_MAY_TYPE.
    //               TAB_PREF_AI_MAY_SEND: an AI may type an instruction into
    //               another tab's AI (MSG_TAB_SEND).
    //               TAB_PREF_AI_MAY_CLOSE: an AI may close tabs (MSG_TAB_CLOSE_REQ).
    //               TAB_PREF_AI_MAY_CLOSE_ANY: not only its own; only together
    //               with TAB_PREF_AI_MAY_CLOSE.
    //               TAB_PREF_OUTSIDE_TOOLS: helpers outside every CRT Plus tab
    //               may use the helper socket.
    //               TAB_PREF_AI_PROFILES: an AI may change profiles and how
    //               panes look (MSG_PROFILE_REQ).
    //   [2B quiet_secs] only from an app granted CAP2_QUIET_NOTICE, and then
    //               always: how long a tab or pane an AI tool gave work to stays
    //               quiet before that tool is told, in seconds, 0 for never, at
    //               most TAB_QUIET_NOTICE_MAX_SECS. Without it the daemon waits
    //               TAB_QUIET_NOTICE_DEFAULT_SECS. A remote client is passed the
    //               flags alone.
    MSG_TAB_PREFS          = 0x5F,

    // The questions an AI tool may answer in another tab, and with what: the
    // person's list in Settings > AI, rows they have ticked only. Mac -> daemon,
    // gated on CAP_TAB_RULES; the Mac is authoritative and sends it on every
    // connect and every change, the daemon keeps the last list.
    // Daemon -> remote client, to show: passed on byte for byte to each
    // authenticated remote client that negotiated CAP_TAB_RULES whenever the list
    // changes, and sent to such a client right after it authenticates once the Mac
    // has sent one since the daemon started. The list is edited on the Mac only; a
    // remote client's MSG_TAB_RULES is ignored. The whole list, unticked rows and
    // each row's id too, goes to remote clients as MSG_TAB_RULE_LIST.
    //
    //   [2B count] count x { [2B len][question][2B len][answer][1B flags] }
    //
    // At most TAB_RULES_MAX rows of TAB_RULE_TEXT_MAX bytes a field, neither
    // field empty, no control characters. TAB_RULE_NOT_MCP: see below.
    // TAB_RULE_SET_APART says this row's
    // question may sit one paragraph over the list, with a paragraph of the
    // CLI's between; see prompt_block.h for why it is a row's own say. Bits 4-6
    // of flags (TAB_RULE_AI_MASK) name the AI the row is for: the daemon matches
    // a row only in a tab whose foreground program is that AI, and a TAB_AI_ANY
    // row in every tab. A row allows ONE answer to a question:
    // `question` is a phrase the question on screen contains, `answer` the
    // option as its label starts. The helper matches first (prompt_block.h) to
    // pick its keys, and the daemon matches again for each MSG_TAB_KEYS against
    // the app's current screen and refuses what the list does not allow (see
    // MSG_TAB_KEYS).
    //
    // With TAB_PREF_AUTO_ANSWER the daemon uses the list itself: in a tab an AI
    // tool opened (one with an opener, see MSG_TAB_OPEN_REQ), once the tab's
    // output has gone quiet it looks at the screen through the app, and if a
    // question there fits a row -- the FIRST row in the person's order that
    // does -- it chooses that option the way the helper does: one arrow key at a
    // time, looking after each to see the pointer move as expected, which a list
    // merely printed cannot do, then Enter. It keeps out while the person is
    // typing in that tab, and never looks at a tab a person opened.
    MSG_TAB_RULES          = 0x64,

    // Ask the Mac to turn one of the switches in MSG_TAB_PREFS on or off, from a
    // paired device. Remote client -> daemon -> Mac, gated on CAP_TAB_KEYS.
    //   remote client -> daemon:  [1B pref][1B on]
    //   daemon -> Mac:            [1B pref][1B on][2B len][device name UTF-8]
    // pref is exactly one TAB_PREF_* bit, on is 0x00 or 0x01; anything else is
    // refused as malformed. The daemon never applies it -- the switches are the
    // Mac's to keep -- and hands it to the Mac with the device's name, the one it
    // was paired under (possibly empty). The Mac applies it under the same rules
    // as its own Settings (TAB_PREF_AUTO_ANSWER moves only while
    // TAB_PREF_AI_MAY_TYPE is on, TAB_PREF_AI_MAY_CLOSE_ANY only while
    // TAB_PREF_AI_MAY_CLOSE is on), saves it, and answers by sending MSG_TAB_PREFS
    // even when nothing changed; that reaches the asker with every other remote
    // client. With no Mac connected the daemon sends the asker the value it keeps,
    // at once; if the Mac has not sent one since the daemon started, nothing comes
    // back, which a remote client that asks only once it has a value to show never
    // meets. An answer can still fail to come -- the Mac can take the request and
    // leave before it answers -- so a remote client keeps its own timeout for
    // every request.
    MSG_TAB_PREF_SET       = 0x71,

    // The person's whole list of questions an AI tool may answer, as Settings > AI
    // on the Mac shows it: every row, ticked or not, with its id. For paired
    // devices to show, and to name a row by in MSG_TAB_RULE_SET. Mac -> daemon ->
    // remote client, gated on CAP_TAB_RULES. MSG_TAB_RULES, the ticked rows the
    // daemon goes by, is sent beside it as before and does not change.
    //
    //   [2B count] count x { [2B len][id][2B len][question][2B len][answer][1B flags] }
    //
    // Rows in the Mac's order.
    //   id        the row's id in the Mac's settings: a built-in row's name
    //             ("claude.proceed"), or "user." and the time in milliseconds at
    //             which the person added the row. 1..TAB_RULE_ID_MAX bytes of
    //             UTF-8, and no two rows share one.
    //   question  as MSG_TAB_RULES carries it, cleaned the same way:
    //             1..TAB_RULE_TEXT_MAX bytes of UTF-8.
    //   answer    the same.
    //   flags     TAB_RULE_SET_APART, as in MSG_TAB_RULES. TAB_RULE_ENABLED: the
    //             row is ticked. Bits 4-6 (TAB_RULE_AI_MASK): the AI the row is
    //             for, TAB_AI_ANY or one TAB_AI_*. Other bits: sent as 0, ignored.
    // Every field is well-formed UTF-8 -- no stray or missing continuation byte,
    // overlong form, surrogate, or code point past U+10FFFF -- and holds no control
    // byte (below 0x20, or 0x7F). At most TAB_RULE_LIST_MAX rows. As for
    // MSG_TAB_RULES, the Mac leaves out a row it cannot send so rather than cut it
    // short -- one still being written, with a field empty, say -- and it leaves
    // out a row whose id an earlier row has, and every row past the first
    // TAB_RULE_LIST_MAX.
    //
    // The Mac sends it on every connect and every change of the list, and as its
    // answer to MSG_TAB_RULE_SET; a remote client's is ignored, and a helper's
    // refused (ERR_PERMISSION_DENIED). The daemon checks it whole, like
    // MSG_TAB_RULES and against every limit above, UTF-8 included: a malformed list
    // is logged and dropped, never MSG_ERROR to the app, and the last good one
    // stays. It keeps that one, also after the Mac leaves, and passes each good
    // list on byte for byte to every authenticated remote client that negotiated
    // CAP_TAB_RULES -- every time, changed or not, since it is also the answer to
    // MSG_TAB_RULE_SET. The kept list, once the Mac has sent one since the daemon
    // started, is sent to such a client right after it authenticates, before any
    // request of its own can be out; until then a remote client hears nothing. The
    // daemon sends it at no other time, but to answer MSG_TAB_RULE_SET when there
    // is no Mac to ask. A remote client reads a list all or nothing, under the
    // limits above, and keeps the one it had when a list breaks them.
    //
    // Its arrival on a connection is also what lets a remote client send
    // MSG_TAB_RULE_SET and MSG_AUTO_ANSWER_PHRASE_SET, which came with it (see
    // CAP_TAB_KEYS). The daemon sends the kept list after sign-in only if the Mac
    // has sent one since the daemon started, and the Mac sends one on every
    // connect, so until a Mac has connected since the daemon started none arrives
    // and a remote client offers no switch for either list -- rightly, with no
    // Mac to make a change.
    MSG_TAB_RULE_LIST      = 0x72,

    // Ask the Mac to tick or untick one row of MSG_TAB_RULE_LIST, from a paired
    // device. Remote client -> daemon -> Mac, gated on CAP_TAB_RULES.
    //   remote client -> daemon:  [2B len][id][1B on]
    //   daemon -> Mac:            [2B len][id][1B on][2B len][device name UTF-8]
    // id names the row as MSG_TAB_RULE_LIST does: 1..TAB_RULE_ID_MAX bytes of
    // well-formed UTF-8, no control byte. on is 0x01 to tick it, 0x00 to untick
    // it. Anything else, bytes left over included, is refused as malformed
    // (ERR_PROTOCOL_ERROR). Only a remote client asks: a helper is refused
    // (ERR_PERMISSION_DENIED), and the app's own, or one from a remote client
    // without CAP_TAB_RULES, is ignored. The daemon never applies or keeps it --
    // the list is the Mac's to keep -- and hands it to the Mac with the device's
    // name, the one it was paired under (possibly empty). The Mac ticks or unticks
    // the row with that id exactly as the row's checkbox in its Settings does --
    // the same setting, saved the same way, MSG_TAB_RULES sent as for any change --
    // and answers by sending MSG_TAB_RULE_LIST even when nothing changed or no row
    // has that id; that reaches the asker with every other remote client.
    //
    // The answer names no request: it is the list as it now stands, like every
    // other copy the Mac sends, so a remote client that keeps one request out at a
    // time can take the next list as its answer. The daemon sends its own copy only
    // right after sign-in and as the answer below, never on attach. A list the Mac
    // sent for a change made on the Mac itself can still come first and not show
    // the request; a later list that shows it settles it. With no Mac connected, or
    // one without CAP_TAB_RULES, the daemon sends the asker the list it keeps, at
    // once; if the Mac has not sent one since the daemon started, nothing comes
    // back, which a remote client never meets: it asks only once a
    // MSG_TAB_RULE_LIST has arrived, and the daemon keeps every list it passes on.
    // An answer can still fail to come -- the Mac can take the request and leave
    // before it answers -- so a remote client keeps its own timeout, as for
    // MSG_TAB_PREF_SET. A remote client sends it only once a MSG_TAB_RULE_LIST has
    // arrived on the connection, and only with CAP_TAB_RULES; see CAP_TAB_KEYS.
    MSG_TAB_RULE_SET       = 0x73,

    // Ask the Mac to turn one trigger phrase's default on or off, from a paired
    // device: that phrase's default_enabled in MSG_AUTO_ANSWER_PHRASES, which a NEW
    // tab starts with and the phrase's checkbox in the Mac's Settings sets. As with
    // that checkbox, the tabs already open are armed again from the new defaults,
    // all but those whose phrases were chosen for that tab alone
    // (MSG_AUTO_ANSWER_SESSION_PHRASES). Remote client -> daemon -> Mac, gated on
    // CAP_AUTO_ANSWER_PHRASES.
    //   remote client -> daemon:  [2B len][id][1B on]
    //   daemon -> Mac:            [2B len][id][1B on][2B len][device name UTF-8]
    // The same shape, checks and refusals as MSG_TAB_RULE_SET, with id naming a
    // phrase as MSG_AUTO_ANSWER_PHRASES does. Ids are unique in that list: the Mac
    // leaves out any phrase whose id an earlier one has, the first winning. That
    // message bounds no id, but the Mac's are short -- a built-in phrase's name
    // ("proceed"), or "user." and a time in milliseconds -- and one that is not
    // 1..TAB_RULE_ID_MAX bytes of well-formed UTF-8 free of control bytes cannot be
    // named here: a remote client offers no switch for it.
    //
    // Only a real change is answered, unlike MSG_TAB_RULE_SET. When a phrase has
    // that id and its default is not already that way, the Mac sets it exactly as
    // the phrase's checkbox does, saves it, and sends MSG_AUTO_ANSWER_PHRASES with a
    // new list_version, as after any change to the list; the daemon passes it on to
    // every remote client that shows the list, so it reaches the asker with the
    // others, and names no request. A request that changes nothing -- no phrase has
    // that id, or its default is already that way -- gets no list back, and
    // list_version does not move.
    //
    // Not every MSG_AUTO_ANSWER_PHRASES is from the Mac: the daemon also sends its
    // stored copy of the last one on MSG_ATTACH, so while a request is out the next
    // list can be that copy, the list from before the request, with the Mac's
    // answer still to come. It is never an answer, and list_version tells it apart
    // (see MSG_AUTO_ANSWER_PHRASES): the copy on MSG_ATTACH repeats the
    // list_version of the last list the client received, while every list the Mac
    // sends carries a new one. The copy right after sign-in may not repeat it, but
    // it comes before any MSG_TAB_RULE_LIST on the connection, so no request is out
    // yet. A remote client compares list_versions for equality, never order (the
    // Mac's count starts again with the app), and takes as the answer to its
    // request the first list whose list_version differs from that of the last list
    // it received; it applies every list either way. As for MSG_TAB_RULE_SET, a
    // list the Mac sent for another reason (a change made on the Mac, a remote
    // client connecting) can still come first and not show the request; a later
    // list that shows it settles it.
    //
    // Nothing comes back, and a remote client's own timeout ends the request, as
    // for MSG_TAB_PREF_SET, when:
    //   - the request changed nothing (above);
    //   - no Mac is connected, or one without CAP_AUTO_ANSWER_PHRASES. The daemon
    //     does not answer for the Mac: the list it keeps, if any, would only
    //     repeat the list_version the asker has, and it keeps none once the Mac
    //     has gone, since it drops the list when the last local client leaves;
    //   - the Mac takes the request and leaves before it answers.
    // A remote client sends it only once a MSG_TAB_RULE_LIST has arrived on the
    // connection -- so it needs CAP_TAB_RULES negotiated too, since only that
    // brings one -- and only with CAP_AUTO_ANSWER_PHRASES; see CAP_TAB_KEYS.
    MSG_AUTO_ANSWER_PHRASE_SET = 0x74,
    // daemon -> Mac and every authenticated remote client: one ask to show.
    //   [4B ask_id][4B seconds_left][36B asker session][36B target session]
    //   [2B len][asker title][2B len][asker AI][2B len][target title]
    //   [2B len][target command][2B len][target folder][2B len][reason]
    // asker AI: the display name of the AI CLI in the asker's tab ("Claude Code")
    // or its program name. target command: the target's foreground program with
    // its arguments, joined by spaces ("ssh alex@server"). Every text is UTF-8
    // with its control bytes removed, and bounded: titles 128 bytes, the folder
    // 1024, the others TAB_HANDOVER_TEXT_MAX. Draw them as plain text: they are
    // the tabs' and the
    // asking AI's words. A remote client that signs in while an ask waits gets it
    // right after sign-in, with the seconds left then.
    MSG_TAB_HANDOVER_ASK   = 0x77,
    // Mac or remote client -> daemon: [4B ask_id][1B allow: 0 deny, 1 allow]
    // The first answer to an ask decides; a later one, or one naming an ask that
    // has ended, is ignored without a reply. From any other client: refused.
    MSG_TAB_HANDOVER_ANSWER = 0x78,
    // daemon -> Mac and every authenticated remote client: [4B ask_id][1B outcome]
    // (TabHandoverOutcome). Every ask ends with one, so every dialog showing it
    // closes, whoever answered.
    MSG_TAB_HANDOVER_DONE  = 0x79,
    // daemon -> Mac and every authenticated remote client: every tab handed over
    // now, the whole list each time it changes, to the Mac when it connects and
    // to a remote client right after sign-in:
    //   [2B count] count x { [36B target session][36B owner session][2B len][owner title] }
    // count 0: none.
    MSG_TAB_HANDOVER_STATE = 0x7A,
    // Mac or remote client -> daemon: [36B target session]. Take a handed-over tab
    // back: its opener becomes the one it had before the handover, when that tab
    // still exists, and none otherwise. A tab handed over as it opened keeps its
    // opener and stays a tab that one opened: only the shell commands, programs
    // and keys go. Not handed over: ignored. Answered by the next
    // MSG_TAB_HANDOVER_STATE.
    MSG_TAB_HANDOVER_REVOKE = 0x7B,

    // Read a tab and acknowledge its attention badge: MSG_TAB_READ_REQ's layout and
    // its answer (MSG_TAB_READ_RESP), for a helper whose tab owns that tab -- the
    // target's opened_by names it, as opening it or a handover sets. The daemon
    // refuses anyone else (TAB_READ_NOT_OWNER) and passes the request on to the
    // app that publishes attention. The app reads the screen as for
    // MSG_TAB_READ_REQ and, unless a question is on it, clears the tab's badge
    // exactly as looking at the tab does, before it answers. Gated on CAP_TAB_READ;
    // an app from before it ignores the type, and the helper hears TAB_READ_UNKNOWN.
    //   [4B request_id][36B session_id][2B history_lines]
    MSG_TAB_READ_ACK_REQ   = 0x83,

    // Split a pane and run something in the new one. Helper -> daemon -> app,
    // answered with MSG_PANE_OPEN_RESP the same way; gated on CAP2_PANES (the
    // daemon answers TAB_OPEN_NO_APP when the app did not negotiate it).
    //   [4B request_id][36B pane][1B direction][2B cwd_len][cwd]
    //   [2B command_len][command][2B name_len][name]
    // pane: the pane to split beside (NOTE_SESSION_THIS_TAB from a helper: its
    // own). direction: PANE_SPLIT_*. cwd and command as MSG_TAB_OPEN_REQ, with its
    // limits. name: the new pane's name, at most TAB_OPEN_MAX_TITLE bytes and no
    // control characters; empty means automatic. Everything else is
    // MSG_TAB_OPEN_REQ's: the request id the daemon puts on it, the opener taken
    // from the process tree and the handover to it, the rate limit and
    // TAB_OPEN_TIMEOUT_MS. The app splits without moving focus to the new pane.
    // To an app that negotiated CAP2_APP_TAB_CHECK the daemon appends
    // [36B tab_id] after the name: see CAP2_APP_TAB_CHECK.
    MSG_PANE_OPEN_REQ      = 0x84,

    //   [4B request_id][1B status][36B session_id][36B tab_id]
    // status: see TabOpenStatus. session_id names the new pane and tab_id its
    // tab when the status is TAB_OPEN_OK; both are NULs otherwise.
    MSG_PANE_OPEN_RESP     = 0x85,

    // A WINDOW_CONTROL_CLOSE_TAB or CLOSE_PANE the app did not carry out. App ->
    // daemon, from an app that negotiated CAP2_CONTROL_ORIGIN, for a close the
    // daemon sent it on a helper's behalf (WINDOW_CONTROL_FROM_HELPER).
    //   [1B action][36B session_id][1B reason]
    // action and session_id: the refused close's. reason: WINDOW_CONTROL_REFUSED_*.
    // The daemon answers each helper waiting on that close at once:
    // TAB_CLOSE_LAST_WINDOW for WINDOW_CONTROL_REFUSED_LAST_WINDOW,
    // TAB_CLOSE_TAB_CHANGED for WINDOW_CONTROL_REFUSED_TAB_CHANGED from an app
    // that negotiated CAP2_APP_TAB_CHECK (TAB_CLOSE_UNKNOWN to a helper without
    // CAP2_TAB_TARGET), and TAB_CLOSE_UNKNOWN for any other reason. Without it the
    // helper hears TAB_CLOSE_UNKNOWN after TAB_CLOSE_TIMEOUT_MS. Refused from any
    // other client.
    MSG_WINDOW_CONTROL_REFUSED = 0x86,

    // Swap two panes of a tab, turn the split a pane is in, or move a divider.
    // Helper -> daemon -> app, answered with MSG_PANE_ARRANGE_RESP the same way;
    // only from a helper granted CAP2_PANE_ARRANGE, and SIZE only from one granted
    // CAP2_PANE_SIZE too (anyone else: ERR_PERMISSION_DENIED, the app's own
    // ignored), and passed on only to an app granted the same (otherwise the
    // helper hears PANE_ARRANGE_NO_APP). From the helper, PANE_ARRANGE_REQ_LEN bytes:
    //   [4B request_id][1B op][36B pane][36B other_pane][36B tab_id][1B target]
    // op: PANE_ARRANGE_*. pane: SWAP's first pane; ROTATE's pane, whose parent
    // split turns, as the person's focused pane; SIZE's pane, whose side of a
    // split is sized. other_pane: SWAP's second pane, never `pane`; NULs for
    // ROTATE; for SIZE [1B percent, 5..95][1B PANE_SIZE_AXIS_*][34 NULs]: the
    // split is the pane's parent split for AXIS_OWN, else the nearest split above
    // the pane that lays its two sides out along that axis, and the side holding
    // the pane gets `percent` % of it. tab_id and target: the helper's target
    // (CAP2_TAB_TARGET), which this message always ends with, TAB_TARGET_PANE:
    // every pane named must be in that tab, checked when the daemon takes the
    // request, which is when it passes it on. Each pane named must also be the
    // helper's own, or one it opened or that was handed over to it (its opener as
    // it stands now), else PANE_ARRANGE_NOT_YOURS. A request id of 0, another
    // size, another op or target, a pane that is no UUID, or other_pane wrong for
    // the op (a SIZE percent or axis out of range included): ERR_PROTOCOL_ERROR.
    // To the app, PANE_ARRANGE_APP_LEN bytes, under the daemon's own request id:
    //   [4B request_id][1B op][36B pane][36B other_pane][36B tab_id]
    // tab_id: the tab the daemon has for `pane` from the app's pane blocks (the
    // helper's tab id, just checked), or NULs when it has none. The app checks it
    // as CAP2_APP_TAB_CHECK's tab id, with every pane named, when it carries the
    // request out, then sends the METAs of every pane of the tab, then answers.
    // Shells, sessions, names, notes, ownership and badges stay with their panes.
    MSG_PANE_ARRANGE_REQ   = 0x89,

    //   [4B request_id][1B status]
    // status: PaneArrangeStatus; from the app only those it sends.
    MSG_PANE_ARRANGE_RESP  = 0x8A,

    // Profiles and how panes look, on a helper's behalf. Helper -> daemon -> app,
    // answered with MSG_PROFILE_RESP the same way; only from a helper granted
    // CAP2_PROFILES (anyone else: ERR_PERMISSION_DENIED, the app's own ignored), and
    // passed on only to an app granted it (otherwise the helper hears
    // PROFILE_NO_APP). From the helper, at most PROFILE_REQ_MAX bytes:
    //   [4B request_id][1B op][1B scope][36B tab_id][36B pane]
    //   [2B len][name][2B len][other][2B len][settings]
    // op: PROFILE_OP_*. scope: PROFILE_SCOPE_*, NONE for an op without a target.
    // tab_id: the target tab as TAB_LIST showed it (the tab id in the row's pane
    // block, or the session's own id for a row without one), NULs without a target.
    // pane: a pane of that tab, or NULs: for APPEARANCE the tab's focused pane, and
    // for scope TAB or WINDOW the target is the whole tab or window anyway.
    // name: the profile (READ, APPLY, UPDATE, RENAME's old name, DELETE,
    // SET_DEFAULT) or the new profile's name (CREATE); empty for LIST, APPEARANCE
    // and SET. other: RENAME's new name; for CREATE the profile copied, empty for a
    // copy of the target's look or, without a target, of the default profile; empty
    // for every other op. settings: a JSON object of appearance keys for SET and
    // UPDATE (not empty) and CREATE (may be empty); empty for every other op. Names
    // are 1..PROFILE_NAME_MAX_BYTES bytes of UTF-8 without control bytes; settings
    // at most PROFILE_SETTINGS_MAX bytes.
    //
    // Which ops take which target: LIST, READ, UPDATE, RENAME, DELETE and
    // SET_DEFAULT none. APPEARANCE: scope PANE with a pane, or TAB without one.
    // APPLY and SET: scope PANE with a pane, or TAB or WINDOW. CREATE: scope NONE
    // (copying a profile, or the default profile), or PANE or TAB as APPEARANCE
    // (copying that look; then other is empty). Anything else -- request id 0, an
    // op or scope out of range, a field the op does not take, a missing name, a name
    // or settings over its limit, a name with a control byte, a tab_id or pane that
    // is no UUID -- is ERR_PROTOCOL_ERROR.
    //
    // Every op but LIST, READ and APPEARANCE changes something and needs
    // TAB_PREF_AI_PROFILES, the person's switch in Settings > AI; without it the
    // daemon answers PROFILE_NOT_ALLOWED and asks the app nothing. A target is
    // checked as MSG_PANE_ARRANGE_REQ checks its panes, when the daemon takes the
    // request: a pane named must exist (else PROFILE_NO_SESSION) and be in that tab
    // (else PROFILE_TAB_CHANGED), and every pane the op reaches must be the
    // helper's own, one it opened or one handed over to it (else
    // PROFILE_NOT_YOURS): the pane for scope PANE, every pane of the tab for TAB
    // (and for APPEARANCE without a pane), every pane of every tab of that tab's
    // window for WINDOW. Ops that change something share a rate limit
    // (PROFILE_BUSY).
    //
    // To the app, under the daemon's own request id:
    //   [4B request_id][1B op][1B scope][36B tab_id][36B pane]
    //   [2B count][count x 36B session id][2B len][name][2B len][other][2B len][settings]
    // tab_id, pane and the three fields once, as the helper sent them; the session
    // ids: every pane the daemon checked for this request (none without a
    // target), at most PROFILE_PANES_MAX. The app carries the op out only while
    // the panes its target reaches are exactly those -- else PROFILE_TAB_CHANGED
    // and nothing changes -- checks names, keys and values, and answers.
    MSG_PROFILE_REQ        = 0x8D,

    //   [4B request_id][1B status][2B len][text UTF-8, at most PROFILE_TEXT_MAX]
    // status: ProfileStatus; from the app only those it sends. text: the app's
    // answer for the AI to read -- for an OK LIST, READ or APPEARANCE a JSON
    // document, otherwise a sentence; for PROFILE_REFUSED why, naming the key or
    // the name refused. The daemon's own statuses carry no text.
    MSG_PROFILE_RESP       = 0x8E,
    // daemon -> Mac and every authenticated remote client:
    //   [4B group_id][1B count][count x 4B ask_id]
    // count: 2..TAB_HANDOVER_GROUP_MAX. These asks come from one request: one
    // asker, one reason, one deadline; show them as one ask. Sent before the
    // MSG_TAB_HANDOVER_ASKs it names, as they are made and, listing those still
    // waiting, to a client the asks are sent to later (send_handover_news). Each
    // ask still ends on its own, with its MSG_TAB_HANDOVER_DONE. A client from
    // before this message skips it and shows the asks one by one.
    MSG_TAB_HANDOVER_GROUP      = 0x91,

    // A remote client names one pane of a split tab, or gives it back its
    // automatic name, as Rename Pane and Reset Pane Name do on the Mac. Only from
    // a remote client granted CAP2_PANE_RENAME; anyone else: ERR_PERMISSION_DENIED.
    // remote client -> daemon, and daemon -> app:
    //   [36B session_id][2B name_len][name UTF-8]
    // session_id: the pane's session. name: its new name, well-formed UTF-8
    // without a control byte; empty gives the pane its automatic name back. The
    // payload ends with the name. ERR_PROTOCOL_ERROR for one that breaks a rule,
    // ERR_SESSION_NOT_FOUND for an unknown session, ERR_NOT_AVAILABLE when no app
    // connection is attached to it. A name over PANE_NAME_MAX bytes is cut at a
    // character boundary, and the daemon passes the message, the name cut, to the
    // app connection attached to the session, and keeps nothing. Nothing answers
    // success: the app applies the name as its own dialog does -- a name only to a
    // pane of a split tab, a reset to any pane -- and sends that pane's META,
    // whose pane block carries the name to every client, as after a rename on
    // the Mac.
    MSG_PANE_RENAME             = 0x92,

    // A remote client splits one pane, the new pane to its right or below it,
    // as Split Right and Split Down do on the Mac. Only from a remote client
    // granted CAP2_PANE_SPLIT; anyone else: ERR_PERMISSION_DENIED.
    // remote client -> daemon, and daemon -> app, exactly PANE_SPLIT_LEN bytes:
    //   [36B session_id][1B direction]
    // session_id: the pane to split. direction: PANE_SPLIT_RIGHT or
    // PANE_SPLIT_DOWN, as in MSG_PANE_OPEN_REQ. ERR_PROTOCOL_ERROR for another
    // size or direction, ERR_SESSION_NOT_FOUND for an unknown session,
    // ERR_NOT_AVAILABLE when no app connection is attached to it. Otherwise the
    // daemon passes the message, as it came, to the app connection attached to
    // the session, and keeps nothing. Nothing answers success: the app splits
    // the pane as it splits one for MSG_PANE_OPEN_REQ, with no command and no
    // name, the new pane's shell starting in the split pane's folder, the focus
    // and the tab in front left where they are; the new pane's META brings it
    // into every remote client's next MSG_SESSION_LIST. The app drops a request
    // it cannot carry out (the pane gone, its window being restored, the pane
    // already being split) without a word, so a client that sees no new pane
    // in the list has its answer.
    MSG_PANE_SPLIT              = 0x93,

    // The AI session the app holds for one pane -- the one its note window
    // offers to resume -- for remote clients to show. Only from the app, a LOCAL
    // client granted CAP2_PANE_AI_RESUME; a remote client's or a helper's is
    // refused (ERR_PERMISSION_DENIED).
    // app -> daemon, and daemon -> remote client:
    //   [36B session_id][1B flags]
    //   then, with PANE_AI_PRESENT: [1B len][program][1B len][ai_id]
    //                               [2B len][folder][8B kept_since_ms]
    // session_id: the pane's session. flags: PANE_AI_PRESENT, PANE_AI_RUNNING
    // and PANE_AI_RESUMABLE, no other bit. Without PANE_AI_PRESENT the pane
    // holds no AI session any more: flags is 0 and nothing follows. program:
    // the AI's program, 1..TAB_AI_TOOL_MAX bytes of a-z, 0-9 and '-'. ai_id: the
    // AI's own id for the session, 1..TAB_AI_ID_MAX bytes of printable ASCII,
    // no space. folder: where it works, at most TAB_OPEN_MAX_FOLDER bytes of
    // UTF-8 without a control byte (below 0x20, or 0x7F), empty when not known.
    // kept_since_ms: since when the app has kept it, in Unix ms, 0 when not
    // known. The payload ends there.
    //
    // The app sends it as its record of a pane changes, and for every pane when
    // it connects. The daemon checks it whole: a malformed one, or one for a
    // session that is unknown or has ended, is logged and dropped, never
    // MSG_ERROR to the app. It keeps the last good record of each session,
    // drops it on one without PANE_AI_PRESENT, and passes a good one on, byte
    // for byte, to every authenticated remote client granted CAP2_PANE_AI_RESUME
    // -- only when it changes what the daemon keeps. Such a client is sent the
    // record of every live session right after it signs in, before its first
    // MSG_SESSION_LIST, and, when the last local client leaves, [session_id][0]
    // for every record kept, which goes with it.
    MSG_PANE_AI_SESSION         = 0x94,

    // A remote client asks the app to resume the AI session MSG_PANE_AI_SESSION
    // showed it: in the pane, in a new tab or in a new pane, as the note
    // window's Resume does. Only from a remote client granted
    // CAP2_PANE_AI_RESUME. remote client -> daemon -> app, exactly
    // PANE_AI_REQ_FIXED + len bytes:
    //   [4B request_id][36B session_id][1B choice][1B len][ai_id]
    // request_id: not 0. choice: PANE_AI_RESUME_*. ai_id: 1..TAB_AI_ID_MAX
    // bytes, the session's id as the client showed it. The daemon passes the
    // request to the app under an id of its own, and the outcome comes back as
    // MSG_REMOTE_ACTION_RESP.
    MSG_PANE_AI_RESUME          = 0x95,

    // The question the app asks about one pane when a new AI session starts
    // there while the pane's AI session works in another folder: keep the old
    // one, or take the new one -- for remote clients to show and answer. Only
    // from the app, a LOCAL client granted CAP2_PANE_AI_ASK; a remote client's
    // or a helper's is refused (ERR_PERMISSION_DENIED).
    // app -> daemon, and daemon -> remote client:
    //   [36B session_id][1B present]
    //   then, with present 1, the old session and the new, each
    //   [1B len][program][1B len][ai_id][2B len][folder]
    // present: 1, the pane asks; 0, it asks no more (answered, dropped, the pane
    // gone), and nothing follows. Each field as in MSG_PANE_AI_SESSION. The
    // payload ends with the new session's folder.
    // Checked, kept, passed on to remote clients granted CAP2_PANE_AI_ASK, sent
    // after sign-in and gone with the last local client as MSG_PANE_AI_SESSION
    // is; present 0 drops the question kept.
    MSG_PANE_AI_ASK             = 0x96,

    // A remote client answers that question. Only from a remote client granted
    // CAP2_PANE_AI_ASK. remote client -> daemon -> app, exactly
    // PANE_AI_REQ_FIXED + len bytes:
    //   [4B request_id][36B session_id][1B answer][1B len][ai_id]
    // request_id: not 0. answer: PANE_AI_ANSWER_UPDATE or PANE_AI_ANSWER_QUIT_AI.
    // ai_id: 1..TAB_AI_ID_MAX bytes, the NEW session's id as the client showed
    // it, which with session_id names the question; the first answer wins. The
    // outcome comes back as MSG_REMOTE_ACTION_RESP.
    MSG_PANE_AI_ANSWER          = 0x97,

    // The app's Recently Closed list, for remote clients to show: the tabs,
    // panes and windows the person closed and may reopen. Only from the app, a
    // LOCAL client granted CAP2_CLOSED_TABS; a remote client's or a helper's is
    // refused (ERR_PERMISSION_DENIED).
    // app -> daemon, and daemon -> remote client:
    //   [2B count] count x { [36B closed_id][1B kind][8B closed_at_ms][2B count]
    //                        [2B len][title][2B len][folder][1B len][program] }
    // count: at most CLOSED_TABS_MAX entries, newest first; 0 empties the list.
    // closed_id: the app's id for the entry, lower-case UUID text, no two
    // alike. kind: CLOSED_TAB_KIND_*. closed_at_ms: when it closed, in Unix ms.
    // The entry's count: the panes of a tab, the tabs of a window, 1 for a
    // pane. title: at most TAB_LIST_TEXT_MAX bytes, folder at most
    // TAB_OPEN_MAX_FOLDER, both UTF-8 without a control byte, either may be
    // empty. program: as in MSG_PANE_AI_SESSION, or empty. The payload ends
    // with the last entry.
    //
    // The app sends the whole list on every change and when it connects. The
    // daemon checks it whole: a malformed one is logged and dropped, never
    // MSG_ERROR to the app, and the last good one stays. It keeps that one, and
    // which app connection sent it, and passes a good one on, byte for byte, to
    // every authenticated remote client granted CAP2_CLOSED_TABS -- only when it
    // changes what the daemon keeps; an empty list keeps nothing. Such a client
    // is sent the kept list right after it signs in, after the AI sessions and
    // questions, and, when the last local client leaves, an empty one if a list
    // was kept, which goes with it.
    MSG_CLOSED_TABS             = 0x98,

    // A remote client asks the app to reopen one entry of that list. Only from
    // a remote client granted CAP2_CLOSED_TABS. remote client -> daemon -> app,
    // exactly CLOSED_TAB_REOPEN_LEN bytes:
    //   [4B request_id][36B closed_id]
    // request_id: not 0. The outcome comes back as MSG_REMOTE_ACTION_RESP.
    MSG_CLOSED_TAB_REOPEN       = 0x99,

    // The outcome of MSG_PANE_AI_RESUME, MSG_PANE_AI_ANSWER,
    // MSG_CLOSED_TAB_REOPEN, MSG_CLOSED_TAB_DELETE, MSG_REMOTE_BROWSER_REQ or
    // MSG_REMOTE_BROWSING_REQ, exactly REMOTE_ACTION_RESP_LEN bytes:
    //   [4B request_id][1B status]
    // app -> daemon, with the daemon's id; daemon -> remote client, with the
    // client's own. status: a RemoteActionStatus.
    MSG_REMOTE_ACTION_RESP      = 0x9A,

    // A remote client asks the app to remove one entry of that list for good:
    // it leaves the app's Recently Closed, and nothing can reopen it after.
    // Only from a remote client granted CAP2_CLOSED_TAB_DELETE. remote client
    // -> daemon -> app, laid out as MSG_CLOSED_TAB_REOPEN, exactly
    // CLOSED_TAB_REOPEN_LEN bytes:
    //   [4B request_id][36B closed_id]
    // request_id: not 0. Checked, limited and passed on as MSG_CLOSED_TAB_REOPEN
    // is, to the app connection that sent the list when it was granted
    // CAP2_CLOSED_TAB_DELETE; else it is answered REMOTE_ACTION_NO_APP. The
    // outcome comes back as MSG_REMOTE_ACTION_RESP: REMOTE_ACTION_OK once the
    // app has removed the entry and sent the list without it,
    // REMOTE_ACTION_GONE when no entry has that id.
    MSG_CLOSED_TAB_DELETE       = 0x9B,

    // An AI tool's action in a browser pane: a pane of the Mac app that shows a
    // web page and has no session; and, the same way, in a simulator pane
    // (BrowserAction's SIMULATOR_* actions). Helper -> daemon -> app, gated on
    // CAP2_BROWSER on both sides (the daemon answers BROWSER_NO_APP when the app
    // did not negotiate it), answered with MSG_BROWSER_RESP.
    //   [4B request_id][36B requester][36B browser_id][1B action]
    //   [4B timeout_ms][4B args_len][args]
    // request_id: not 0. requester: from a helper, NOTE_SESSION_THIS_TAB; the
    // daemon puts in its place the session the helper runs in, found from the
    // process tree as for MSG_TAB_OPEN_REQ's opener and from nothing the helper
    // says, and answers BROWSER_NO_ORIGIN for a helper outside every tab.
    // browser_id: the browser pane's id, as BROWSER_OPEN or BROWSER_LIST gave
    // it; all NULs for "the one meant": for BROWSER_OPEN and BROWSER_LIST it is
    // ignored, for any other action the app takes the browser pane the
    // requester opened last that is still open, else the only browser pane in
    // the requester's tab, else answers BROWSER_NO_PANE. action: BrowserAction,
    // not 0. The daemon passes on any other value, so that an action added
    // later needs a new app and helper but not a new daemon; an app answers
    // one it does not know BROWSER_REFUSED.
    // timeout_ms: how long the app may take, 1 to BROWSER_MAX_TIMEOUT_MS.
    // args: a JSON object, UTF-8, at most BROWSER_MAX_ARGS bytes; each
    // action's members are in BrowserAction. The daemon checks only the args'
    // size and that they are UTF-8, and not browser_id at all: args that are
    // not a JSON object, or that the action does not take, and a browser_id
    // that is neither NULs nor lower-case UUID text, the app answers
    // BROWSER_REFUSED. Anything else malformed -- the sizes, a request_id of
    // 0, a requester that is not NULs, action 0, timeout_ms or args out of
    // range -- is ERR_PROTOCOL_ERROR from the daemon. The daemon passes the
    // request on with its own request id in place of the helper's, as
    // MSG_TAB_OPEN_REQ, and answers BROWSER_TIMEOUT when the app has not
    // answered timeout_ms + BROWSER_TIMEOUT_MARGIN_MS later, or at once when
    // its connection closes first: the action may have been carried out, so
    // that is no failure. An app status the app may not give (BROWSER_NO_APP,
    // BROWSER_NO_ORIGIN, past BROWSER_REFUSED) is passed on as BROWSER_FAILED.
    // Rate limited as MSG_TAB_READ_REQ is, from a budget of its own
    // (BROWSER_REFUSED).
    //
    // Who may do what is the app's to decide, as only it knows which browser
    // panes there are and who opened them: a browser pane BROWSER_OPEN opened
    // belongs to the requester that opened it, which may use every action
    // there; any other requester, and any browser pane the person opened, is
    // answered BROWSER_NOT_HANDED_OVER. A browser pane the person hands over
    // (BROWSER_ASK) then belongs to the requester as one it opened.
    // BROWSER_TYPE, BROWSER_SELECT, BROWSER_PRESS, BROWSER_EVAL, BROWSER_DIALOG
    // and BROWSER_UPLOAD act on pages that may be signed in, so they also need
    // the switch that lets an AI type into tabs (TAB_PREF_AI_MAY_SEND; the app
    // reads its own setting), else BROWSER_NOT_ALLOWED. BROWSER_CLOSE and
    // BROWSER_ASK have rules of their own (BrowserAction).
    MSG_BROWSER_REQ             = 0x9E,
    // app -> daemon -> helper:
    //   [4B request_id][1B BrowserStatus][4B result_len][result]
    // result: a JSON object, UTF-8, at most BROWSER_MAX_RESULT bytes; with an
    // error status {"error": "<why>"} at least. The daemon checks it came from
    // the connection it sent the request to and passes it on with the helper's
    // request id.
    MSG_BROWSER_RESP            = 0x9F,

    // An AI tool's action on a tab or a pane of one: naming it, for now. Helper ->
    // daemon -> app, gated on CAP2_TAB_ACTION on both sides (the daemon answers
    // TAB_ACTION_NO_APP when the app did not negotiate it), answered with
    // MSG_TAB_ACTION_RESP. From the helper:
    //   [4B request_id][36B requester][36B target][36B tab_id][1B action]
    //   [4B timeout_ms][4B args_len][args]
    // request_id: not 0. requester: NOTE_SESSION_THIS_TAB; the daemon puts in its
    // place the session the helper runs in, found from the process tree as for
    // MSG_TAB_OPEN_REQ's opener and from nothing the helper says, or NULs for a
    // helper in no tab. target: the session of the pane acted on, as TAB_LIST
    // shows it (for an action on a whole tab, any pane of it). tab_id: that
    // pane's tab as TAB_LIST showed it (the tab id in the row's pane block, or the
    // session's own id for a row without one). action: TabAction, not 0. The
    // daemon passes on any other value, so that an action added later needs a new
    // app and helper but not a new daemon; an app answers one it does not know
    // TAB_ACTION_REFUSED. timeout_ms: how long the app may take, 1 to
    // TAB_ACTION_MAX_TIMEOUT_MS. args: a JSON object, UTF-8, at most
    // TAB_ACTION_MAX_ARGS bytes; each action's members are in TabAction. The
    // daemon checks only their size and encoding; args that are not a JSON object,
    // or that the action does not take, the app answers TAB_ACTION_REFUSED.
    // Anything else malformed -- a requester that is not NULs, a target or tab_id
    // that is no UUID -- is ERR_PROTOCOL_ERROR.
    //
    // The daemon answers by itself TAB_ACTION_NO_SESSION for a target it does not
    // hold, TAB_ACTION_TAB_CHANGED for one no longer in tab_id, TAB_ACTION_REFUSED
    // past its rate limit (TAB_READ_RATE_LIMIT per TAB_READ_WINDOW_SECS, a budget
    // of its own) and TAB_ACTION_NO_APP; each with {"error": why}. Otherwise it
    // passes the request on, under its own request id, with what only it knows:
    //   [4B request_id][36B requester or NULs][36B target][36B tab_id][1B facts]
    //   [1B action][4B timeout_ms][2B count][count x 36B pane][4B args_len][args]
    // facts: TAB_ACTION_FACT_*, whose the target is by the rule close_pane and
    // close_tab go by (MSG_TAB_CLOSE_REQ: the tabs a helper opened, those they
    // opened in turn, and every tab of a window opened from the helper's tab while
    // it remains there; a tab handed over is one it opened), with none of the
    // switches or refusals of closing. pane: every session the daemon holds in
    // tab_id, the target among them, at most TAB_ACTION_PANES_MAX: the panes
    // TAB_ACTION_FACT_OWNS_TAB was judged on. Which actions need which facts, and
    // which switches, is the app's to decide; it acts on a whole tab on the
    // strength of TAB_ACTION_FACT_OWNS_TAB only while that tab's panes are exactly
    // those, else answers TAB_ACTION_TAB_CHANGED.
    //
    // The daemon answers TAB_ACTION_UNKNOWN when the app has not answered
    // timeout_ms + TAB_ACTION_TIMEOUT_MARGIN_MS later, or at once when its
    // connection closes first: the action may have been carried out.
    MSG_TAB_ACTION_REQ          = 0xA0,
    // app -> daemon -> helper:
    //   [4B request_id][1B TabActionStatus][4B result_len][result]
    // result: a JSON object, UTF-8, at most TAB_ACTION_MAX_RESULT bytes; with an
    // error status {"error": "<why>"} at least. The daemon checks it came from the
    // connection it sent the request to and passes it on with the helper's request
    // id. A status the app may not give (TAB_ACTION_NO_APP, TAB_ACTION_UNKNOWN, past
    // TAB_ACTION_REFUSED) is passed on as TAB_ACTION_FAILED.
    MSG_TAB_ACTION_RESP         = 0xA1,

    // The app's browser panes, for remote clients to show and open: a pane of a
    // tab that shows a web page and has no session. Only from the app, a LOCAL
    // client granted CAP2_REMOTE_BROWSER; a remote client's is refused
    // (ERR_PERMISSION_DENIED), a helper's by the allow-list.
    // app -> daemon, and daemon -> remote client:
    //   [2B count] count x { [36B browser_id][36B tab_id][36B session_id]
    //                        [1B flags][2B len][url][2B len][title] }
    // count: at most BROWSER_PANES_MAX; 0 empties the list. browser_id: the
    // app's id for the pane, lower-case UUID text, no two alike; it lasts as
    // long as the pane, but not past the app quitting. tab_id: the pane's tab,
    // as the pane blocks of its sessions name it. session_id: the terminal pane
    // the browser pane belongs to, a session of that tab, or 36 NULs for none:
    // the AI tool's that opened it (or was handed it) while that runs in a pane
    // of the tab, else the terminal pane next to it in the tab's split tree --
    // the one it was split from, until the layout changes. flags:
    // BROWSER_PANE_*, other bits 0. url: the address the page shows, a
    // remote_browser_url_ok() one, or empty: for a page that has opened nothing,
    // or one whose address is another kind (a file of the Mac's, say) or is
    // longer than REMOTE_BROWSER_URL_MAX. title: the page's title, at most
    // TAB_LIST_TEXT_MAX bytes of UTF-8 without a control byte, or empty. In
    // window, tab and pane order. The payload ends with the last entry.
    //
    // Sent, checked, kept and passed on as MSG_CLOSED_TABS is, under
    // CAP2_REMOTE_BROWSER: the whole list on every change and when the app
    // connects; a malformed one logged and dropped, the last good one staying;
    // passed on byte for byte only when it changes what the daemon keeps; sent
    // to a remote client right after it signs in, after the web settings, when
    // one is kept; and an empty list when the last local client leaves.
    MSG_BROWSER_PANES           = 0xA2,

    // A remote client asks the app to open, navigate or close a browser pane.
    // Only from a remote client granted CAP2_REMOTE_BROWSER. remote client ->
    // daemon -> app, exactly REMOTE_BROWSER_REQ_FIXED + len bytes:
    //   [4B request_id][1B action][36B session_id][36B browser_id][2B len][url]
    // request_id: not 0. action: a RemoteBrowserAction, whose comment says
    // which of session_id, browser_id and url it takes; one it does not take is
    // NULs, or empty. session_id and browser_id: lower-case UUID text. url: a
    // remote_browser_url_ok() address. Anything else malformed, or the bit not
    // granted, is ERR_PROTOCOL_ERROR.
    //
    // Then answered at once REMOTE_ACTION_GONE when what the daemon keeps
    // settles it: for REMOTE_BROWSER_OPEN no live session_id, for the others no
    // pane with browser_id in the list kept. Then it counts towards the remote
    // actions' limits (REMOTE_ACTION_BUSY) and goes, under the daemon's own
    // request id and otherwise as it came, to the app connection that sent the
    // list, when that was granted CAP2_REMOTE_BROWSER; else REMOTE_ACTION_NO_APP.
    // The outcome comes back as MSG_REMOTE_ACTION_RESP, after the list that
    // shows it: the app sends the changed MSG_BROWSER_PANES first. No answer in
    // TAB_OPEN_TIMEOUT_MS, or the app connection leaving, is
    // REMOTE_ACTION_UNKNOWN.
    MSG_REMOTE_BROWSER_REQ      = 0xA3,

    // The app's web settings that a remote client's browser pages follow. Only
    // from the app, a LOCAL client granted CAP2_REMOTE_BROWSER; a remote
    // client's is refused (ERR_PERMISSION_DENIED), a helper's by the
    // allow-list. app -> daemon, and daemon -> remote client:
    //   [2B len][home_page][1B len][search_engine][2B zoom_percent][1B flags]
    // home_page: where a new browser pane opens, a remote_browser_url_ok()
    // address, or empty for none. search_engine: where text that is no address
    // is searched, 1..WEB_SEARCH_ENGINE_MAX bytes of a-z, 0-9 and '-': the app
    // has "duckduckgo", "google", "brave" and "bing"; a client takes one it does
    // not know as its own default. zoom_percent: pages' zoom,
    // WEB_ZOOM_MIN_PERCENT..WEB_ZOOM_MAX_PERCENT. flags: WEB_SETTINGS_*, other
    // bits 0. The payload ends with the flags.
    //
    // The app sends it when it connects and on every change. The daemon checks
    // it whole: a malformed one is logged and dropped, never MSG_ERROR to the
    // app, and the last good one stays. It keeps that one and passes it on,
    // byte for byte, to every authenticated remote client granted
    // CAP2_REMOTE_BROWSER, only when it changes what is kept, and sends the kept
    // one to such a client right after it signs in. The last local client
    // leaving forgets it, and tells nobody: a client keeps the settings it has.
    MSG_WEB_SETTINGS            = 0xA4,

    // The app's browsing history and bookmarks, for remote clients to show,
    // complete typed addresses from and change (MSG_REMOTE_BROWSING_REQ). Only
    // from the app, a LOCAL client granted CAP2_REMOTE_BROWSING; a remote
    // client's is refused (ERR_PERMISSION_DENIED), a helper's by the
    // allow-list. app -> daemon, and daemon -> remote client:
    //   [2B history_count] history_count x { [2B len][url][2B len][title] }
    //   [2B node_count] node_count x { [1B kind][2B parent][1B len][id]
    //                                  [2B len][text][2B len][url] }
    // history_count: at most BROWSING_HISTORY_MAX, the pages visited, newest
    // first. url: a remote_browser_url_ok() address; the app leaves out a page
    // with any other. title: the page's title, at most TAB_LIST_TEXT_MAX bytes
    // of UTF-8 without a control byte, or empty. node_count: at most
    // BROWSING_NODES_MAX, the folders and bookmarks of the app's bookmark tree
    // in pre-order: a folder, then what it holds, in order. kind:
    // BROWSING_NODE_FOLDER or BROWSING_NODE_BOOKMARK. parent: the folder that
    // holds the node, as the index in this list of an earlier node of kind
    // folder, or BROWSING_TOP_LEVEL for a node at the top level (the tree's
    // root, which is not listed); in pre-order that folder is the node just
    // before, or one that holds it, directly or not. id: the app's id for the
    // node, a browsing_id_ok() one, no two alike. text: a folder's name or a
    // bookmark's title, as a title above, and so either may be empty. url: a
    // bookmark's address, a remote_browser_url_ok() one, the app leaving out a
    // bookmark with any other; a folder's is empty. The payload ends with the
    // last node, and is at most BROWSING_DATA_MAX bytes in all; a larger one
    // is malformed.
    //
    // Sent, checked, kept and passed on as MSG_BROWSER_PANES is, under
    // CAP2_REMOTE_BROWSING: the whole of it on every change and when the app
    // connects; a malformed one logged and dropped, the last good one staying;
    // passed on byte for byte only when it changes what the daemon keeps, one
    // with both counts 0 keeping nothing; sent to a remote client right after
    // it signs in, after the browser panes, when one is kept; and one with both
    // counts 0 (00 00 00 00) when the last local client leaves.
    MSG_BROWSING_DATA           = 0xA5,

    // A remote client asks the app to change its bookmarks. Only from a remote
    // client granted CAP2_REMOTE_BROWSING. remote client -> daemon -> app,
    // exactly REMOTE_BROWSING_REQ_FIXED bytes and the four fields' contents:
    //   [4B request_id][1B op][1B len][id][1B len][folder_id][2B index]
    //   [2B len][text][2B len][url]
    // request_id: not 0. op: a RemoteBrowsingOp, whose comment says which
    // fields it takes; a field it does not take is empty, and an index 0. id:
    // the node acted on, given by every op that takes it. folder_id: the folder
    // a node goes into, or empty for the top level. Each, when given, an id as
    // MSG_BROWSING_DATA carries one. index: the node's place among what that
    // folder holds, 0 for the first, BROWSING_INDEX_END after the last. text:
    // as a title in MSG_BROWSING_DATA, and not empty for BROWSING_RENAME and
    // BROWSING_ADD_FOLDER. url: a remote_browser_url_ok() address, given by
    // every op that takes it. Anything else malformed, or the bit not granted,
    // is ERR_PROTOCOL_ERROR.
    //
    // Then answered at once REMOTE_ACTION_GONE when what the daemon keeps
    // settles it: an id that is no node's in the data kept, or a folder_id that
    // is no folder's there, a bookmark's id included. Then it counts towards
    // the remote actions' limits (REMOTE_ACTION_BUSY) and goes, under the
    // daemon's own request id and otherwise as it came, to the app connection
    // that sent the data, when that was granted CAP2_REMOTE_BROWSING; else
    // REMOTE_ACTION_NO_APP. The outcome comes back as MSG_REMOTE_ACTION_RESP,
    // after the data that shows it: the app sends the changed MSG_BROWSING_DATA
    // first. The app answers REMOTE_ACTION_GONE when it has no node with id or
    // folder_id, or for a move of a node into itself or into a folder inside
    // it, and REMOTE_ACTION_FAILED for anything else its bookmarks refuse. No
    // answer in TAB_OPEN_TIMEOUT_MS, or the app connection leaving, is
    // REMOTE_ACTION_UNKNOWN.
    MSG_REMOTE_BROWSING_REQ     = 0xA6,

    // A notice from the app to the AI tool of a session: put in that session's
    // inbox as one from CRT Plus itself (TAB_INBOX_FROM_CRT_PLUS), and announced
    // by the nudge as any message is. App -> daemon, only from the app granted
    // CAP2_APP_NOTICE; from any other client it is no message the daemon knows.
    //   [36B session_id][2B len][text UTF-8]
    // text: 1 to TAB_MSG_MAX bytes; newline and tab are the only control
    // characters allowed, as in MSG_TAB_POST. Nothing answers it: a session that
    // is not there, or an inbox that is full, drops it, as a malformed one is.
    MSG_TAB_NOTICE              = 0xA7,

    // Whether a Claude Code turn that hooks reported (MSG_TAB_HOOK) is under
    // way in a session. Daemon -> app, to the app granted CAP2_APP_NOTICE only:
    //   [36B session_id][1B busy]
    // busy: 1 when a turn begins, 0 when it ends -- by its Stop hook, or the
    // person's Escape or Ctrl-C there. Sent after HELLO_OK for each session
    // whose turn is under way then. An end that nothing reports -- Claude Code
    // gone from the session's foreground, or its hooks quiet for
    // HOOK_TURN_QUIET_MS -- is sent when the daemon sees it, at the session's
    // next hook: the app looks at the session's foreground itself. A session
    // whose AI tool reports no hooks is never sent one.
    MSG_TAB_TURN                = 0xA8,
};

inline constexpr uint32_t TAB_TURN_LEN = SESSION_ID_LEN + 1;  // 37

inline constexpr uint32_t PANE_SPLIT_LEN = SESSION_ID_LEN + 1;  // 37

// MSG_PANE_OPEN_REQ and MSG_PANE_SPLIT direction.
inline constexpr uint8_t PANE_SPLIT_RIGHT = 0x01;  // side by side: the new pane on the right
inline constexpr uint8_t PANE_SPLIT_DOWN  = 0x02;  // stacked: the new pane below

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
    REMOTE_ACTION_GONE          = 0x01,  // no such session, record, question, entry, browser pane, bookmark or
                                         // folder, or it has changed
    REMOTE_ACTION_BUSY          = 0x02,  // too many asked for at once, or the app cannot now; ask again shortly
    REMOTE_ACTION_AI_RUNNING    = 0x03,  // that AI runs in the pane already
    REMOTE_ACTION_NOT_AT_PROMPT = 0x04,  // the pane's shell is not at its prompt
    REMOTE_ACTION_LINE_WAITING  = 0x05,  // a line may sit unsent at the pane's prompt
    REMOTE_ACTION_FAILED        = 0x06,  // the app tried and could not
    REMOTE_ACTION_NO_APP        = 0x07,  // CRT Plus is not connected, or cannot do this
    REMOTE_ACTION_UNKNOWN       = 0x08,  // no answer in time: it may or may not have happened
};

// MSG_BROWSER_PANES: entries, the bytes of one besides its url and title (the
// three ids, the flags and the two lengths), and its flags.
inline constexpr size_t   BROWSER_PANES_MAX        = 64;
inline constexpr uint32_t BROWSER_PANE_ENTRY_FIXED = 3 * SESSION_ID_LEN + 1 + 2 + 2;   // 113
inline constexpr uint8_t  BROWSER_PANE_AI          = 0x01;   // an AI tool's page: one opened by, or handed over to, one
inline constexpr uint8_t  BROWSER_PANE_FLAGS_ALL   = BROWSER_PANE_AI;

// The longest address MSG_BROWSER_PANES, MSG_REMOTE_BROWSER_REQ,
// MSG_WEB_SETTINGS, MSG_BROWSING_DATA and MSG_REMOTE_BROWSING_REQ carry, in
// bytes.
inline constexpr size_t REMOTE_BROWSER_URL_MAX = 4096;

// MSG_REMOTE_BROWSER_REQ: the bytes before the url, and its action.
inline constexpr uint32_t REMOTE_BROWSER_REQ_FIXED = 4 + 1 + 2 * SESSION_ID_LEN + 2;   // 79
enum RemoteBrowserAction : uint8_t {
    // session_id, url or empty; browser_id NULs. The browser pane of the
    // terminal pane running session_id -- the first in the list with that
    // session_id -- shows url, or stays as it is with none; with no such pane,
    // that terminal pane is split, the new browser pane on its right opening
    // url, or the home page with none, or about:blank with no home page. The
    // focus stays where it is. REMOTE_ACTION_GONE when no pane of the app runs
    // the session.
    REMOTE_BROWSER_OPEN     = 0x01,
    // browser_id and url; session_id NULs. That pane opens url.
    REMOTE_BROWSER_NAVIGATE = 0x02,
    // browser_id; session_id NULs, url empty. That pane closes, and its tab
    // with it when it is the tab's only pane -- REMOTE_ACTION_FAILED for the
    // only pane of the last tab of the last window. It goes to Recently Closed
    // as when the person closes it.
    REMOTE_BROWSER_CLOSE    = 0x03,
};

// MSG_WEB_SETTINGS: the shortest payload, the longest search engine key, the
// zoom's range, and the flags.
inline constexpr uint32_t WEB_SETTINGS_MIN        = 2 + 1 + 1 + 2 + 1;   // empty home page, 1-byte key
inline constexpr size_t   WEB_SEARCH_ENGINE_MAX   = 32;
inline constexpr uint16_t WEB_ZOOM_MIN_PERCENT    = 25;
inline constexpr uint16_t WEB_ZOOM_MAX_PERCENT    = 500;
inline constexpr uint8_t  WEB_SETTINGS_BLOCK_ADS  = 0x01;   // pages do not load from known ad and tracker hosts
inline constexpr uint8_t  WEB_SETTINGS_FLAGS_ALL  = WEB_SETTINGS_BLOCK_ADS;

// MSG_BROWSING_DATA: the most history entries and bookmark nodes, the longest
// node id, a node's kind, the parent of a top-level node, and the longest
// payload.
inline constexpr size_t   BROWSING_HISTORY_MAX   = 100;
inline constexpr size_t   BROWSING_NODES_MAX     = 2000;
inline constexpr size_t   BROWSING_ID_MAX        = 32;
inline constexpr uint8_t  BROWSING_NODE_FOLDER   = 0x01;
inline constexpr uint8_t  BROWSING_NODE_BOOKMARK = 0x02;
inline constexpr uint16_t BROWSING_TOP_LEVEL     = 0xFFFF;
inline constexpr uint32_t BROWSING_DATA_MAX      = 1024 * 1024;   // the whole payload, in bytes

// MSG_REMOTE_BROWSING_REQ: the bytes besides the four fields' contents, and
// its ops. A field an op does not take is empty, and index 0.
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
    PANE_ARRANGE_NOT_SPLIT   = 0x01,  // the pane's tab has no other pane: no split to turn; for SIZE,
                                      // no split above the pane along that axis
    PANE_ARRANGE_TAB_CHANGED = 0x02,  // a pane named is not in the tab meant; nothing changed
                                      // (the daemon's answer too, for its own check)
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
                                 // (the daemon's answer too, for a pane not in that tab)
    // Sent by the daemon, which never forwards these to the app:
    PROFILE_NO_SESSION  = 0x04,  // no such pane, or no such tab
    PROFILE_NOT_YOURS   = 0x05,  // a pane the target reaches is not the helper's own, opened by it or handed over
    PROFILE_NO_APP      = 0x06,  // CRT Plus is not connected, or cannot do this
    PROFILE_UNKNOWN     = 0x07,  // no answer in time; it may have been done
    PROFILE_BUSY        = 0x08,  // too many asked for at once; ask again shortly
    PROFILE_NOT_ALLOWED = 0x09,  // the person has not turned on TAB_PREF_AI_PROFILES
};

// The pane block, at the end of the app's MSG_SESSION_META (CAP2_PANES), of a
// CAP2 helper's MSG_TAB_LIST_RESP row and of a CAP2 remote's MSG_SESSION_LIST
// entry, each time preceded by [2B block_len]:
//   [36B tab_id][2B pane_index][2B pane_count]
//   [2B len][place][2B len][pane_name][2B len][auto_title]
// tab_id: the uuid the app keeps for the tab (tabsModel row). pane_index: the
// pane's position in the tab's leaves, from 0; pane_count: how many there are,
// 1 when the tab is not split. place: where the pane sits, as a person says it
// ("left", "top-right"), lower-case letters and '-', empty in a tab that is not
// split. pane_name: the pane's own name, empty for none. auto_title: what the
// pane shows when it has no name. Then [1B pane_block_flags] (PANE_BLOCK_*),
// absent in a block from an older app: 0. Bytes after it, within block_len, are
// ignored. A META block that breaks any of these rules is ignored as a whole.
inline constexpr size_t PANE_BLOCK_MIN  = SESSION_ID_LEN + 2 + 2 + 2 + 2 + 2;
inline constexpr uint8_t PANE_BLOCK_MAIN = 0x01;   // the tab's main pane: the one it was split from
inline constexpr size_t PANE_PLACE_MAX  = 32;
inline constexpr size_t PANE_NAME_MAX   = 255;   // longer names are cut at a character boundary
inline constexpr uint16_t PANE_COUNT_MAX = 256;

// The most source panes one NOTE_OP_TAB_ADOPT may name.
inline constexpr size_t TAB_ADOPT_MAX_SOURCES = 64;

// MSG_PAIRED_DEVICES: whether paired_devices.dat holds the list yet.
enum PairedStoreState : uint8_t {
    PAIRED_STORE_SAVED    = 0,  // every change is on disk
    PAIRED_STORE_SAVING   = 1,  // a change is being written
    PAIRED_STORE_RETRYING = 2,  // the last save failed; the daemon tries again
};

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
// New payload prefix on MSG_PUSH_RENDERED_SCROLLBACK when both ends advertise
// CAP_AUTHORITATIVE_SCROLLBACK:
//   [1B kind][8B epoch][8B sequence][8B applies_after_output_seq]
//   [rest = legacy MSG_PUSH_RENDERED_SCROLLBACK body]
// kind/epoch/sequence are little-endian uint64.
//
//   - kind: RenderedPushKind (SNAPSHOT replaces client scrollback wholesale,
//           DELTA_APPEND appends new rows only).
//   - epoch: increments on every full SNAPSHOT Mac sends. The client rejects deltas
//           whose epoch != currentEpoch and requests a resync.
//   - sequence: increments on every push within the same epoch. The client rejects
//           deltas with sequence != currentSequence + 1 (gap → resync).
//   - applies_after_output_seq: count of MSG_OUTPUT bytes the daemon has
//           fanned out for this session up to the moment the push was
//           prepared. The client holds the push until its own "bytes drained into
//           the local emulator" counter reaches this mark, so the
//           rendered-row delta never lands ahead of the bytes that
//           produced it (drain-before-apply barrier).
enum RenderedPushKind : uint8_t {
    RENDERED_PUSH_KIND_SNAPSHOT     = 0x01,
    RENDERED_PUSH_KIND_DELTA_APPEND = 0x02,
};

// Size of the new wire prefix that precedes the legacy rendered cells body
// when Mac is the source of truth for scrollback (CAP_AUTHORITATIVE_SCROLLBACK
// negotiated). Layout: [1B kind][8B epoch][8B sequence][8B applies_after_output_seq].
inline constexpr size_t AUTHORITATIVE_SCROLLBACK_PREFIX_LEN = 1 + 8 + 8 + 8;

// -------------------------------------------------------------------
// Wire-format constants for MSG_PUSH_RENDERED_SCROLLBACK / MSG_PUSH_SCROLLBACK
// -------------------------------------------------------------------
// The rendered cells the app writes in MSG_PUSH_SCROLLBACK (kind
// PUSH_SCROLLBACK_RENDERED) and MSG_PUSH_SCROLLBACK_AUTH, which the daemon
// forwards to remote clients as MSG_PUSH_RENDERED_SCROLLBACK (little-endian):
//   [4B  row_count]      number of rendered rows in this message
//   [2B  cols]           Mac's screen columns at capture time (informational)
//   [rows...]            row_count rows
//
// Each row:
//   [2B  cell_count]     cells in this row (<= cols)
//   [1B  flags]          bit 0 = line_wrapped (continuation of prior row)
//                        bit 1 = reserved
//   [cells...]           cell_count cells
//
// Each cell:
//   [4B  codepoint]      Unicode codepoint as uint32 LE
//   [1B  attrs]          0x01 bold, 0x02 italic, 0x04 underline,
//                        0x08 strike, 0x10 inverse, 0x20 blink,
//                        0x40 dim, 0x80 hidden
//   [1B  wide_flags]     bit 0 = wide leading (CJK), bit 1 = wide trailer
//   [1B  fg_kind]        0=default, 1=ansi(0..15), 2=palette(0..255), 3=rgb
//   [fg_data]            0/1/3 bytes per kind
//   [1B  bg_kind]        same encoding as fg_kind
//   [bg_data]            0/1/3 bytes per kind
//
// Row cap: the Mac emits at most captureRenderedScrollback's maxRows -- 10000 by
// default (kDefaultRenderedScrollbackRows), 200000 on the persistence path.
// This is NOT a client retention limit -- the client ring holds 1,000,000 rows.
// The real ceiling is the capture's 14 MB BYTE_BUDGET, which clips from the
// OLDEST end so the newest rows always survive.
// is unused (matches client retention cap; payload stays under MAX_MESSAGE_SIZE).

// Per-cell attribute bits (the [1B attrs] field).
inline constexpr uint8_t ATTR_BOLD          = 0x01;
inline constexpr uint8_t ATTR_ITALIC        = 0x02;
inline constexpr uint8_t ATTR_UNDERLINE     = 0x04;
inline constexpr uint8_t ATTR_STRIKETHROUGH = 0x08;
inline constexpr uint8_t ATTR_INVERSE       = 0x10;
inline constexpr uint8_t ATTR_BLINK         = 0x20;
inline constexpr uint8_t ATTR_DIM           = 0x40;
inline constexpr uint8_t ATTR_HIDDEN        = 0x80;

// Color kind discriminator (the [1B fg_kind] / [1B bg_kind] fields).
inline constexpr uint8_t COLOR_KIND_DEFAULT = 0;
inline constexpr uint8_t COLOR_KIND_ANSI    = 1;  // 1 byte: 0..15
inline constexpr uint8_t COLOR_KIND_PALETTE = 2;  // 1 byte: 0..255
inline constexpr uint8_t COLOR_KIND_RGB     = 3;  // 3 bytes: R, G, B

// Wide-cell flags (the [1B wide_flags] field).
inline constexpr uint8_t WIDE_LEADING = 0x01;
inline constexpr uint8_t WIDE_TRAILER = 0x02;

// MSG_PUSH_SCROLLBACK kind discriminator (after the session_id).
inline constexpr uint8_t PUSH_SCROLLBACK_LEGACY   = 0x00;  // raw bytes
inline constexpr uint8_t PUSH_SCROLLBACK_RENDERED = 0x01;  // serialized cells

// -------------------------------------------------------------------
// Error codes
// -------------------------------------------------------------------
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
    ERR_AUTH_FAILED         = 0x0A,
    ERR_NOT_PAIRED          = 0x0B,
    ERR_PAIRING_EXPIRED     = 0x0C,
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
// Both ends speak rendered-cell scrollback forwarding via
// MSG_PUSH_RENDERED_SCROLLBACK. When set on both Mac and remote, the daemon
// emits MSG_PUSH_RENDERED_SCROLLBACK instead of MSG_REPLAY_DATA + MSG_SCROLLBACK_STATE.
inline constexpr uint32_t CAP_RENDERED_SCROLLBACK     = (1u << 12);
// Mac is the source of truth for scrollback content. Mac pushes
// MSG_PUSH_RENDERED_SCROLLBACK with the [kind/epoch/sequence/applies_after_output_seq]
// prefix continuously while a remote client is attached — SNAPSHOT on attach/resize/clear,
// DELTA_APPEND on steady-state HistoryScroll growth. Remote clients with this
// capability run their local emulator only for the active viewport; their
// scrollback ring is exclusively populated from Mac's authoritative pushes.
// Implies CAP_RENDERED_SCROLLBACK (kind=SNAPSHOT body matches that format).
inline constexpr uint32_t CAP_AUTHORITATIVE_SCROLLBACK = (1u << 13);
// Client can receive filtered Claude Code transcript streaming
// (MSG_TRANSCRIPT_REQ / MSG_TRANSCRIPT_CHUNK / MSG_TRANSCRIPT_END).
inline constexpr uint32_t CAP_CLAUDE_TRANSCRIPT = (1u << 14);
// LOCAL (Mac) client can answer MSG_REQUEST_FINGERPRINT with
// MSG_TRANSCRIPT_FINGERPRINT — i.e. it can extract its rendered conversation
// grid as plain text and build a content fingerprint for transcript matching.
// The daemon only sends MSG_REQUEST_FINGERPRINT to a Mac client that advertises
// this; older Mac builds without it simply never get a fingerprint request and
// fall back to the Tier-1 --resume fast path only.
inline constexpr uint32_t CAP_TRANSCRIPT_FINGERPRINT = (1u << 15);
// Daemon accepts MSG_AUTO_ANSWER_POLICY (per-session auto-answer
// permission-prompt policy) from the LOCAL Mac client AND authenticated REMOTE
// clients, and pushes policy changes back to the other clients (and to a remote
// on attach). A client gates its send on this bit so an older daemon without
// the dispatch case never receives an unknown message.
inline constexpr uint32_t CAP_AUTO_ANSWER_POLICY = (1u << 16);

// Client can decode MSG_PUSH_RENDERED_SCROLLBACK_Z. Negotiated as an
// intersection like every other capability, so a daemon or client without it
// simply keeps receiving the uncompressed message — there is no fallback path
// to get wrong, because the compressed form is only ever SENT when both ends
// advertise this bit.
inline constexpr uint32_t CAP_COMPRESSED_SCROLLBACK = (1u << 17);

// Client can receive MSG_AUTO_ANSWER_PHRASES (the Mac's auto-answer trigger
// phrase list). Negotiated as an intersection like every other capability: the
// daemon skips both the fan-out and the replay for clients without it, and the
// Mac gates its send so an older daemon never sees an unknown opcode -- which
// would draw ERR_PROTOCOL_ERROR, not silence.
inline constexpr uint32_t CAP_AUTO_ANSWER_PHRASES = (1u << 18);

// Peer speaks MSG_AUTO_ANSWER_SESSION_PHRASES: the PER-SESSION armed subset.
// A SEPARATE bit from CAP_AUTO_ANSWER_PHRASES on purpose -- a daemon can relay
// the global list without having the per-session store or dispatch case, and
// the unknown-opcode path answers ERR_PROTOCOL_ERROR rather than ignoring, so
// senders must be able to tell the two apart.
inline constexpr uint32_t CAP_AUTO_ANSWER_SESSION_PHRASES = (1u << 19);

// Per-session runtime state the client cannot infer after attaching mid-session
// (MSG_SESSION_RUNTIME_STATE). The daemon holds the last value and replays it on
// attach, exactly as it does for cursor visibility.
inline constexpr uint32_t CAP_SESSION_RUNTIME_STATE = (1u << 20);

// Attention reporting (MSG_SESSION_RUNTIME_STATE flags bit 1, and
// MSG_ATTENTION_PRODUCER_STATE). Advertised by BOTH sides for different reasons:
// the Mac advertises it as the PRODUCER of attention state, a remote client as a
// CONSUMER of it.
//
// The producer must advertise it explicitly. It is NOT safe to infer Mac support
// from the daemon's own capability: the daemon checks no version on a HELLO
// that carries none, and LOCAL_PROTOCOL_VERSION is bumped by hand, so an app and
// a daemon of equal versions can still differ in behaviour. The daemon therefore
// relays what the producer actually claimed, and a client must not present an
// aggregate as authoritative on the strength of CAP_SESSION_RUNTIME_STATE alone.
inline constexpr uint32_t CAP_SESSION_ATTENTION = (1u << 21);

// Session/window notes (MSG_SESSION_NOTE, MSG_SESSION_NOTE_STATE).
inline constexpr uint32_t CAP_SESSION_NOTE = (1u << 22);

// Remote app foreground state (MSG_CLIENT_VISIBILITY).
inline constexpr uint32_t CAP_CLIENT_VISIBILITY = (1u << 23);

// Shared note preferences (MSG_NOTE_PREFS).
inline constexpr uint32_t CAP_NOTE_PREFS = (1u << 24);

// Opening a tab on request (MSG_TAB_OPEN_REQ, MSG_TAB_OPEN_RESP).
inline constexpr uint32_t CAP_TAB_CONTROL = (1u << 25);

// Reading a tab's screen on request (MSG_TAB_READ_REQ, MSG_TAB_READ_RESP).
inline constexpr uint32_t CAP_TAB_READ = (1u << 26);

// Typing into a tab on request, and the preference that allows it
// (MSG_TAB_KEYS, MSG_TAB_KEYS_RESP, MSG_TAB_PREFS, MSG_TAB_PREF_SET).
inline constexpr uint32_t CAP_TAB_KEYS = (1u << 27);

// Messages between tabs (MSG_TAB_POST, MSG_TAB_INBOX_REQ and their answers).
inline constexpr uint32_t CAP_TAB_INBOX = (1u << 28);

// The person's list of questions an AI tool may answer (MSG_TAB_RULES,
// MSG_TAB_RULES_REQ, MSG_TAB_RULES_RESP, MSG_TAB_RULE_LIST, MSG_TAB_RULE_SET).
inline constexpr uint32_t CAP_TAB_RULES = (1u << 29);

// Typing an instruction into another tab's AI (MSG_TAB_SEND, MSG_TAB_SEND_RESP).
inline constexpr uint32_t CAP_TAB_SEND = (1u << 30);

// Pasting an image from a paired device (MSG_IMAGE_PASTE, MSG_IMAGE_PASTE_RESP).
// The last bit: a feature after this one needs its bits somewhere else.
inline constexpr uint32_t CAP_IMAGE_PASTE = (1u << 31);

/// Hard ceiling on the DECLARED phrase count, matched to what the producer can
/// actually emit rather than to a round number: the built-in table yields 5
/// phrases and the settings UI appends user rows one at a time. The receiver
/// reserves from this count on its main thread, so a loose bound here is a
/// malformed frame's licence to stall the UI.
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
//
// Panes as parts of a tab: the tab id and pane block in MSG_SESSION_META,
// NOTE_SCOPE_TAB and NOTE_OP_TAB_ADOPT, the tab id after MSG_TAB_OPEN_RESP,
// MSG_PANE_OPEN_REQ/RESP and the pane block in the lists. A client without it
// sees a session as a tab of its own, as before: its note requests reach the
// tab note of a tab with one pane, and the pane's own note otherwise.
inline constexpr uint32_t CAP2_PANES = (1u << 0);

// Who asked for a close the daemon passes to the app. Offered by the app: the
// daemon then ends WINDOW_CONTROL_CLOSE_TAB and CLOSE_PANE with a
// WindowControlOrigin byte, and the app may answer a close it does not carry out
// with MSG_WINDOW_CONTROL_REFUSED.
inline constexpr uint32_t CAP2_CONTROL_ORIGIN = (1u << 1);

// The tab a close or a split that the daemon passes to the app was judged in, for
// the app to check against its own tabs, which may be ahead of the daemon's. Offered
// by the app, and granted only along with CAP2_PANES and CAP2_CONTROL_ORIGIN. The
// daemon then puts [36B tab_id] after the session id of every
// WINDOW_CONTROL_CLOSE_TAB that has one and of every CLOSE_PANE, before the
// origin byte, which stays the last (80 bytes; a CLOSE_TAB without a session
// stays 8), and after the name of every MSG_PANE_OPEN_REQ. tab_id: the tab id the
// daemon has for that session from the app's pane blocks -- which is the
// helper's target, when one was sent and held -- or NULs, when it has none for
// that session or a paired device asked: the app then checks nothing. Nor does it
// check a session it holds in no tab at all, which it handles as before. Otherwise
// the app carries the close or the split out only while that session is in the
// tab with that id. When it is not, the app does nothing and answers a close
// with MSG_WINDOW_CONTROL_REFUSED (WINDOW_CONTROL_REFUSED_TAB_CHANGED) and a
// split with MSG_PANE_OPEN_RESP (TAB_OPEN_TAB_CHANGED).
inline constexpr uint32_t CAP2_APP_TAB_CHECK = (1u << 3);

// Swapping two panes and turning a split on a helper's behalf:
// MSG_PANE_ARRANGE_REQ and its answer. Offered by the app, which carries them out,
// and granted to it only along with CAP2_PANES and CAP2_APP_TAB_CHECK; offered by a
// helper, which may then send the request, and granted to it only along with
// CAP2_PANES and CAP2_TAB_TARGET. Never granted to a paired device.
inline constexpr uint32_t CAP2_PANE_ARRANGE = (1u << 5);

// Moving a split's divider on a helper's behalf: MSG_PANE_ARRANGE_REQ's op
// PANE_ARRANGE_SIZE. Offered by the app and by a helper, and granted to either only
// along with CAP2_PANE_ARRANGE, so never to a paired device.
inline constexpr uint32_t CAP2_PANE_SIZE = (1u << 7);

// Profiles and how panes look on a helper's behalf: MSG_PROFILE_REQ and its
// answer. Offered by the app, which carries them out, and by a helper, which may
// then send the request; granted to either only along with CAP2_PANE_ARRANGE,
// whose target checks it shares, so never to a paired device.
inline constexpr uint32_t CAP2_PROFILES = (1u << 8);

// A pane's AI session, shown on a remote client and resumed from it:
// MSG_PANE_AI_SESSION, MSG_PANE_AI_RESUME and MSG_REMOTE_ACTION_RESP. Offered
// by the app, which may then publish MSG_PANE_AI_SESSION and is sent the
// requests, and by a remote client, which is sent the records and may send the
// requests. Never granted to a helper.
inline constexpr uint32_t CAP2_PANE_AI_RESUME = (1u << 13);

// The app's question about a pane's AI session, shown on a remote client and
// answered from it: MSG_PANE_AI_ASK, MSG_PANE_AI_ANSWER and
// MSG_REMOTE_ACTION_RESP. Offered and granted as CAP2_PANE_AI_RESUME is.
inline constexpr uint32_t CAP2_PANE_AI_ASK = (1u << 14);

// The app's Recently Closed list, shown on a remote client and reopened from
// it: MSG_CLOSED_TABS, MSG_CLOSED_TAB_REOPEN and MSG_REMOTE_ACTION_RESP.
// Offered and granted as CAP2_PANE_AI_RESUME is.
inline constexpr uint32_t CAP2_CLOSED_TABS = (1u << 15);

// Removing an entry of that list for good from a remote client:
// MSG_CLOSED_TAB_DELETE and MSG_REMOTE_ACTION_RESP. Offered by the app, which
// is then sent the requests, and by a remote client, which may then send them.
// Granted only with CAP2_CLOSED_TABS, and never to a helper.
inline constexpr uint32_t CAP2_CLOSED_TAB_DELETE = (1u << 16);

// The quiet wait after MSG_TAB_PREFS' flags. Offered by the app, which then
// sends it with every MSG_TAB_PREFS. Granted only to the app.
inline constexpr uint32_t CAP2_QUIET_NOTICE = (1u << 17);

// Browser panes for AI tools: MSG_BROWSER_REQ and MSG_BROWSER_RESP. Offered by
// the app, which then answers MSG_BROWSER_REQ, and by a helper, which may then
// send it; granted to those two. A daemon from before it refuses the type to
// helpers, so a helper that was not granted this sends nothing and says to
// update CRT Plus.
inline constexpr uint32_t CAP2_BROWSER = (1u << 19);

// Actions on tabs and panes for AI tools: MSG_TAB_ACTION_REQ and
// MSG_TAB_ACTION_RESP. Offered by the app, which then answers MSG_TAB_ACTION_REQ,
// and by a helper, which may then send it; granted to those two. A daemon from
// before it refuses the type to helpers, so a helper that was not granted this
// sends nothing and says to update CRT Plus.
inline constexpr uint32_t CAP2_TAB_ACTION = (1u << 20);

// The app's browser panes on a remote client: MSG_BROWSER_PANES,
// MSG_WEB_SETTINGS, MSG_REMOTE_BROWSER_REQ and MSG_REMOTE_ACTION_RESP. Offered
// by the app, which then publishes the first two and carries out the requests,
// and by a remote client, which is then sent the first two and may send the
// requests. Never granted to a helper. Not CAP2_BROWSER, which is AI tools'
// and never a remote client's.
inline constexpr uint32_t CAP2_REMOTE_BROWSER = (1u << 21);

// The app's browsing history and bookmarks on a remote client:
// MSG_BROWSING_DATA, MSG_REMOTE_BROWSING_REQ and MSG_REMOTE_ACTION_RESP.
// Offered by the app, which then publishes the first and carries out the
// requests, and by a remote client, which is then sent the first and may send
// the requests. Never granted to a helper.
inline constexpr uint32_t CAP2_REMOTE_BROWSING = (1u << 22);

// CRT Plus's own notices to a session's AI tool (MSG_TAB_NOTICE), and the
// turns hooks report in sessions (MSG_TAB_TURN): what the app needs to lend a
// simulated device from one AI tool to another and to take it back. Offered
// by the app; granted to the app only.
inline constexpr uint32_t CAP2_APP_NOTICE = (1u << 23);

// MSG_NOTE_PREFS flag: ask before closing a tab, pane or window with a note.
inline constexpr uint8_t NOTE_PREF_CONFIRM_DELETE = 0x01;

enum NoteOp : uint8_t {
    NOTE_OP_SET    = 0x01,
    NOTE_OP_APPEND = 0x02,   // atomic daemon-side; never read-modify-write
    NOTE_OP_GET    = 0x03,
    // Adopt the SESSION note of another session id onto this one, for a session
    // the app recreated under a new uuid during restore. The text field carries
    // the 36-byte source id, and the scope must be NOTE_SCOPE_SESSION: a window
    // note is keyed by the window's own uuid, which the app persists, so a
    // restored window finds it without anything moving. LOCAL clients only.
    NOTE_OP_MIGRATE = 0x04,
    // Remove the record outright, for a session or window the user is closing
    // for good. NOT a tombstone: a tombstone exists so "cleared" stays
    // distinguishable from "never had one", and once the thing it was attached
    // to is gone that distinction is meaningless -- it would just be a row that
    // never goes away.
    NOTE_OP_DELETE = 0x05,
    // Drop every record that no live session or window can still reach. The
    // session id is ignored. LOCAL clients only, and only THEY know when it is
    // safe: a record whose session has not been restored YET is indistinguishable
    // from one whose session is gone for good.
    NOTE_OP_GC     = 0x06,
    // Give a tab its note from its panes', once, for a tab restored from a state
    // saved before tabs had ids, or a pane detached into a tab of its own. Scope
    // NOTE_SCOPE_TAB, the id is the tab's; the text field carries 1 to
    // TAB_ADOPT_MAX_SOURCES session ids of 36 bytes, in order of preference. When
    // the tab has no record at all (not even a cleared one), the first of them
    // whose session note has text moves to the tab note, at a new revision, and
    // its session record goes, in one store transaction: answered NOTE_MIGRATED.
    // Otherwise nothing moves: NOTE_OK with the tab note. So it can run again
    // and never loses text. LOCAL clients with CAP2_PANES only.
    NOTE_OP_TAB_ADOPT = 0x07,
};

enum NoteScope : uint8_t {
    NOTE_SCOPE_SESSION = 0x01,
    NOTE_SCOPE_WINDOW  = 0x02,   // applied to every session in the window
    // The tab's note, keyed by the tab id (CAP2_PANES only). From the app any
    // uuid names that tab. From others: a tab id some session carries, or a
    // session id, meaning that session's tab -- whose note is the session's own
    // when the app gave it no tab id. A helper may send NOTE_SESSION_THIS_TAB.
    // Answers and pushes carry the tab id (the session id for a session
    // without one). For a client without CAP2_PANES, NOTE_SCOPE_SESSION reaches
    // the tab note when the session's tab has one pane.
    NOTE_SCOPE_TAB     = 0x03,
};

enum NoteStatus : uint8_t {
    NOTE_OK          = 0x00,
    NOTE_CONFLICT    = 0x01,   // expected_rev did not match; current value returned
    NOTE_TOO_LARGE   = 0x02,
    NOTE_BAD_TEXT    = 0x03,   // control characters other than \n and \t, or invalid UTF-8
    NOTE_NOT_FOUND   = 0x04,   // no such session, or (window scope) no window uuid yet
    NOTE_BAD_REQUEST = 0x05,   // malformed frame / unknown op or scope / LOCAL-only op from a remote
    NOTE_STORE_FAIL  = 0x06,   // could not be made durable; NOT acknowledged as written
    NOTE_UNSUPPORTED = 0x07,   // sender did not negotiate CAP_SESSION_NOTE
    // Accepted, AND this is the answer to a NOTE_OP_MIGRATE. The request_id
    // already tells a caller which request it is looking at; this says WHAT the
    // daemon did, so a migration -- the one operation whose caller is holding
    // the last reference to the note's old id -- can tell "your lineage moved"
    // from "here is the current value". Carries the migrated value, like NOTE_OK.
    NOTE_MIGRATED    = 0x08,
};

// True when a MSG_SESSION_NOTE_STATE carrying this status also carries the
// daemon's CURRENT value, which a receiver should adopt so an editor can rebase
// without asking again. The remaining statuses answer a request that never
// resolved to a note at all, and carry a placeholder empty text at revision 0 --
// adopting THAT would wipe a perfectly good cached note.
inline constexpr bool note_status_has_value(uint8_t status) {
    return status == NOTE_OK || status == NOTE_MIGRATED || status == NOTE_CONFLICT ||
           status == NOTE_TOO_LARGE || status == NOTE_BAD_TEXT ||
           status == NOTE_STORE_FAIL;
}

// Revision sentinel: write without checking. Used by an editor that has no
// prior revision (a first write) and by callers that genuinely want to clobber.
inline constexpr uint32_t NOTE_REV_ANY = 0xFFFFFFFFu;

// 4 KB. Bounds both the wire message and the relay storm a write causes, since
// every accepted write is pushed to all capable clients.
inline constexpr size_t NOTE_MAX_BYTES = 4096;

// Answer to a MSG_TAB_OPEN_REQ.
// Each one is a different sentence for whoever asked, which is why they are not
// folded into a single failure: "it is open", "the app said no", "the app tried
// and could not", "nobody knows", "I cannot tell which tab you are in" and
// "CRT Plus is not there" lead to different next moves.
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
    // TAB_OPEN_TAB_CHANGED comes from the app as well, in a pane answer, once it
    // negotiated CAP2_APP_TAB_CHECK: the pane is not in the tab the daemon sent.
    // A helper without CAP2_TAB_TARGET hears TAB_OPEN_REFUSED for it.
};

// Caps on MSG_TAB_OPEN_REQ's text fields. A folder is a path. A command can carry
// an AI's whole task as its opening prompt, which runs to a few pages and should
// not have to be squeezed into a line; anything longer belongs in a file the AI
// is pointed at. Both fit the 2-byte length fields with room to spare.
inline constexpr size_t TAB_OPEN_MAX_FOLDER = 1024;
inline constexpr size_t TAB_OPEN_MAX_COMMAND = 16 * 1024;
inline constexpr size_t TAB_OPEN_MAX_TITLE = 128;

// MSG_BROWSER_REQ's action. Its args (a JSON object) and the result the app
// answers with on BROWSER_OK:
//   BROWSER_OPEN       {"url", "pane"?: a terminal pane's session id, the
//                      requester's own when absent, "direction"?: "right"
//                      (default) or "down"} -> split that pane with a browser
//                      pane at url; {"browser", "tab", "url"}. The new pane
//                      belongs to the requester.
//   BROWSER_LIST       {} -> {"panes": [{"browser", "tab", "url", "title",
//                      "yours": bool}]}, every browser pane of every window.
//   BROWSER_NAVIGATE   {"url"} or {"go": "back" | "forward" | "reload"} ->
//                      waits for the load; {"url", "title"}.
//   BROWSER_READ       {"max_chars"?, "selector"?, "html"?: bool (default
//                      false)} -> {"url", "title", "text", "elements":
//                      [{"selector", "role", "name"}], "truncated": bool}: the
//                      page's visible text and its links, buttons and fields.
//                      With selector, those of the element it names, as
//                      BROWSER_CLICK finds it; BROWSER_FAILED when none
//                      matches. With html true, "html" (the outerHTML) in
//                      place of "text", cut at max_chars the same way.
//   BROWSER_CLICK      {"selector"} or {"text"} -> {"clicked": "<what>"}.
//   BROWSER_TYPE       {"selector", "text", "mode"?: "fill" (default, replaces)
//                      or "append", "enter"?: bool} -> {"value"}.
//   BROWSER_PRESS      {"key": "Enter" | "Tab" | "Escape" | "Backspace" |
//                      "ArrowUp" | "ArrowDown" | "ArrowLeft" | "ArrowRight" |
//                      "Space", "selector"?: the element, else the focused
//                      one} -> {}.
//   BROWSER_WAIT       {"selector"?, "text"?, "load"?: bool}, one of them ->
//                      waits until it holds, at most timeout_ms; {"waited_ms"}.
//   BROWSER_EVAL       {"script"} -> {"result"}: the value of the script's
//                      last expression, as JSON.
//   BROWSER_CONSOLE    {} -> {"messages": [{"level", "text", "time"}]}, those
//                      since the last BROWSER_CONSOLE, oldest first. Level
//                      "network": a request that failed or was answered
//                      with a status of 400 or more, with "url" (no fragment
//                      or user info; the query kept), "status" or "error",
//                      and when known "method" and "type" (document, iframe,
//                      fetch, xmlhttprequest, or the element: script, img,
//                      link...). An element's failed load has no status.
//                      Never a body or a header.
//   BROWSER_SCREENSHOT {"selector"?, "full_page"?: bool (default false)}, not
//                      both -> {"path", "width", "height", "scale"?}: a PNG
//                      of the visible page, written by the app under the
//                      user's temp folder, in pixels. With full_page true, of
//                      the whole page; with selector, of the element it
//                      names, as BROWSER_CLICK finds it, scrolled into view
//                      unless all of it shows (BROWSER_FAILED when none
//                      matches). Either is scaled down to fit
//                      BROWSER_SCREENSHOT_MAX_SIDE pixels a side; "scale",
//                      below 1, then says by how much.
//   BROWSER_SCROLL     {"by"?: screens, a number, negative up (default 1),
//                      "to"?: "top" | "bottom", "selector"?: the element to
//                      bring into view}, at most one of them -> {"scroll_y",
//                      "scroll_height", "viewport_height"}, in CSS pixels,
//                      once the page has stopped moving. Needs no Settings
//                      switch: it changes what shows, not the page.
//   BROWSER_VIEWPORT   {"width", "height"}: whole CSS pixels, each from
//                      BROWSER_VIEWPORT_MIN_SIDE to BROWSER_VIEWPORT_MAX_SIDE,
//                      or {"reset": true}, not both -> {"width", "height"}:
//                      the page's window.innerWidth and innerHeight once the
//                      change has reached it. Fixes the page's viewport at
//                      that size, through navigations and pane resizes, until
//                      reset or the pane closes; reset makes it follow the
//                      pane again. The pane keeps its size: a page larger than
//                      it is shown scaled down to fit, centred. Needs no
//                      Settings switch: it changes how the page is laid out,
//                      not what it holds.
//   BROWSER_SELECT     {"selector", one of "value" (an option's value),
//                      "label" (its label attribute, else its text, spaces
//                      folded; case ignored when none matches exactly) or
//                      "index" (its place among the select's options, from
//                      0)} -> {"value", "label", "index"} of the option now
//                      selected, or of each, as arrays, in a <select
//                      multiple>. value and label may be an array there:
//                      those options, and only those, end up selected (an
//                      array of one goes for a single select too). Sets them,
//                      then fires input and change, both bubbling, as
//                      choosing them by hand does, also when they were
//                      selected already. The select is found as BROWSER_CLICK
//                      finds it, shown or not, as pages draw their own over a
//                      hidden one. BROWSER_FAILED when none matches, it is not
//                      a <select> or is disabled, or an option asked for is
//                      disabled or missing, or more than one is asked of a
//                      single select; for an option, the error lists the
//                      first 20 options (index, value and label). Needs the
//                      Settings switch BROWSER_TYPE needs: it changes what a
//                      form will send.
//   BROWSER_CLOSE      {} -> {"closed": "pane" | "tab"}: closes the browser
//                      pane browser_id names (not all NULs), as
//                      MSG_TAB_CLOSE_REQ's TAB_CLOSE_ONE_PANE closes a pane:
//                      its tab too when it is the only pane there ("tab").
//                      Needs the switch that lets AI tools close tabs
//                      (TAB_PREF_AI_MAY_CLOSE), else BROWSER_NOT_ALLOWED; a
//                      browser pane not the requester's needs
//                      TAB_PREF_AI_MAY_CLOSE_ANY too, else
//                      BROWSER_NOT_HANDED_OVER. The last tab of the last
//                      window is never closed (BROWSER_FAILED).
//   BROWSER_ASK        {"reason"?: what the requester will do there, 1 to
//                      TAB_HANDOVER_REASON_MAX bytes} -> {"browser", "tab",
//                      "url", "already": bool}: asks the person to hand the
//                      browser pane browser_id names (not all NULs) over to
//                      the requester, in the dialog MSG_TAB_HANDOVER_ASK
//                      shows, on the Mac only, for at most timeout_ms. On
//                      yes the pane is the requester's, as one it opened;
//                      "already" when it was. Needs the switch
//                      MSG_TAB_HANDOVER_REQ needs (TAB_PREF_AI_MAY_SEND),
//                      else BROWSER_NOT_ALLOWED, asking nobody. Another AI
//                      tool's pane is BROWSER_NOT_HANDED_OVER at once, and so
//                      is the person's no, also when they said it to this
//                      requester for this pane in the last
//                      TAB_HANDOVER_DENY_COOLDOWN_MS. No answer within
//                      timeout_ms is BROWSER_TIMEOUT; a second ask from the
//                      same requester, or for a pane already asked for, is
//                      BROWSER_REFUSED while the first waits.
//   BROWSER_DIALOG     {"accept": bool, "text"?: a prompt's answer, with
//                      accept true} -> {"kind": "alert" | "confirm" |
//                      "prompt", "message", "accepted": bool, "text"?: what
//                      a prompt was answered}: answers the JavaScript dialog
//                      the page waits on, as its OK (accept true) or Cancel
//                      button would. A prompt accepted without text answers
//                      the text it suggested. BROWSER_FAILED "no dialog open"
//                      when none waits, as when the person answered it first;
//                      text for an alert or a confirm is BROWSER_REFUSED,
//                      answering nothing. While a dialog waits the page runs
//                      no script and loads nothing, so every other action the
//                      page carries out (all but BROWSER_OPEN, BROWSER_LIST,
//                      BROWSER_CONSOLE, BROWSER_CLOSE and BROWSER_ASK) is
//                      answered BROWSER_FAILED at once, and one under way when
//                      the dialog opened is answered so then, what it did
//                      perhaps half done; those results have, beside "error",
//                      "dialog": {"kind", "message", "default_text"?: a
//                      prompt's}, and so has BROWSER_CONSOLE's while a dialog
//                      waits. The person sees the dialog in the pane once the
//                      page has the keyboard, and may answer it there. Needs
//                      the Settings switch BROWSER_TYPE needs: an answer can
//                      confirm what the page asked about.
//   BROWSER_UPLOAD     {"selector", "paths": [1 to BROWSER_UPLOAD_MAX_FILES
//                      absolute paths]} -> {"files": [{"name", "size",
//                      "type"}]}: sets those files on the <input type=file>
//                      the selector names, found as BROWSER_SELECT finds its
//                      list, as if chosen in its file chooser, then fires
//                      input and change, both bubbling. The page gets each
//                      file's name (not its folder), bytes, type (by its
//                      extension, else none) and modification time. Each path
//                      must be absolute and name a regular file the app can
//                      read, all of them together at most
//                      BROWSER_UPLOAD_MAX_BYTES, else BROWSER_REFUSED saying
//                      which and why; the app only ever reads them.
//                      BROWSER_FAILED when no element matches, or it is not a
//                      file input, is disabled, takes a folder, or takes one
//                      file and more were given. Needs the Settings switch
//                      BROWSER_TYPE needs. The risk, which that switch and
//                      the pane being the requester's alone guard: a web page
//                      gets the files, may send them on at once, anywhere,
//                      and an AI tool can name any file the person can read,
//                      their keys and tokens among them. The person's own
//                      file chooser is never answered with an AI tool's
//                      files.
//   BROWSER_LINK       {"url": an http:// or https:// address, "sent_ms"?:
//                      when the helper sent it, in ms since 1970} -> {}:
//                      opens the address as a link clicked in the requester's
//                      pane would open it: in that pane's browser pane, or in
//                      a new one beside it. What crt-note does when run as
//                      `open` or as $BROWSER, so a sign-in page an AI tool
//                      opens shows in CRT Plus. Only while the Settings > Web
//                      switch "Open links in a browser pane" is on, else
//                      BROWSER_REFUSED, and the helper opens it as before.
//                      Once timeout_ms has passed since sent_ms (since the app
//                      took the request when it has none, or one later than
//                      the app's own clock), the app shows nothing and answers
//                      BROWSER_TIMEOUT, as the daemon would: the helper then
//                      opens the link elsewhere, so it opens once.
//
// The same message carries an AI tool's actions in a simulator pane: a pane of
// the Mac app that shows a simulated device's screen and has no session. Its
// browser_id field then holds the simulator pane's id (SIMULATOR_OPEN and
// SIMULATOR_LIST give it), NULs again for the one meant, found as for a browser
// pane among the simulator panes; the statuses, the rate limit and who may do
// what are a browser pane's, so a simulator pane SIMULATOR_OPEN opened, or the
// person handed over (SIMULATOR_ASK), is the requester's alone, and
// SIMULATOR_TYPE needs the switch BROWSER_TYPE needs. The device belongs to no
// pane: other panes, the person's among them, may show the same one.
// A device is named by its udid or by its name, as `xcrun simctl list devices`
// shows them; a name or udid no device has, or a name several devices have,
// is BROWSER_REFUSED, naming the devices there are. Points are the device's
// own: its screen is "width" by "height" points as it is held, (0, 0) at the
// top left of what the pane shows, as SIMULATOR_LIST and SIMULATOR_SCREENSHOT
// give them. A "status" is what the pane shows: "live" (the screen is shown and
// takes touches), "looking" (picking a device), "booting", "shutting down",
// "not booted", "connecting", "not found", "no xcode" or "failed", with
// "problem" saying why for the last three. The actions on the device
// (SIMULATOR_SCREENSHOT, SIMULATOR_TAP, SIMULATOR_SWIPE, SIMULATOR_LONG_PRESS,
// SIMULATOR_TYPE, SIMULATOR_PRESS, and SIMULATOR_DEVICE but to boot it or shut
// it down) need a "live" screen, else BROWSER_FAILED, and points inside it,
// else BROWSER_REFUSED. A pane as SIMULATOR_LIST lists it, and as
// SIMULATOR_OPEN, SIMULATOR_DEVICE and SIMULATOR_SHOW answer with it:
//     {"simulator", "tab", "device", "udid", "status", "problem"?, "width"?,
//     "height"?, "orientation"?, "foldable"?, "posture"?, "front_app"?,
//     "home_screen"?, "appearance", "zoom", "yours": bool}
// "width" and "height" (points) and "orientation" ("portrait",
// "landscape_left", "portrait_upside_down" or "landscape_right") while it is
// live; "foldable" true for a device with a hinge, and then "posture"
// ("folded", "unfolded", "half_open" or "open") while it is live and known;
// "front_app", the name of the app in front, and "home_screen" true while its
// home screen shows, while either is known; "appearance" the one the pane gives
// the device ("unchanged", "auto", "dark" or "light"); "zoom" how the pane
// draws its screen ("fit", "point" or "pixel").
//   SIMULATOR_OPEN     {"pane"?: a terminal pane's session id, the requester's
//                      own when absent, "direction"?: "right" (default) or
//                      "down", "device"?} -> split that pane with a simulator
//                      pane showing that device, booted if it is shut down,
//                      else the one the window bar's simulator button picks;
//                      the new pane, as SIMULATOR_LIST lists it. It belongs to
//                      the requester. Answered once the pane is there, not
//                      once the device is booted.
//   SIMULATOR_LIST     {} -> {"panes": [a pane, ...]}, every simulator pane of
//                      every window.
//   SIMULATOR_CLOSE    {} -> {"closed": "pane" | "tab"}, as BROWSER_CLOSE. The
//                      device runs on.
//   SIMULATOR_ASK      {"reason"?} -> {"simulator", "tab", "device", "udid",
//                      "already": bool}, as BROWSER_ASK.
//   SIMULATOR_SCREENSHOT {} -> {"path", "width", "height", "point_width",
//                      "point_height"}: the frame the pane shows now, turned
//                      as the pane shows it, as a PNG in a folder of the app's
//                      own in the user's temp folder, "width" by "height"
//                      pixels, the screen being "point_width" by
//                      "point_height" points.
//   SIMULATOR_TAP      {"x", "y"} -> {}: a finger on the screen there, lifted
//                      50 ms later; answered once the device has it.
//   SIMULATOR_SWIPE    {"x1", "y1", "x2", "y2", "duration_ms"?: 0 to
//                      SIMULATOR_MAX_GESTURE_MS, default 300} -> {}: a finger
//                      dragged from the first point to the second.
//   SIMULATOR_LONG_PRESS {"x", "y", "duration_ms"?: 1 to
//                      SIMULATOR_MAX_GESTURE_MS, default 1000} -> {}: a
//                      finger held still there that long.
//   SIMULATOR_APPEARANCE {"appearance": "unchanged" | "auto" | "dark" |
//                      "light"} -> {"appearance", "given": bool}: the
//                      appearance the pane gives its device, as the pane's
//                      header button sets it and saved with the pane: "auto"
//                      follows the Mac's, "unchanged" leaves the device as it
//                      is. Given to the device at once while its screen is
//                      live ("given" true once the device has it,
//                      BROWSER_FAILED when it could not), else when it next
//                      is.
//   SIMULATOR_TYPE     {"text"?: 1 to SIMULATOR_TYPE_MAX_CHARS characters,
//                      "key"?: "return" | "tab" | "escape" | "backspace" |
//                      "delete" | "up" | "down" | "left" | "right",
//                      "times"?: with key, 1 to SIMULATOR_KEY_MAX_TIMES,
//                      default 1}, text or key or both -> {}: types text on
//                      the device's hardware keyboard, a key at a time as a
//                      U.S. keyboard types it, Shift held for capitals and the
//                      shifted symbols, "\n" (or "\r", or "\r\n") as Return
//                      and "\t" as Tab; then presses key that many times.
//                      Into whatever has the device's keyboard focus. Text
//                      with a character no key of that keyboard types is
//                      BROWSER_REFUSED, typing nothing. Answered once the
//                      device has every key.
//   SIMULATOR_PRESS    {"button": "home" | "lock" | "volume_up" |
//                      "volume_down" | "app_switcher"} -> {}: presses that
//                      button of the device and lets it go, as the pane's
//                      footer and header do; "lock" is the side button, and
//                      "app_switcher" the swipe up from the bottom edge, held,
//                      that shows the app switcher.
//   SIMULATOR_DEVICE   {"action": "shake" | "rotate_left" | "rotate_right" |
//                      "fold" | "half_open" | "open" | "boot" | "shut_down"}
//                      -> the pane, as SIMULATOR_LIST lists it, once done:
//                      the device shaken, turned a quarter to the left or the
//                      right, or for a device with a hinge folded, half open
//                      (90 degrees) or open (180 degrees), as the pane's
//                      buttons do; any of the last three on a device without
//                      a hinge is BROWSER_REFUSED. "boot" boots the device the
//                      pane shows, answered once it is booted (its screen
//                      comes up a moment later), or at once when it is.
//                      "shut_down" shuts it down, as the pane's device menu
//                      does, answered once it is; BROWSER_REFUSED while a
//                      simulator pane not the requester's shows it too.
//   SIMULATOR_SHOW     {"device"?, "zoom"?: "fit" | "point" | "pixel"}, one or
//                      both -> the pane, as SIMULATOR_LIST lists it: shows
//                      that device in the pane, booted if it is shut down, as
//                      the pane's device menu does, and draws its screen as
//                      large as the pane allows ("fit"), a point of the device
//                      to a point of the Mac's screen ("point") or a pixel to
//                      a pixel ("pixel"), as the pane's footer does. Neither
//                      changes the device's points.
//
// Simulator Sharing: an AI tool that wants a device another AI tool holds --
// the opener of the last simulator pane showing it, while an AI tool runs
// there -- borrows it for a while instead of booting another. The app keeps
// all of it: who holds, who borrows and who waits, the person's dialog, and
// the notices that tell the AI tools what happens (MSG_TAB_NOTICE). So it
// takes a daemon that granted the app CAP2_APP_NOTICE; with any other these
// actions open a pane as SIMULATOR_OPEN does, or say that CRT Plus has to be
// restarted fully. While a device is lent, the holder's simulator tools are
// BROWSER_FAILED {"error", "lent": true} in its panes showing it, and a
// refusal Simulator Sharing words whole carries "sharing": true: either is
// shown as it is, with no general words before it.
//   SIMULATOR_BORROW   {"pane"?, "direction"?, "device"?, "reason"?,
//                      "because_person_asked"?: bool, "person_said"?,
//                      "borrow"?: bool} -> a device nobody else holds: the new
//                      pane, as SIMULATOR_OPEN gives it; else {"share": a
//                      request, as SIMULATOR_SHARE_STATUS lists it}, its
//                      outcome told later in notices. The person is asked
//                      first, in a dialog, unless "because_person_asked" says
//                      they told the requester to, in "person_said"; then the
//                      holder. "borrow": from simulator_borrow, which is
//                      refused, not opened, without the notices.
//   SIMULATOR_SHARE_REPLY {"answer": "yes" | "no" | "wait", "minutes"?: 1 to
//                      SIMULATOR_SHARE_WAIT_MAX_MINUTES with "wait", "reason"?,
//                      "device"?} -> {"device", "udid", "answer", ...}: the
//                      holder's answer to the ask waiting for it.
//   SIMULATOR_SHARE_STATUS {} -> {"requests", "borrowed", "lent", "asks"}: what
//                      the requester waits for, borrows, lends and is asked.
//   SIMULATOR_RETURN   {"device"?} -> {"returned" | "withdrawn": device}: gives
//                      back a borrowed device, or leaves the line for one.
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
};

// How long a holder may ask a borrower to wait for its device, in minutes
// (SIMULATOR_SHARE_REPLY "wait").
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

// MSG_BROWSER_REQ's timeout_ms at most, and the timeout used when none is given;
// how much longer than timeout_ms the daemon waits before it answers
// BROWSER_TIMEOUT itself; and the most bytes of args and of a result.
inline constexpr uint32_t BROWSER_MAX_TIMEOUT_MS    = 60000;
inline constexpr uint32_t BROWSER_DEFAULT_TIMEOUT_MS = 10000;
inline constexpr uint32_t BROWSER_TIMEOUT_MARGIN_MS = 3000;
inline constexpr uint32_t BROWSER_MAX_ARGS          = 256 * 1024;
inline constexpr uint32_t BROWSER_MAX_RESULT        = 4 * 1024 * 1024;
// BROWSER_SCREENSHOT with full_page or selector: the most pixels a side of the
// PNG may have, the largest image AI tools take.
inline constexpr uint32_t BROWSER_SCREENSHOT_MAX_SIDE = 8000;
// BROWSER_VIEWPORT's width and height, in CSS pixels: from a narrow screen's
// width to past a 4K screen's.
inline constexpr uint32_t BROWSER_VIEWPORT_MIN_SIDE = 200;
inline constexpr uint32_t BROWSER_VIEWPORT_MAX_SIDE = 4000;
// BROWSER_UPLOAD: the most files one action sets, and their size together,
// which the app holds in memory while it hands them to the page.
inline constexpr uint32_t BROWSER_UPLOAD_MAX_FILES = 20;
inline constexpr uint32_t BROWSER_UPLOAD_MAX_BYTES = 50 * 1024 * 1024;
// SIMULATOR_SWIPE's and SIMULATOR_LONG_PRESS's duration_ms at most: well within
// BROWSER_DEFAULT_TIMEOUT_MS, with the device's confirmation after it.
inline constexpr uint32_t SIMULATOR_MAX_GESTURE_MS = 5000;
// SIMULATOR_TYPE's text at most, in characters, and its times: a key takes the
// device 80 ms, so both together are typed within BROWSER_MAX_TIMEOUT_MS.
inline constexpr uint32_t SIMULATOR_TYPE_MAX_CHARS = 500;
inline constexpr uint32_t SIMULATOR_KEY_MAX_TIMES = 100;

// MSG_TAB_ACTION_REQ action, and the args each takes. A name is a JSON string of
// at most TAB_OPEN_MAX_TITLE bytes of UTF-8 without control characters; an empty
// one gives back the automatic name, as Reset Tab Title and Reset Pane Name do.
//   TAB_ACTION_RENAME_TAB  {"name"}: the tab the target is in gets that name, as
//                          Rename Tab gives it: saved with the tab, sent in each
//                          of its panes' META. Result: {"name"}.
//   TAB_ACTION_RENAME_PANE {"name"}: the target pane gets that name, as Rename
//                          Pane gives it: only a pane of a split tab takes one
//                          (TAB_ACTION_FAILED otherwise); an empty name reaches
//                          any pane. Result: {"name"}.
// The app lets a helper name what it owns (TAB_ACTION_FACT_OWNS_TAB for a tab,
// TAB_ACTION_FACT_OWNS_PANE for a pane) and the tab or pane it runs in
// (TAB_ACTION_FACT_OWN_TAB, TAB_ACTION_FACT_OWN_PANE); any other only while the
// person's switch in Settings > AI lets AI tools name any tab or pane, else
// TAB_ACTION_NOT_YOURS.
enum TabAction : uint8_t {
    TAB_ACTION_RENAME_TAB  = 0x01,
    TAB_ACTION_RENAME_PANE = 0x02,
};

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

// How long the daemon waits for the Mac to answer a forwarded MSG_TAB_OPEN_REQ
// before answering TAB_OPEN_UNKNOWN itself. Opening a tab is immediate work, so
// this bounds an app that is busy rather than one that is slow.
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
    // For MSG_TAB_READ_ACK_REQ only. The app sends the first two, with the screen
    // as TAB_READ_OK carries it; TAB_READ_OK itself then means read but not cleared.
    TAB_READ_ACKNOWLEDGED = 0x06, // read, and the tab's badge is clear
    TAB_READ_QUESTION     = 0x07, // read; a question is on the screen, so nothing was cleared
    TAB_READ_NOT_OWNER    = 0x08, // (daemon) the asker's tab does not own that tab
    TAB_READ_TAB_CHANGED  = 0x09, // (daemon) the target no longer holds; no screen
};

// Scrollback a single read may include above the screen, and the most text it
// may return. A thousand lines of a wide terminal fits; a whole scrollback does
// not, and a caller that wants more reads again after acting on what it has.
inline constexpr uint16_t TAB_READ_MAX_HISTORY = 1000;
inline constexpr uint32_t TAB_READ_MAX_TEXT = 256 * 1024;
inline constexpr uint16_t TAB_READ_NO_CURSOR = 0xFFFF;

// MSG_TAB_PREFS flags.
inline constexpr uint8_t TAB_PREF_AI_MAY_TYPE = 0x01;
inline constexpr uint8_t TAB_PREF_NUDGE       = 0x02;
inline constexpr uint8_t TAB_PREF_AUTO_ANSWER = 0x04;
inline constexpr uint8_t TAB_PREF_AI_MAY_SEND = 0x08;
// Whether an AI tool may close tabs at all, and whether it may close tabs other
// than the ones it opened itself. Both off unless the person says so; turning the
// first on alone leaves it to its own tabs. The second is sent as the person
// saved it and counts only together with the first.
inline constexpr uint8_t TAB_PREF_AI_MAY_CLOSE     = 0x10;
inline constexpr uint8_t TAB_PREF_AI_MAY_CLOSE_ANY = 0x20;
// Whether a helper running OUTSIDE every CRT Plus tab -- an AI in another terminal,
// a script, any program the person runs -- may use the helper socket at all. Off:
// the socket answers only helpers whose process tree reaches one of its tabs. The
// socket's folder and a uid check already keep other users out; this keeps out the
// person's other programs, which could otherwise read every tab's screen.
inline constexpr uint8_t TAB_PREF_OUTSIDE_TOOLS    = 0x40;
// Whether an AI tool may change profiles and how panes look (MSG_PROFILE_REQ's
// ops that change something). Off unless the person says so; reading the
// profiles and a pane's look needs no switch.
inline constexpr uint8_t TAB_PREF_AI_PROFILES      = 0x80;
// MSG_TAB_PREFS' quiet wait (CAP2_QUIET_NOTICE): what the daemon waits without
// one, and the most it takes.
inline constexpr uint16_t TAB_QUIET_NOTICE_DEFAULT_SECS = 60;
inline constexpr uint16_t TAB_QUIET_NOTICE_MAX_SECS = 3600;
inline constexpr size_t TAB_AI_TOOL_MAX = 32;
inline constexpr size_t TAB_AI_ID_MAX = 128;
inline constexpr size_t TAB_LIST_TEXT_MAX = 256;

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
inline constexpr size_t TAB_HANDOVER_GROUP_MAX = 8;       // tabs in one MSG_TAB_HANDOVER_GROUP_REQ
inline constexpr int TAB_HANDOVER_DENY_COOLDOWN_MS = 60000; // the same tab asking again for the same tab

// A row's question is set apart from its list by a paragraph of the CLI's own:
// an explanation (Antigravity, Gemini CLI) or an MCP tool's arguments (Codex).
inline constexpr uint8_t TAB_RULE_SET_APART = 0x01;
// MSG_TAB_RULE_LIST only: the row is ticked, its checkbox in Settings > AI on.
inline constexpr uint8_t TAB_RULE_ENABLED = 0x02;
// MSG_TAB_RULES only: the daemon's answering by itself (TAB_PREF_AUTO_ANSWER)
// leaves this row out for a Claude Code box whose "(MCP)" row is in view
// (claude_mcp_tool_box in prompt_block.h): the person has turned off answering
// MCP tools' boxes in Settings > AI. A helper's own matching, and the check of
// MSG_TAB_KEYS, go on as before. A daemon or device from before this bit ignores
// it, as the AI bits below.
inline constexpr uint8_t TAB_RULE_NOT_MCP = 0x08;
// Bits 4-6 of the same flags byte name the AI a row is for, in MSG_TAB_RULES
// and MSG_TAB_RULE_LIST alike: TAB_AI_ANY (0) fits every tab, the others only a
// tab whose foreground program is that AI. A daemon or device from before these
// bits ignores them, so they never change what a row means there.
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
// Rows in MSG_TAB_RULE_LIST, ticked or not. The Mac ships a few rows and the
// person adds more one at a time, so this is far above any real list; a longer
// one is sent as its first TAB_RULE_LIST_MAX rows. A receiver checks the count
// against it before reserving anything.
inline constexpr size_t TAB_RULE_LIST_MAX = 256;
// A row's id in MSG_TAB_RULE_LIST, and the id MSG_TAB_RULE_SET and
// MSG_AUTO_ANSWER_PHRASE_SET name an item by. The Mac's ids are far shorter.
inline constexpr size_t TAB_RULE_ID_MAX = 64;

// A message is a status line or a short instruction; anything longer belongs
// in a file both tabs can read.
inline constexpr size_t TAB_MSG_MAX = 4096;

enum WindowControlAction : uint8_t {
    WINDOW_CONTROL_NEW_WINDOW = 0x01,
    WINDOW_CONTROL_NEW_TAB    = 0x02,
    WINDOW_CONTROL_CLOSE_WINDOW = 0x03,
    // Close a tab. [1B action][4B window_id][2B tab_index], optionally followed by
    // [36B session_id] naming a session in that tab, which then decides: a position
    // goes stale the moment an earlier tab closes. The daemon always sends it; a
    // paired device's tap, made on what the person can see, need not.
    // To an app that negotiated CAP2_CONTROL_ORIGIN, the daemon appends
    // [1B origin] (WindowControlOrigin) to CLOSE_TAB and CLOSE_PANE: CLOSE_TAB is
    // then 8 or 44 bytes, CLOSE_PANE 44. A remote client sends neither with it.
    // With CAP2_APP_TAB_CHECK as well, [36B tab_id] comes between the session id
    // and the origin: CLOSE_TAB is then 8 or 80 bytes, CLOSE_PANE 80.
    WINDOW_CONTROL_CLOSE_TAB    = 0x04,
    // Close ONE pane inside a tab. Unlike the actions above, the 7-byte
    // [action][window_id][tab_index] header cannot address a pane -- a tab holds
    // several, and the Mac's closeFocusedPane() would shut whichever pane happens
    // to be focused, which is not necessarily the one the user picked. So this
    // action appends the pane's session id:
    //     [1B action][4B window_id][2B tab_index][36B session_id]
    // Older peers reject the longer payload outright rather than mis-parsing it.
    WINDOW_CONTROL_CLOSE_PANE   = 0x05,
    // Move ONE pane out of its split into a tab of its own. Addressed the same
    // way as CLOSE_PANE, and for the same reason -- the 7-byte header cannot
    // name a pane:
    //     [1B action][4B window_id][2B tab_index][36B session_id]
    // Not destructive: the Mac drops the pane's local view and rebuilds it in a
    // new tab bound to the SAME daemon session, so the PTY is never closed.
    WINDOW_CONTROL_DETACH_PANE  = 0x06,
};

// The last byte of CLOSE_TAB and CLOSE_PANE to an app with CAP2_CONTROL_ORIGIN:
// who asked, set by the daemon from the way the request came.
enum WindowControlOrigin : uint8_t {
    WINDOW_CONTROL_FROM_DEVICE = 0x01,  // a person on a paired device: a remote's MSG_WINDOW_CONTROL_REQ
    WINDOW_CONTROL_FROM_HELPER = 0x02,  // an AI tool: MSG_TAB_CLOSE_REQ, past the daemon's guards
};

// MSG_WINDOW_CONTROL_REFUSED reason.
inline constexpr uint8_t WINDOW_CONTROL_REFUSED_LAST_WINDOW = 0x01;  // it would close the last tab of the last window
inline constexpr uint8_t WINDOW_CONTROL_REFUSED_TAB_CHANGED = 0x02;  // the session is not in the tab sent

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

// Write a length-prefixed string (2-byte LE length + UTF-8 bytes).
// Returns number of bytes written.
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

// Read a length-prefixed string. Returns false if not enough data.
// On success, sets *out and *out_len and returns true.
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

// The first TLV item tagged `tag` among the items of src[0..available): each is
// [1B tag][1B len][len bytes]. Items with other tags are skipped; an item whose
// len runs past `available` ends the search, as does a lone tag byte at the end.
// On success, sets *value and *value_len and returns true.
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

// An address MSG_BROWSER_PANES, MSG_REMOTE_BROWSER_REQ, MSG_WEB_SETTINGS,
// MSG_BROWSING_DATA and MSG_REMOTE_BROWSING_REQ carry:
// 1..REMOTE_BROWSER_URL_MAX bytes of printable ASCII without a space,
// that are "about:blank" or a web page's address: "http://" or "https://",
// the scheme in any case, then a user name and '@' if any, then a host, whose
// first byte is none of ":/?#@". No other kind: no file of the Mac's, no
// script, no data.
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

// A bookmark node's id, as MSG_BROWSING_DATA and MSG_REMOTE_BROWSING_REQ carry
// it: 1..BROWSING_ID_MAX bytes of 0-9, A-Z, a-z, '_' and '-'.
inline bool browsing_id_ok(const uint8_t *p, size_t len) {
    if (len == 0 || len > BROWSING_ID_MAX) return false;
    for (size_t i = 0; i < len; ++i) {
        const uint8_t c = p[i];
        if (!((c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || c == '_' || c == '-'))
            return false;
    }
    return true;
}

// A search engine key MSG_WEB_SETTINGS carries: 1..WEB_SEARCH_ENGINE_MAX bytes
// of a-z, 0-9 and '-'.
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
