#!/bin/bash
# Compile + run the APP-SIDE auto-answer detector unit check (synthetic grids).
#
# Unlike the session daemon's own tests (which exercise its byte-stream
# recognizer), this drives the emulator-grid detector
# qmltermwidget/lib/AutoAnswerDetector.cpp directly with synthetic visible-grid
# snapshots. It pins the behaviours that matter for the injection path:
#   * in a tab running Claude Code a known question with the pointer on its
#     once-only "Yes" is answered, and nothing else of the box is looked at: two
#     options or four, key hints or none, "Esc to cancel" or the lower-case "esc to cancel"
#     Claude Code draws since about 2.1.345 (the box read on the MacBook Pro on
#     2026-12-14, which went unanswered for that alone),
#   * the safety negatives still REJECT: an option 1 that is not exactly the
#     once-only "Yes" (a "don't ask again" or "allow all" grant), the pointer
#     resting on option 2, and a grid with no question prefix.
#
#   * an MCP tool's box shown twice in a row, the same row for row, is answered
#     twice: a block of output that leaves no known question on screen lets the
#     one-shot latch go, and a redraw of the box still waiting does not.
#
#   * a box is answered with the cursor at it, once it has been up for
#     kAutoAnswerFirstMs: a box an AI reproduces in its reply reads as a box,
#     but has the input box under it with the cursor there, and gets nothing.
#
#   * the recheck after an answer (KSession::aaRecheckSoon): a box, or another
#     AI's prompt, answered and still on screen, the same, is answered again a
#     second after the answer and every five seconds after that, on the recheck
#     only, never on a redraw; the prompt gone, or another in its place, ends
#     it. A box with the cursor at it has no last try, another AI's prompt gets
#     three answers in all. Over ssh too, a prompt answered with Enter before
#     its box's footer was drawn then taking another. KSession's timing is
#     simulated here, step by step, as it is written; the boxes the MacBook Pro
#     left waiting on 2026-12-15 are laid out from their text.
#
#   * the prompt path for the other AI programs (Codex, Gemini CLI, Copilot CLI,
#     Antigravity CLI): on the screens captured from each program in
#     dev-tests/prompt-screens (kept out of the repository; a missing capture is
#     skipped) the right phrase of that program matches with the pointer on
#     option 1, reading the phrase's once-only answer; nothing matches with the
#     pointer on option 2 or with a standing grant as option 1; and a Claude
#     Code phrase is not tried in a Codex tab.
#
#   * a remote login (ssh), where the AI on the far end is not known: a Claude
#     Code box is answered with Enter (a Windows/ConPTY one with blank rows under
#     it too), else another AI's captured prompt with Enter from that AI's
#     phrases, still only with the phrase on and the pointer on option 1; a
#     Claude Code box needs its key hints there, under the options, the box at
#     the bottom of the output and the cursor at it; a shell is neither an AI
#     nor a remote login, so it gets nothing.
#
#   * Claude Code's folder-trust question (detectClaudeTrustPrompt): the box as
#     2.1.318 drew it in a PTY matches with the pointer on "No, exit", and after
#     the Down with it on "Yes, I trust this folder" as the same box; a box that
#     lists what the folder sets up (hooks, MCP servers), the backstop's other
#     "No", numbered or extra options, one Esc pressed, anything between the
#     folder's path and the question, or anything drawn under it does not; and
#     neither the permission path nor the daemon's recogniser takes any of it.
#     claudeTrustStep, which decides every key of that answer: a Down only with
#     the pointer on "No, exit", Return only for the same box with the pointer
#     moved onto the yes within the step window (a look before the redraw looks
#     again), nothing after a key of the person's or while they type, one Up
#     when a decline would leave the pointer on the yes, the latch let go when
#     the question leaves the screen; and the keys' bytes in either cursor-key
#     mode.
#
# The detector is Qt (QString/QVector) plus shared/prompt_block.cpp, which the
# daemon uses too, so we link QtCore only.
# Usage: ./scripts/test-appaa-detector.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
DET="$SCRIPT_DIR/../qmltermwidget/lib/AutoAnswerDetector.cpp"
INC="$SCRIPT_DIR/../qmltermwidget/lib"

# Resolve the Qt framework dir (Homebrew qmake6, else a sensible default).
QT_LIBS="$(qmake6 -query QT_INSTALL_LIBS 2>/dev/null || true)"
[ -z "$QT_LIBS" ] && QT_LIBS="/opt/homebrew/lib"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
DRIVER="$TMP/test_appaa.cpp"
BIN="$TMP/test_appaa"

cat > "$DRIVER" <<'CPP'
#include "AutoAnswerDetector.h"
#include "prompt_block.h"
#include <QFile>
#include <QSet>
#include <QString>
#include <QVector>
#include <cstdio>
using namespace Konsole;
static int g_fail = 0;
static QVector<QString> grid(std::initializer_list<const char*> rows) {
    QVector<QString> v; for (const char *r : rows) v.append(QString::fromUtf8(r)); return v;
}
// wantOpt1 defaults to "Yes"; the workflow family declares "Yes, run it", so the
// expected label can no longer be hardcoded here.
static void expectMatch(const char *name, const QVector<QString> &rows, const char *wantVariant,
                        const char *wantOpt1 = "Yes") {
    AutoAnswerDiag diag; AutoAnswerMatch m = detectAutoAnswerPrompt(rows, &diag);
    const bool ok = m.matched && m.variantId == QString::fromLatin1(wantVariant)
                    && m.opt1Label == QString::fromLatin1(wantOpt1);
    std::printf("[%s] %s: matched=%d variant=%s opt1=\"%s\" qrow=%d lastrow=%d\n",
                ok ? "PASS" : "FAIL", name, m.matched, m.variantId.toUtf8().constData(),
                m.opt1Label.toUtf8().constData(), m.questionRow, m.lastRow);
    if (!ok) ++g_fail;
}
static void expectReject(const char *name, const QVector<QString> &rows, const char *wantFail) {
    AutoAnswerDiag diag; AutoAnswerMatch m = detectAutoAnswerPrompt(rows, &diag);
    bool ok = !m.matched;
    if (ok && wantFail && *wantFail) ok = diag.failReason.contains(QString::fromLatin1(wantFail));
    std::printf("[%s] %s: matched=%d failReason=\"%s\"\n", ok ? "PASS" : "FAIL", name,
                m.matched, diag.failReason.toUtf8().constData());
    if (!ok) ++g_fail;
}
static void expectTrue(const char *name, bool ok) {
    std::printf("[%s] %s\n", ok ? "PASS" : "FAIL", name);
    if (!ok) ++g_fail;
}
int main(int argc, char **argv) {
    // The MacBook Pro's waiting edit box (see mbp_edit_box_lowercase_key_hints).
    QVector<QString> mbpBox = grid({
        " Edit file",
        " notes.html",
        "(dashed rule)",
        " 6557            <p class=\"line\">old text</p>",
        " 6557            <p class=\"line\">new text</p>",
        "(dashed rule)",
        "",
        " Do you want to make this edit to notes.html?",
        " ❯ 1. Yes",
        "   2. Yes, and allow Claude to edit files in its ~/.claude folder for this session",
        "   3. No",
        " ↑ 4 more lines",
        " tab to amend · ctrl+x ctrl+k twice to stop background agents · esc to cancel",
        "",
        "",
    });
    mbpBox[2] = mbpBox[5] = QString(96, QChar(0x254C));
    // The captured NO-RULE two-option box (leading spaces = box indent).
    expectMatch("no_rule_proceed_N2", grid({
        " (some earlier output)",
        " Do you want to proceed?",
        " ❯ 1. Yes",
        "   2. No",
        "",
        " Esc to cancel · Tab to amend · ctrl+e to explain",
    }), "claude.bash.proceed");
    // Four options (Claude Code 2.1.28x): option 1 is what is answered, and
    // the number of options is not looked at.
    expectMatch("proceed_four_options", grid({
        " Do you want to proceed?",
        " ❯ 1. Yes",
        "   2. Yes, and don't ask again for touch commands in /tmp/",
        "   3. Yes, allow all edits during this session",
        "   4. No, and tell Claude what to do differently",
        "",
        " Esc to cancel · Tab to amend",
    }), "claude.bash.proceed");
    // ...but the pointer must still be on option 1, and only there.
    expectReject("proceed_four_options_pointer_on_2", grid({
        " Do you want to proceed?",
        "   1. Yes",
        " ❯ 2. Yes, and don't ask again for touch commands in /tmp/",
        "   3. Yes, allow all edits during this session",
        "   4. No, and tell Claude what to do differently",
        "",
        " Esc to cancel · Tab to amend",
    }), "pointer");
    // A RULED box still matches.
    expectMatch("ruled_edit_N3", grid({
        " ────────────────",
        " Do you want to make this edit to main.cpp?",
        " ❯ 1. Yes",
        "   2. Yes, allow all edits during this session",
        "   3. No, and tell Claude what to do differently",
        " Esc to cancel · Tab to amend",
    }), "claude.edit");
    // Claude Code's dynamic-workflow confirmation. Option 1 is "Yes, run it",
    // not a bare "Yes" -- the case that made rule (5) a PREFIX test. Regression
    // guard: this box was silently unmatchable and every workflow prompt was
    // declined while running heavy work.
    expectMatch("workflow_yes_run_it", grid({
        " Run a dynamic workflow?",
        " ❯ 1. Yes, run it",
        "   2. View raw script",
        "   3. No",
        " Esc to cancel · Tab to amend",
    }), "claude.workflow", "Yes, run it");
    // REAL field shape (screenshot 2026-08-25): a description block AND a decoy
    // "1./2./3." phases list sit between the question and the real options. The
    // decoy carries no pointer; the real option 1 does.
    expectMatch("workflow_with_description_and_decoy", grid({
        " Run a dynamic workflow?",
        "",
        "   | Adversarially verify the diagnosis that disabling NCSI probing",
        "",
        " This dynamic workflow will spin up multiple subagents across the following phases:",
        "   1. Refute — independent skeptics try to kill the NCSI conclusion",
        "   2. Alternatives — hunt for causes the diagnosis missed",
        "   3. Synthesize — weigh verdicts",
        "",
        " Dynamic workflows can use a lot of tokens quickly by running many subagents.",
        "",
        " ❯ 1. Yes, run it",
        "   2. View raw script",
        "   3. No",
        "",
        " Esc to cancel · Tab to amend",
    }), "claude.workflow", "Yes, run it");
    // Option 1 has to read exactly the once-only "Yes": a standing grant there
    // is never taken, wrapped or not. (Rows under option 1 are not read.)
    expectReject("neg_opt1_dont_ask_again", grid({
        " Do you want to proceed?",
        " ❯ 1. Yes, and don't ask again for touch commands in /tmp/",
        "   2. No",
        " Esc to cancel · Tab to amend",
    }), "opt1_label");
    expectReject("neg_opt1_allow_all_edits", grid({
        " Do you want to make this edit to main.cpp?",
        " ❯ 1. Yes, allow all edits during this session",
        "   2. No",
        " Esc to cancel · Tab to amend",
    }), "opt1_label");
    expectReject("neg_workflow_opt1_bare_yes", grid({
        " Run a dynamic workflow?",
        " ❯ 1. Yes",
        "   2. No",
        " Esc to cancel · Tab to amend",
    }), "opt1_label");
    // NEGATIVE: pointer resting on option 2.
    expectReject("neg_pointer_on_2", grid({
        " Do you want to proceed?",
        "   1. Yes",
        " ❯ 2. No",
        " Esc to cancel · Tab to amend",
    }), "pointer");
    // NEGATIVE: no question prefix anywhere.
    expectReject("neg_no_question", grid({
        " just some terminal output",
        " ❯ 1. Yes",
        "   2. No",
        " Esc to cancel · Tab to amend",
    }), "");

    // --- Cross-prompt collision regression (the app-latch miss this fixes) ------
    // Box A and Box B approve DIFFERENT commands, but Bash renders the IDENTICAL
    // generic two-option text for both ("Do you want to proceed?/1.Yes/2.No"). The
    // driver's one-shot latch (ksession.cpp) keys on regionHash and suppresses a
    // re-fire while the hash is unchanged; if A and B collide, B is wrongly
    // suppressed and hangs (never gets its answer). regionHash now folds in the
    // command-context rows ABOVE the question, so A and B get distinct hashes.
    // Rows mirror the real captured cases (§1.7 checklist vs SMB-provisioning commit).
    QVector<QString> boxA = grid({
        "   Run §1.7 verification checklist",
        "   ./verify.sh --section 1.7",
        " Do you want to proceed?",
        " ❯ 1. Yes",
        "   2. No",
        " Esc to cancel · Tab to amend · ctrl+e to explain",
    });
    QVector<QString> boxB = grid({
        "   Commit Part 1 SMB provisioning",
        "   Command too long for parsing",
        " Do you want to proceed?",
        " ❯ 1. Yes",
        "   2. No",
        " Esc to cancel · Tab to amend · ctrl+e to explain",
    });
    // Case 1 & 2 at the detector level: BOTH boxes structurally match and fire.
    expectMatch("collision_boxA", boxA, "claude.bash.proceed");
    expectMatch("collision_boxB", boxB, "claude.bash.proceed");
    {
        // Mechanism: distinct commands -> distinct regionHash (what stops the latch
        // from suppressing B). Before the fix these were byte-identical -> collision.
        AutoAnswerMatch a = detectAutoAnswerPrompt(boxA);
        AutoAnswerMatch b = detectAutoAnswerPrompt(boxB);
        bool ok = a.matched && b.matched && a.regionHash != b.regionHash;
        std::printf("[%s] collision_distinct_hash: A=0x%08x B=0x%08x (must differ)\n",
                    ok ? "PASS" : "FAIL", (unsigned)a.regionHash, (unsigned)b.regionHash);
        if (!ok) ++g_fail;
    }
    // Simulate the driver's one-shot latch EXACTLY (ksession.cpp runAutoAnswerScan:
    // a match with a NEW regionHash fires + engages the latch; a match whose hash ==
    // the latched hash is suppressed; a no-match releases the latch) so the two
    // scenarios test the real end-to-end suppression, not just the hash values.
    // block() is the release between scans for Claude Code in the tab (the
    // receivedData handler in KSession::setAutoAnswerEnabled): a block of output
    // after which no known question is on screen.
    // feed() is runAutoAnswerScan for Claude Code in the tab as output starts
    // it, the box up for kAutoAnswerFirstMs (ClaudeTabClock has that wait). Its
    // cursor argument is the emulator's.
    struct Latch { bool active = false; quint32 hash = 0;
        bool feed(const QVector<QString> &g, int cursorRow) {   // returns: would this scan inject the answer?
            AutoAnswerMatch m = detectAutoAnswerPrompt(g);
            if (!m.matched) { active = false; hash = 0; return false; }
            if (!autoAnswerCursorAtPrompt(g, m.questionRow, m.lastRow, cursorRow, false)) return false;
            if (m.mcpTool && !autoAnswerMcp()) return false;    // an MCP tool's box, with its switch off
            if (active && hash == m.regionHash) return false;   // latched -> suppressed
            active = true; hash = m.regionHash; return true;    // transition -> fire
        }
        void block(const QVector<QString> &g) {
            if (active && autoAnswerQuestionGone(g)) { active = false; hash = 0; }
        }
    };
    {   // Case 1 -> 2 end to end: A fires + latches; B (different command) arrives
        // with NO intervening no-match scan and MUST still fire (distinct hash).
        Latch L;
        bool fA = L.feed(boxA, 3);   // the cursor where Claude Code parks it: the pointed option's row
        bool fB = L.feed(boxB, 3);
        bool ok = fA && fB;
        std::printf("[%s] collision_A_then_B_both_fire: A_fired=%d B_fired=%d\n",
                    ok ? "PASS" : "FAIL", fA, fB);
        if (!ok) ++g_fail;
    }
    {   // Case 3 repaint guard: the SAME box A fed twice in a row -> exactly one
        // fire (the identical repaint is suppressed), proving context-inclusion
        // did NOT break same-box dedup.
        Latch L;
        bool fA1 = L.feed(boxA, 3);
        bool fA2 = L.feed(boxA, 3);
        bool ok = fA1 && !fA2;
        std::printf("[%s] repaint_A_dedups_to_one_fire: A1_fired=%d A2_fired=%d\n",
                    ok ? "PASS" : "FAIL", fA1, fA2);
        if (!ok) ++g_fail;
    }

    // --- The box the MacBook Pro left waiting (Claude Code 2.1.346, 2026-12-14) ---
    // Read with read_pane from the live tab, 96 columns wide: the key hints in
    // lower case with "esc to cancel" last, and "↑ 4 more lines" under the
    // options. Every box of a Claude Code started after that update was turned
    // down for want of a capital E (DECLINE no_variant_matched failed=footer,
    // 401 of them that day). The diff over the box is replaced by generic lines
    // and the file's name by notes.html; the box's rows are as read.
    expectMatch("mbp_edit_box_lowercase_key_hints", mbpBox, "claude.edit");
    {
        Latch L;
        const bool f1 = L.feed(mbpBox, 8);   // the cursor where it was read: the pointed row
        const bool f2 = L.feed(mbpBox, 8);
        expectTrue("mbp_edit_box_answered_once", f1 && !f2);
    }

    // --- The recheck after an answer (KSession::aaRecheckSoon) ---
    // Twice on the MacBook Pro on 2026-12-15 Claude Code took no "1" sent as its
    // box was drawn (17 ms after it matched, once), and the box then waited,
    // latched, with no second try. Now the screen is looked at again
    // kAutoAnswerRecheckFirstMs after an answer and kAutoAnswerRecheckMs after
    // each later one, and the box answered, still there, the same, the cursor at
    // it, gets Enter again, with no last try; the box gone, or another in its
    // place, ends it.
    // The two boxes are laid out from their text as read on that screen, not
    // cell for cell; the command is a stand-in.
    const QVector<QString> mbpBashBox = grid({
        " Bash command · from the bob-ios-engineer agent",
        "",
        "   cp notes/a.txt notes/b.txt",
        "",
        " Do you want to proceed?",
        " ❯ 1. Yes",
        "   2. Yes, and don't ask again for: cp *",
        "   3. Yes, and switch to auto mode",
        "   4. No",
        "",
        " tab to amend · ctrl+x ctrl+k twice to stop background agents · esc to cancel",
    });
    const QVector<QString> mbpVariableBox = grid({
        " Bash command",
        "",
        "   cp \"$SRC\" notes/b.txt",
        "",
        " A variable in this command can't be checked before it runs",
        "",
        " Do you want to proceed?",
        " ❯ 1. Yes",
        "   2. Yes, and switch to auto mode",
        "   3. No",
        "",
        " tab to amend · ctrl+x ctrl+k twice to stop background agents · esc to cancel",
    });
    // What Claude Code draws once it has the answer: the box gone.
    const QVector<QString> mbpAnswered = grid({
        " ⏺ Bash(cp notes/a.txt notes/b.txt)",
        "   ⎿  (No output)",
        "",
        " > ",
    });
    expectMatch("mbp_bash_box_four_options", mbpBashBox, "claude.bash.proceed");
    {
        const AutoAnswerMatch v = detectAutoAnswerPrompt(mbpVariableBox);
        std::printf("    variable box: matched=%d variant=%s\n", v.matched, v.variantId.toUtf8().constData());
        expectTrue("mbp_variable_box_matches", v.matched && v.opt1Label == QStringLiteral("Yes"));
    }
    expectTrue("recheck_delays_1s_then_5s",
               autoAnswerRecheckDelayMs(1) == 1000 && autoAnswerRecheckDelayMs(2) == 5000
               && autoAnswerRecheckDelayMs(3) == 5000 && autoAnswerRecheckDelayMs(1000) == 5000);
    // A tab running Claude Code through time, as KSession runs it: each block of
    // output lets the latch go when no known question is left (block), then is
    // scanned; a box not answered yet is answered once it has been up for
    // kAutoAnswerFirstMs with the cursor at it, a timer scanning then; the
    // recheck timer's scan answers the box latched again with the cursor at it,
    // and when it sent nothing with a box still latched, comes again
    // kAutoAnswerRecheckMs later. `sends` holds the milliseconds at which an
    // answer went. A Shown is the screen from `at` on and the cursor's row in it.
    struct Shown { int at = 0; QVector<QString> rows; int cursorRow = -1; };
    struct ClaudeTabClock {
        bool active = false; quint32 hash = 0; int sent = 0; int timerAt = -1;
        int seenAt = -1, firstAt = -1; quint32 seenHash = 0;
        QVector<int> sends;
        void scan(const Shown &s, int now, bool recheckDue) {
            const AutoAnswerMatch m = detectAutoAnswerPrompt(s.rows);
            if (!m.matched) { active = false; hash = 0; seenAt = -1; return; }
            if (!autoAnswerCursorAtPrompt(s.rows, m.questionRow, m.lastRow, s.cursorRow, false)) { seenAt = -1; return; }
            if (active && hash == m.regionHash) {
                if (recheckDue) {
                    ++sent; sends.append(now); timerAt = now + autoAnswerRecheckDelayMs(sent);
                }
                return;
            }
            if (seenAt < 0 || seenHash != m.regionHash) { seenAt = now; seenHash = m.regionHash; }
            if (now - seenAt < kAutoAnswerFirstMs) {
                if (firstAt < 0) firstAt = seenAt + kAutoAnswerFirstMs;
                return;
            }
            seenAt = -1;
            active = true; hash = m.regionHash; sent = 1; sends.append(now);
            timerAt = now + autoAnswerRecheckDelayMs(sent);
        }
        void run(const QVector<Shown> &output, int until) {
            Shown shown;
            int next = 0;
            for (int now = 0; now <= until; ++now) {
                while (next < output.size() && output.at(next).at == now) {
                    shown = output.at(next++);
                    if (active && autoAnswerQuestionGone(shown.rows)) { active = false; hash = 0; }
                    scan(shown, now, false);
                }
                if (firstAt == now) {
                    firstAt = -1;
                    scan(shown, now, false);
                }
                if (timerAt == now) {
                    timerAt = -1;
                    scan(shown, now, true);
                    if (timerAt < 0 && active) timerAt = now + kAutoAnswerRecheckMs;
                }
            }
        }
    };
    auto sendsAre = [](const QVector<int> &got, std::initializer_list<int> want) {
        QString s;
        for (int t : got) s += QString::number(t) + QLatin1Char(' ');
        std::printf("    sends at: %s\n", s.toUtf8().constData());
        return got == QVector<int>(want);
    };
    // The cursor while these boxes wait: on the pointed option 1, rows 5 and 7,
    // where Claude Code has it; with the box gone, in the input box.
    {   // The 07:35 box: the answer lost, the box still there half a minute on.
        ClaudeTabClock tab;
        tab.run({{0, mbpBashBox, 5}}, 30000);
        expectTrue("recheck_box_left_waiting_answered_again_every_5s_no_last_try",
                   sendsAre(tab.sends, {300, 1300, 6300, 11300, 16300, 21300, 26300}));
    }
    {   // The answer taken: the box gone 40 ms later, nothing more is sent.
        ClaudeTabClock tab;
        tab.run({{0, mbpBashBox, 5}, {340, mbpAnswered, 3}}, 12000);
        expectTrue("recheck_box_answered_no_second_answer",
                   sendsAre(tab.sends, {300}) && !tab.active && tab.timerAt < 0);
    }
    {   // Redraws of the box waiting send nothing; only the recheck does.
        ClaudeTabClock tab;
        tab.run({{0, mbpBashBox, 5}, {200, mbpBashBox, 5}, {700, mbpBashBox, 5}}, 1299);
        expectTrue("recheck_redraws_alone_send_nothing", sendsAre(tab.sends, {300}));
    }
    {   // Gone before it was up long enough: an Enter then would go to the input box.
        ClaudeTabClock tab;
        tab.run({{0, mbpBashBox, 5}, {299, mbpAnswered, 3}}, 12000);
        expectTrue("first_answer_not_sent_to_a_box_just_gone", sendsAre(tab.sends, {}));
    }
    {   // The box drawn before the cursor is at it: the wait starts with the cursor.
        ClaudeTabClock tab;
        tab.run({{0, mbpBashBox, -1}, {400, mbpBashBox, 5}}, 1000);
        expectTrue("first_answer_waits_for_the_cursor", sendsAre(tab.sends, {700}));
    }
    {   // Another box in the place of one not answered yet, no screen without a
        // box between them: the wait starts again with it.
        // (scripts/test-appaa-ksession.sh runs this through KSession itself.)
        ClaudeTabClock tab;
        tab.run({{0, mbpBashBox, 5}, {150, mbpVariableBox, 7}}, 1000);
        expectTrue("first_answer_waits_for_the_box_in_its_place", sendsAre(tab.sends, {450}));
    }
    {   // 07:59: the first box answered by hand, the next one's answer lost too.
        // Its own rechecks start over, a second after its answer.
        ClaudeTabClock tab;
        tab.run({{0, mbpBashBox, 5}, {30, mbpAnswered, 3}, {60, mbpVariableBox, 7}}, 7000);
        expectTrue("recheck_next_box_answered_then_rechecked_from_its_own_answer",
                   sendsAre(tab.sends, {360, 1360, 6360}));
    }
    {   // Another box in the place of the one answered: answered as a new box,
        // and the first one's rechecks end.
        ClaudeTabClock tab;
        tab.run({{0, mbpBashBox, 5}, {500, mbpVariableBox, 7}, {900, mbpAnswered, 3}}, 7000);
        expectTrue("recheck_other_box_in_its_place_ends_the_first_ones_rechecks",
                   sendsAre(tab.sends, {300, 800}) && !tab.active);
    }
    {
        // The same box in a taller pane: a blank row in place of "↑ 4 more lines".
        QVector<QString> tall = mbpBox;
        tall[11] = QString();
        expectMatch("mbp_edit_box_tall_pane", tall, "claude.edit");
    }
    expectMatch("proceed_box_lowercase_key_hints", grid({
        " Do you want to proceed?",
        " ❯ 1. Yes",
        "   2. Yes, and don't ask again for touch commands in /tmp/",
        "   3. No",
        "",
        " tab to amend · ctrl+e to explain · esc to cancel",
    }), "claude.bash.proceed");
    {
        // Key hints are not looked at in a tab running Claude Code; in a remote
        // login they have to be there.
        const QVector<QString> bare = grid({
            " Do you want to proceed?",
            " ❯ 1. Yes",
            "   2. No",
        });
        expectMatch("box_without_key_hints_answered_in_claude_tab", bare, "claude.bash.proceed");
        AutoAnswerDiag diag;
        const AutoAnswerMatch m = detectAutoAnswerPrompt(bare, &diag, true);
        expectTrue("box_without_key_hints_not_answered_in_remote_login",
                   !m.matched && diag.failReason == QStringLiteral("footer"));
    }

    // --- An MCP tool's box, shown twice in a row ------------------------------
    // Screens read from Claude Code 2.1.326 at 140x12. Two background agents
    // called one MCP tool, so its box came twice, the same row for row: one
    // regionHash. Between the two the screen held no box for 74 ms of output
    // (15 ms for two parallel calls), never the 400 ms of quiet a scan waits
    // for, so no scan saw it and the second box read as the one already
    // answered, latched for as long as it waited.
    {
        QVector<QString> mcpBox = grid({
            "(dashed rule)",
            " About the fixture_crash_reports — Get Crash Report Summar… Tool:",
            " │ Use this to read a summary report from the fixture service. The result adds up the number of events and the number of affected",
            " │ users, grouped by a dimension that fits the report. Agents must call this tool only when the person asks for a report, and must not…",
            " (ctrl+o to expand description)",
            "",
            " Do you want to proceed?",
            " ❯ 1. Yes",
            "   2. No",
            "",
            " Esc to cancel · Tab to amend · ctrl+x ctrl+k twice to stop background agents",
            "",
        });
        mcpBox[0] = QString(140, QChar(0x254C));   // the dashed rule of the tool's card
        // The first screen after the answer: the box is gone, the next not drawn yet.
        QVector<QString> between = grid({
            "✻ Waiting for 2 background agents to finish",
            "",
            "(rule)",
            "❯ ",
            "(rule)",
            "", "", "", "", "", "", "",
        });
        between[2] = QString(140, QChar(0x2500));
        between[4] = QString(111, QChar(0x2500));

        expectMatch("mcp_box_background_agents", mcpBox, "claude.bash.proceed");
        expectTrue("mcp_question_gone_between_the_boxes", autoAnswerQuestionGone(between));
        expectTrue("mcp_question_not_gone_while_shown", !autoAnswerQuestionGone(mcpBox));
        expectTrue("question_gone_needs_a_screen", !autoAnswerQuestionGone(QVector<QString>()));
        {
            // The cursor is on "❯ 1. Yes" (row 7) for each box, as read.
            Latch L;
            const bool f1 = L.feed(mcpBox, 7);
            L.block(between);
            const bool f2 = L.feed(mcpBox, 7);
            expectTrue("mcp_same_box_twice_both_answered", f1 && f2);
        }
        {
            // A redraw of the box still waiting keeps the latch: one answer.
            Latch L;
            const bool f1 = L.feed(mcpBox, 7);
            L.block(mcpBox);
            const bool f2 = L.feed(mcpBox, 7);
            expectTrue("mcp_box_redrawn_answered_once", f1 && !f2);
        }
        {
            // A question an AI quotes in its output is a question on screen: the
            // latch waits for a scan, as before.
            const QVector<QString> quoted = grid({
                "⏺ The box read:",
                "",
                "  Do you want to proceed?",
                "  1. Yes",
                "  2. No",
                "",
                "❯ ",
            });
            Latch L;
            const bool f1 = L.feed(mcpBox, 7);
            L.block(quoted);
            expectTrue("question_in_output_keeps_the_latch", f1 && L.active);
        }
        {
            // NEGATIVE in a remote login only: the box's text as output, with no
            // key hints under it. (In a tab running Claude Code it is answered:
            // key hints are not looked at there.)
            AutoAnswerDiag diag;
            const AutoAnswerMatch m = detectAutoAnswerPrompt(grid({
                "⏺ About the fixture_crash_reports — Get Crash Report Summar… Tool:",
                "  │ Use this to read a summary report from the fixture service.",
                "  (ctrl+o to expand description)",
                "",
                "  Do you want to proceed?",
                "  ❯ 1. Yes",
                "    2. No",
                "",
                "❯ ",
            }), &diag, true);
            expectTrue("neg_remote_mcp_text_as_output",
                       !m.matched && diag.attempts.contains(QStringLiteral("claude.bash.proceed:footer")));
        }
        // NEGATIVE: the pointer on option 2.
        expectReject("neg_mcp_pointer_on_no", grid({
            " (ctrl+o to expand description)",
            "",
            " Do you want to proceed?",
            "   1. Yes",
            " ❯ 2. No",
            "",
            " Esc to cancel · Tab to amend · ctrl+x ctrl+k twice to stop background agents",
        }), "pointer");
        // A short tool name gets the standing grant as option 2; option 1 stays the
        // one-off Yes (read at 120x40, the folder shortened).
        const QVector<QString> mcpThree = grid({
            " Tool use",
            " fixture — Get Report Tool: (MCP)",
            "",
            " About the fixture — Get Report Tool:",
            " │ Use this to read a summary report from the fixture service. The result adds up the number of events and the",
            " │ number of affected users, grouped by a dimension that fits the report. Agents must call this tool only when the…",
            " (ctrl+o to expand description)",
            "",
            " Do you want to proceed?",
            " ❯ 1. Yes",
            "   2. Yes, and don't ask again for fixture — Get Report commands in /work/project",
            "   3. No",
            "",
            " Esc to cancel · Tab to amend",
        });
        expectMatch("mcp_box_three_options", mcpThree, "claude.bash.proceed");
        // NEGATIVE: the pointer on the standing grant.
        QVector<QString> onGrant = mcpThree;
        onGrant[9] = QStringLiteral("   1. Yes");
        onGrant[10] = QStringLiteral(" ❯ 2. Yes, and don't ask again for fixture — Get Report commands in /work/project");
        expectReject("neg_mcp_pointer_on_dont_ask_again", onGrant, "pointer");

        // --- The switch for MCP tools' boxes (Settings > AI) ---------------------
        // Claude Code writes "(MCP)" after the tool's name in the box. With the
        // switch off such a box is left to the person; a box for any other tool
        // is answered as before. In a short window that row can be scrolled out
        // of view (mcpBox, read at 140x12): the box then reads as any other.
        expectTrue("mcp_marker_read", detectAutoAnswerPrompt(mcpThree).mcpTool);
        expectTrue("mcp_marker_scrolled_off", !detectAutoAnswerPrompt(mcpBox).mcpTool);
        expectTrue("bash_box_not_mcp", !detectAutoAnswerPrompt(boxA).mcpTool);
        // A Bash box whose rule closes it off from a finished MCP call in the
        // transcript over it: that call's "(MCP)" is not the box's.
        QVector<QString> bashUnderMcpCall = grid({
            "⏺ fixture — Get Report Tool: (MCP)",
            "  ⎿  done",
            "(rule)",
            " Bash command",
            "",
            "   ls -la",
            "   List the files",
            "",
            " Do you want to proceed?",
            " ❯ 1. Yes",
            "   2. No",
            "",
            " Esc to cancel · Tab to amend",
        });
        bashUnderMcpCall[2] = QString(120, QChar(0x2500));
        {
            const AutoAnswerMatch m = detectAutoAnswerPrompt(bashUnderMcpCall);
            expectTrue("bash_box_under_mcp_call_not_mcp", m.matched && !m.mcpTool);
        }
        expectTrue("mcp_switch_on_by_default", autoAnswerMcp());
        {
            setAutoAnswerMcp(false);
            Latch L;
            expectTrue("mcp_box_switch_off_declined", !L.feed(mcpThree, 9));
            Latch B;
            expectTrue("bash_box_switch_off_answered", B.feed(boxA, 3));
            Latch S;
            expectTrue("mcp_box_marker_scrolled_off_switch_off_answered", S.feed(mcpBox, 7));
            setAutoAnswerMcp(true);
            Latch L2;
            expectTrue("mcp_box_switch_on_answered", L2.feed(mcpThree, 9));
        }
        {
            // The daemon's answering by itself reads the screen as text and finds
            // the list with find_prompt; the marker is looked for over that list.
            QString screen;
            for (const QString &r : mcpThree) screen += r + QLatin1Char('\n');
            PromptBlock block;
            const std::string text = screen.toStdString();
            expectTrue("mcp_marker_over_prompt_block",
                       find_prompt(text, block) && claude_mcp_tool_box(text, block.first_line));
            QString bash;
            for (const QString &r : bashUnderMcpCall) bash += r + QLatin1Char('\n');
            PromptBlock bashBlock;
            const std::string bashText = bash.toStdString();
            expectTrue("bash_prompt_block_not_mcp",
                       find_prompt(bashText, bashBlock) && !claude_mcp_tool_box(bashText, bashBlock.first_line));
        }
    }

    // --- A box quoted in a reply, in a tab running Claude Code ------------------
    // A reply that reproduces a box row for row leaves the cursor in the input
    // box under the reply. That box reads as a box, but the cursor is not
    // at it, so nothing is sent for as long as the reply is on screen: it would
    // go to the input box. Screens read from Claude Code 2.1.326 at 120x40.
    {
        // Asked for the box's lines, the AI replied with them; the cursor is in
        // the input box, row 19.
        QVector<QString> reply = grid({
            " ▐▛███▛█   Claude Code v2.1.326",
            "▝▜██████▀  Haiku 5.5",
            " ▝▝   ▝▝   ~/work",
            "",
            "",
            "❯ Reply in plain text with exactly these lines and nothing else: The box read: then an empty line then Do you want to",
            "  proceed? then ❯ 1. Yes then   2. No then an empty line then Esc to cancel · Tab to amend",
            "",
            "⏺ The box read:",
            "",
            "  Do you want to proceed?",
            "  ❯ 1. Yes",
            "    2. No",
            "",
            "  Esc to cancel · Tab to amend",
            "",
            "✻ Churned for 1s · done 4:02 PM",
            "",
            "(rule)",
            "❯ ",
            "(rule)",
            "  ⏸ manual mode on · ? for shortcuts · ← for agents                                                 ◐ medium · /effort",
        });
        reply[18] = reply[20] = QString(120, QChar(0x2500));
        while (reply.size() < 40) reply.append(QString());
        expectMatch("reply_quoting_a_box_reads_as_a_box", reply, "claude.bash.proceed");
        {
            Latch L;
            const bool f1 = L.feed(reply, 19);
            const bool f2 = L.feed(reply, 19);
            expectTrue("reply_quoting_a_box_not_answered", !f1 && !f2);
        }
        {
            // Half a minute with the reply on screen, then a draft of the
            // person's under it.
            QVector<QString> draft = reply;
            draft[19] = QString::fromUtf8("❯ and then");
            ClaudeTabClock tab;
            tab.run({{0, reply, 19}, {8000, draft, 19}}, 30000);
            expectTrue("reply_quoting_a_box_over_a_draft_never_answered", sendsAre(tab.sends, {}) && !tab.active);
        }
        // A real edit box under such a reply; the cursor is on "❯ 1. Yes", row 32.
        QVector<QString> edit = grid({
            " ▐▛███▛█   Claude Code v2.1.326",
            "▝▜██████▀  Haiku 5.5",
            " ▝▝   ▝▝   ~/work",
            "",
            "",
            "❯ Reply in plain text with exactly these lines and nothing else: The box read: then an empty line then Do you want to",
            "  proceed? then ❯ 1. Yes then   2. No then an empty line then Esc to cancel · Tab to amend",
            "",
            "⏺ The box read:",
            "",
            "  Do you want to proceed?",
            "  ❯ 1. Yes",
            "    2. No",
            "",
            "  Esc to cancel · Tab to amend",
            "",
            "✻ Cogitated for 1s · done 4:07 PM",
            "",
            "❯ Use the Edit tool to replace the word hello with world in edit-me.txt in the current folder. Do nothing else.",
            "",
            "  Read 1 file (ctrl+o to expand)",
            "",
            "⏺ Update(edit-me.txt)",
            "",
            "(rule)",
            " Edit file",
            " edit-me.txt",
            "(dashed rule)",
            " 1 -hello",
            " 1 +world",
            "(dashed rule)",
            " Do you want to make this edit to edit-me.txt?",
            " ❯ 1. Yes",
            "   2. Yes, and switch to accept edits (auto-approve file edits and common file commands) for this session (shift+tab)",
            "   3. No",
            "",
            " Esc to cancel · Tab to amend",
        });
        edit[24] = QString(120, QChar(0x2500));
        edit[27] = edit[30] = QString(120, QChar(0x254C));
        while (edit.size() < 40) edit.append(QString());
        expectMatch("edit_box_under_a_quoted_box", edit, "claude.edit");
        {
            Latch L;
            expectTrue("edit_box_answered", L.feed(edit, 32));
        }
        {
            // The real box drawn under the quoted one is another box: answered.
            Latch L;
            const bool f1 = L.feed(reply, 19);
            const bool f2 = L.feed(edit, 32);
            expectTrue("quoted_box_then_real_box_only_the_real_one_answered", !f1 && f2);
        }
        {
            // ...and, left waiting, again on its own rechecks.
            ClaudeTabClock tab;
            tab.run({{0, reply, 19}, {500, edit, 32}}, 12000);
            expectTrue("recheck_real_box_under_a_quoted_one_answered_again",
                       sendsAre(tab.sends, {800, 1800, 6800, 11800}));
        }
    }

    // --- Claude Code's folder-trust question ------------------------------------
    // The rows Claude Code 2.1.318 drew in a 40x85 PTY (the bytes are the remote
    // client's TrustPromptCapture), from the shell line that started it: the
    // options unnumbered, the pointer on "No, exit", the cursor on its row. The
    // Down redraw rewrites the two option rows alone, the pointer on the yes.
    {
        auto check = [&](const char *name, bool ok, const ClaudeTrustMatch &t) {
            std::printf("[%s] %s: shown=%d matched=%d onYes=%d qrow=%d lastrow=%d failReason=\"%s\"\n",
                        ok ? "PASS" : "FAIL", name, t.shown, t.matched, t.onYes, t.questionRow,
                        t.lastRow, t.failReason.toUtf8().constData());
            if (!ok) ++g_fail;
        };
        auto reject = [&](const char *name, const QVector<QString> &rows, const char *why) {
            const ClaudeTrustMatch t = detectClaudeTrustPrompt(rows);
            check(name, t.shown && !t.matched && t.failReason == QString::fromLatin1(why), t);
        };
        auto with = [](QVector<QString> rows, int at, const char *row) {
            rows[at] = QString::fromUtf8(row);
            return rows;
        };
        auto inserted = [](QVector<QString> rows, int at, const char *row) {
            rows.insert(at, QString::fromUtf8(row));
            return rows;
        };
        const QVector<QString> start = grid({
            "user@mac ~ % claude",
            "",
            "─────────────────────────────────────────────────────────────────────────────────────",
            " Accessing workspace:",
            "",
            " /private/tmp/claude-501/tp-6sib6uua",
            "",
            " Quick safety check: Is this a project you created or one you trust? (Like your own",
            " code, a well-known open source project, or work from your team). If not, take a",
            " moment to review what's in this folder first.",
            "",
            " Claude Code'll be able to read, edit, and execute files here.",
            "",
            " Security guide",
            "",
            " ❯ No, exit",
            "   Yes, I trust this folder",
            "",
            " Enter to confirm · Esc to cancel",
            "", "", "", "", "",
        });
        const QVector<QString> down = with(with(start, 15, "   No, exit"), 16, " ❯ Yes, I trust this folder");

        const ClaudeTrustMatch s = detectClaudeTrustPrompt(start);
        check("trust_2_1_318_pointer_on_no", s.matched && !s.onYes && s.questionRow == 7 && s.lastRow == 18, s);
        const ClaudeTrustMatch d = detectClaudeTrustPrompt(down);
        check("trust_2_1_318_after_down_pointer_on_yes_same_box", d.matched && d.onYes && d.hash == s.hash, d);
        {
            // The key hints in lower case, as Claude Code draws its boxes' since
            // about 2.1.345.
            const ClaudeTrustMatch lc = detectClaudeTrustPrompt(with(start, 18, " enter to confirm · esc to cancel"));
            check("trust_lowercase_key_hints", lc.matched && !lc.onYes && lc.lastRow == 18, lc);
        }
        const ClaudeTrustMatch other = detectClaudeTrustPrompt(with(start, 5, " /Users/me/src/other"));
        check("trust_other_folder_other_box", other.matched && other.hash != s.hash, other);
        // The home folder's sentence, wrapped.
        const ClaudeTrustMatch home = detectClaudeTrustPrompt(inserted(
            with(start, 11, " Claude Code'll be able to read, edit, and execute files here. This is your home folder, so"),
            12, " Yes lasts for this session only."));
        check("trust_home_folder", home.matched && !home.onYes, home);
        // Wrapped at another width, and drawn without its gaps.
        const ClaudeTrustMatch narrow = detectClaudeTrustPrompt(grid({
            "─────────────────────────────────────────────────────────",
            " Accessing workspace:",
            " /private/tmp/claude-501/tp-6sib6uua",
            " Quick safety check: Is this a project you created or one",
            " you trust? (Like your own code, a well-known open source",
            " project, or work from your team). If not, take a moment to",
            " review what's in this folder first.",
            " Claude Code'll be able to read, edit, and execute files",
            " here.",
            " Security guide",
            "",
            " ❯ No, exit",
            "   Yes, I trust this folder",
            "",
            " Enter to confirm · Esc to cancel",
        }));
        check("trust_narrow_and_gapless", narrow.matched && !narrow.onYes, narrow);
        // The same box re-wrapped by a resize: already dealt with, not a new one.
        check("trust_rewrapped_same_box", narrow.hash == s.hash, narrow);

        // The box as 2.1.348 drew it in a 40x120 PTY.
        const QVector<QString> now = grid({
            "",
            "────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────",
            " Accessing workspace:",
            "",
            " /private/tmp/trustdirs/plain",
            "",
            " Quick safety check: Is this a project you created or one you trust? (Like your own code, a well-known open source",
            " project, or work from your team). If not, take a moment to review what's in this folder first.",
            "",
            " Claude Code'll be able to read, edit, and execute files here.",
            "",
            " Files here can run code and change settings without asking. Security guide: https://code.claude.com/docs/en/security",
            "",
            " ❯ No, exit",
            "   Yes, I trust this folder",
            "",
            " enter to confirm · esc to cancel",
            "", "", "",
        });
        const ClaudeTrustMatch n = detectClaudeTrustPrompt(now);
        check("trust_2_1_348", n.matched && !n.onYes && n.questionRow == 6 && n.lastRow == 16, n);
        {
            const ClaudeTrustMatch h = detectClaudeTrustPrompt(inserted(
                with(now, 9, " Claude Code'll be able to read, edit, and execute files here. This is your home folder, so Yes lasts for this session"),
                10, " only."));
            check("trust_2_1_348_home_folder", h.matched && !h.onYes, h);
            // A row that ends inside the guide's address.
            const ClaudeTrustMatch w = detectClaudeTrustPrompt(inserted(
                with(now, 11, " Files here can run code and change settings without asking. Security guide: https://code.claude.com/docs/"),
                12, " en/security"));
            check("trust_2_1_348_address_wrapped", w.matched && w.hash == n.hash, w);
        }
        // In a folder inside a repository, or a worktree of one, the yes is for
        // the whole repository: the person's.
        reject("trust_2_1_348_whole_repository_left", with(inserted(inserted(inserted(now, 13,
               " This folder is part of the repository at:"), 14, " │ /private/tmp/trustdirs/repo"), 15,
               " Saying yes trusts that whole repository, including anything added there later, and its settings can run commands."),
               17, "   Yes, I trust this folder and its repository"), "text");
        reject("trust_2_1_348_hooks_left", inserted(now, 12,
               " ⚠ This folder configures hooks that can run commands without asking, declared in .claude/settings.json"),
               "text");

        // What the folder sets up for itself is listed between the question and
        // the options: such a box is the person's.
        reject("trust_with_hooks_left", inserted(start, 13,
               " ⚠ This folder configures hooks that can run commands without asking, declared in .claude/settings.json"),
               "text");
        reject("trust_with_mcp_servers_left", inserted(start, 13, " .mcp.json here or above (MCP servers)"), "text");
        reject("trust_reworded_left", with(start, 9, " moment to review this folder first."), "text");
        reject("trust_without_title_left", with(start, 3, " Opening workspace:"), "title");
        // Between the title and the question, the folder's path alone, wrapped
        // or not: a line set apart from it -- a warning about the folder -- or
        // no path at all is not the box.
        {
            const ClaudeTrustMatch wrapped = detectClaudeTrustPrompt(inserted(start, 6, " /more/of/a/long/path"));
            check("trust_wrapped_path", wrapped.matched && !wrapped.onYes, wrapped);
        }
        reject("trust_warning_under_path_left", inserted(start, 7,
               " ⚠ This folder has settings of its own in .claude/settings.local.json"), "above_question");
        reject("trust_without_path_left", with(start, 5, ""), "above_question");
        // The options exactly as drawn.
        reject("trust_backstop_no_continue_left", with(start, 15, " ❯ No, continue without these permissions"), "options");
        reject("trust_numbered_left", with(with(start, 15, " ❯ 1. No, exit"), 16, "   2. Yes, I trust this folder"),
               "options");
        reject("trust_two_pointers_left", with(start, 16, " ❯ Yes, I trust this folder"), "pointer");
        reject("trust_no_pointer_left", with(start, 15, "   No, exit"), "pointer");
        reject("trust_options_apart_left", with(start, 16, "       Yes, I trust this folder"), "option_column");
        reject("trust_third_option_left", inserted(start, 17, "   Yes, and remember for every folder"), "footer");
        // "Press Esc again to exit": one Esc has been pressed.
        reject("trust_esc_pressed_left", with(start, 18, " Press Esc again to exit"), "footer");
        // A box quoted in a reply, an input box under it.
        reject("trust_quoted_box_left", with(start, 20, " > "), "below_footer");
        {
            const ClaudeTrustMatch none = detectClaudeTrustPrompt(grid({"user@mac ~ % ls", "a b c", "user@mac ~ % "}));
            check("trust_no_question_not_shown", !none.shown && !none.matched, none);
        }
        // The permission-prompt path takes none of it, and holds no latch for it.
        expectTrue("trust_box_not_a_permission_box", !detectAutoAnswerPrompt(start).matched);
        expectTrue("trust_box_no_known_permission_question", autoAnswerQuestionGone(start));
        // Nor is it a question for the daemon's recogniser (find_prompt in
        // shared/prompt_block.cpp), which the daemon answers listed questions with.
        {
            QStringList lines;
            for (const QString &row : start) lines.append(row);
            expectTrue("trust_box_not_a_prompt_for_the_daemon", !autoAnswerPromptOnScreen(lines.join(QLatin1Char('\n'))));
        }
        {
            const auto text = [](const QVector<QString> &rows) {
                QStringList lines;
                for (const QString &row : rows) lines.append(row);
                return lines.join(QLatin1Char('\n'));
            };
            // Wherever its pointer is, and whatever else it lists: the boxes the
            // switch leaves to the person are no prompt for the daemon either.
            expectTrue("trust_box_on_yes_not_a_prompt_for_the_daemon", !autoAnswerPromptOnScreen(text(down)));
            expectTrue("trust_box_with_hooks_not_a_prompt_for_the_daemon",
                       !autoAnswerPromptOnScreen(text(inserted(start, 13,
                           " ⚠ This folder configures hooks that can run commands without asking, declared in .claude/settings.json"))));
            expectTrue("trust_box_numbered_not_a_prompt_for_the_daemon",
                       !autoAnswerPromptOnScreen(text(with(with(start, 15, " ❯ 1. No, exit"), 16, "   2. Yes, I trust this folder"))));
            // It is the live question all the same: a question answered earlier,
            // further up the screen, is not handed out in its place.
            QVector<QString> under = start;
            under.insert(0, QStringLiteral(" Do you want to proceed?"));
            under.insert(1, QStringLiteral(" ❯ 1. Yes"));
            under.insert(2, QStringLiteral("   2. No"));
            under.insert(3, QString());
            {
                QVector<QString> earlierAlone = under.mid(0, 3);
                expectTrue("trust_box_earlier_question_is_a_prompt_alone", autoAnswerPromptOnScreen(text(earlierAlone)));
            }
            expectTrue("trust_box_earlier_question_not_handed_out", !autoAnswerPromptOnScreen(text(under)));
            // And a question, for whoever must keep out of one: no notice is
            // pasted into it, nor is the badge of a tab showing it cleared.
            expectTrue("trust_box_still_a_question_for_the_nudge", question_on_screen(text(start).toStdString()));
            expectTrue("trust_box_on_yes_still_a_question_for_the_nudge", question_on_screen(text(down).toStdString()));
            // Each half alone is another program's: Antigravity CLI asks with the
            // very same options under a question of its own, and the words of
            // Claude Code's question in an AI's output over a list do not make it one.
            expectTrue("trust_options_under_another_question_still_a_prompt",
                       autoAnswerPromptOnScreen(text(with(with(with(start, 7, " Do you trust the contents of this project?"),
                                                                8, ""), 9, ""))));
            expectTrue("trust_words_over_another_list_still_a_prompt",
                       autoAnswerPromptOnScreen(text(grid({
                           "Quick safety check: Is this a project you created or one you trust?",
                           "",
                           "Do you want to proceed?",
                           "› 1. Yes",
                           "  2. No",
                       }))));
        }

        // --- claudeTrustStep: every key the trust answer sends, and when --------
        // A look is the box as detectClaudeTrustPrompt read it, the cursor at it,
        // Claude Code in the tab and the person's last key (0: none), at `now`.
        auto look = [](const ClaudeTrustMatch &box, qint64 now, qint64 typedAt = 0,
                       bool cursorAtBox = true, bool claudeInTab = true) {
            ClaudeTrustLook l;
            l.box = box;
            l.cursorAtBox = box.matched && cursorAtBox;
            l.claudeInTab = claudeInTab;
            l.now = now;
            l.typedAt = typedAt;
            return l;
        };
        auto stepIs = [](const ClaudeTrustStep &st, ClaudeTrustStep::Action a, const char *reason = "") {
            return st.action == a && st.reason == QString::fromUtf8(reason);
        };
        const ClaudeTrustMatch gone = detectClaudeTrustPrompt(grid({"user@mac ~ % claude", "user@mac ~ % "}));
        // The same folder's box, the pointer moved by the Down; another folder's,
        // the pointer on the yes.
        const ClaudeTrustMatch otherYes = detectClaudeTrustPrompt(with(down, 5, " /Users/me/src/other"));
        const ClaudeTrustMatch hooks = detectClaudeTrustPrompt(inserted(start, 13,
            " ⚠ This folder configures hooks that can run commands without asking, declared in .claude/settings.json"));
        expectTrue("step_fixtures", !gone.shown && otherYes.matched && otherYes.onYes && otherYes.hash != s.hash
                                    && hooks.shown && !hooks.matched);
        const qint64 T = 100000;   // the look that sends the Down
        const qint64 STEP = kClaudeTrustStepMs;
        const ClaudeTrustState fresh;
        const ClaudeTrustStep sentDown = claudeTrustStep(fresh, look(s, T));
        const ClaudeTrustState afterDown = sentDown.next;

        // A Down only with the pointer on "No, exit", once per box.
        expectTrue("step_down_pointer_on_no",
                   stepIs(sentDown, ClaudeTrustStep::Down) && afterDown.hash == s.hash && afterDown.keyAt == T
                   && !afterDown.keyUp);
        {
            const ClaudeTrustStep st = claudeTrustStep(fresh, look(d, T));
            expectTrue("step_pointer_on_yes_declined_no_key",
                       stepIs(st, ClaudeTrustStep::Decline, "pointer_not_on_no") && st.next.hash == d.hash
                       && st.next.keyAt == 0);
            expectTrue("step_pointer_on_yes_latched_no_key_later",
                       stepIs(claudeTrustStep(st.next, look(d, T + 10000)), ClaudeTrustStep::None));
        }
        expectTrue("step_box_not_matched_declined",
                   stepIs(claudeTrustStep(fresh, look(hooks, T)), ClaudeTrustStep::Decline,
                          "trust_box_not_matched failed=text"));
        expectTrue("step_cursor_not_at_box_declined",
                   stepIs(claudeTrustStep(fresh, look(s, T, 0, false)), ClaudeTrustStep::Decline,
                          "cursor_not_at_prompt"));
        {   // The foreground not yet known to be Claude Code: three looks again, a
            // second apart, then the box is declined.
            ClaudeTrustState st;
            bool waited = true;
            for (int i = 0; i < kAutoAnswerFgRetries; ++i) {
                const ClaudeTrustStep w = claudeTrustStep(st, look(s, T + i * 1000, 0, true, false));
                waited = waited && stepIs(w, ClaudeTrustStep::Wait) && w.waitMs == kAutoAnswerFgRetryMs;
                st = w.next;
            }
            expectTrue("step_foreground_unknown_looks_again", waited && st.fgRetries == kAutoAnswerFgRetries);
            expectTrue("step_foreground_not_claude_declined",
                       stepIs(claudeTrustStep(st, look(s, T + 5000, 0, true, false)), ClaudeTrustStep::Decline,
                              "foreground_not_claude"));
        }

        // Return only for the same box with the pointer moved onto the yes.
        {
            const ClaudeTrustStep st = claudeTrustStep(afterDown, look(d, T + 500));
            expectTrue("step_return_same_box_pointer_on_yes",
                       stepIs(st, ClaudeTrustStep::Return) && st.next.keyAt == 0 && st.next.hash == s.hash);
            expectTrue("step_return_once_per_box", stepIs(claudeTrustStep(st.next, look(d, T + 900)), ClaudeTrustStep::None)
                                                   && stepIs(claudeTrustStep(st.next, look(s, T + 900)), ClaudeTrustStep::None));
        }
        expectTrue("step_other_box_after_down_declined_no_up",
                   stepIs(claudeTrustStep(afterDown, look(otherYes, T + 500)), ClaudeTrustStep::Decline,
                          "box_changed_after_down"));
        expectTrue("step_box_gone_after_down_nothing_sent",
                   stepIs(claudeTrustStep(afterDown, look(gone, T + 500)), ClaudeTrustStep::None));

        // Nothing sent after a key of the person's, the pointer on the yes or not.
        expectTrue("step_person_key_after_down_declined_no_up",
                   stepIs(claudeTrustStep(afterDown, look(d, T + 500, T + 100)), ClaudeTrustStep::Decline,
                          "person_typed_after_down"));
        expectTrue("step_person_key_with_the_down_counts",
                   stepIs(claudeTrustStep(afterDown, look(d, T + 500, T)), ClaudeTrustStep::Decline,
                          "person_typed_after_down"));
        expectTrue("step_person_key_pointer_not_moved_no_look_again",
                   stepIs(claudeTrustStep(afterDown, look(s, T + 300, T + 100)), ClaudeTrustStep::Decline,
                          "person_typed_after_down"));

        // The step window: Return up to kClaudeTrustStepMs after the Down; after
        // that the pointer the Down moved is put back.
        expectTrue("step_window_edge_returns",
                   stepIs(claudeTrustStep(afterDown, look(d, T + STEP)), ClaudeTrustStep::Return));
        {
            const ClaudeTrustStep st = claudeTrustStep(afterDown, look(d, T + STEP + 1));
            expectTrue("step_window_past_up", stepIs(st, ClaudeTrustStep::Up, "look_too_late_after_down")
                                              && st.next.keyUp && st.next.keyAt == T + STEP + 1);
        }

        // Look again versus decline: a look before the Down's redraw waits for it
        // until the window is up, then declines; the pointer on "No, exit" needs
        // no Up.
        {
            const ClaudeTrustStep early = claudeTrustStep(afterDown, look(s, T + 50));
            expectTrue("step_not_moved_yet_looks_again",
                       stepIs(early, ClaudeTrustStep::Wait) && early.waitMs == STEP - 50
                       && early.next.keyAt == T && early.next.hash == s.hash);
            expectTrue("step_redraw_after_look_again_returns",
                       stepIs(claudeTrustStep(early.next, look(d, T + 600)), ClaudeTrustStep::Return));
            const ClaudeTrustStep late = claudeTrustStep(early.next, look(s, T + STEP));
            expectTrue("step_not_moved_in_window_declined",
                       stepIs(late, ClaudeTrustStep::Decline, "pointer_not_moved_by_down") && late.next.keyAt == 0);
        }

        // An Up on a decline that leaves the pointer on the yes, checked by the
        // look after it; one only.
        {
            const ClaudeTrustStep up = claudeTrustStep(afterDown, look(d, T + 500, 0, false));
            expectTrue("step_up_on_decline", stepIs(up, ClaudeTrustStep::Up, "cursor_not_at_prompt_after_down")
                                             && up.next.keyUp && up.next.keyAt == T + 500);
            const qint64 U = T + 500;
            const ClaudeTrustStep back = claudeTrustStep(up.next, look(s, U + 400));
            expectTrue("step_up_verified", stepIs(back, ClaudeTrustStep::None) && back.next.keyAt == 0
                                           && !back.next.keyUp && back.next.hash == s.hash);
            expectTrue("step_up_verified_box_stays_latched",
                       stepIs(claudeTrustStep(back.next, look(s, U + 5000)), ClaudeTrustStep::None));
            const ClaudeTrustStep wait = claudeTrustStep(up.next, look(d, U + 100));
            expectTrue("step_up_not_moved_yet_looks_again",
                       stepIs(wait, ClaudeTrustStep::Wait) && wait.waitMs == STEP - 100);
            const ClaudeTrustStep failed = claudeTrustStep(up.next, look(d, U + STEP));
            expectTrue("step_up_not_verified_declined",
                       stepIs(failed, ClaudeTrustStep::Decline, "up_not_verified after=cursor_not_at_prompt_after_down")
                       && failed.next.keyAt == 0);
            expectTrue("step_one_up_only",
                       stepIs(claudeTrustStep(failed.next, look(d, U + STEP + 1000, 0, false)), ClaudeTrustStep::None));
            expectTrue("step_person_key_after_up_declined",
                       stepIs(claudeTrustStep(up.next, look(d, U + 400, U + 100)), ClaudeTrustStep::Decline,
                              "up_not_verified after=cursor_not_at_prompt_after_down"));
            const ClaudeTrustStep goneUp = claudeTrustStep(up.next, look(gone, U + 400));
            expectTrue("step_question_gone_before_up_checked",
                       stepIs(goneUp, ClaudeTrustStep::Decline,
                              "up_not_verified question_gone after=cursor_not_at_prompt_after_down")
                       && goneUp.next.hash == 0 && goneUp.next.keyAt == 0);
        }

        // The latch goes when the question leaves the screen: the next box is
        // answered, even one that reads the same.
        {
            const ClaudeTrustState answered = claudeTrustStep(afterDown, look(d, T + 500)).next;
            const ClaudeTrustStep left = claudeTrustStep(answered, look(gone, T + 3000));
            expectTrue("step_latch_reset_when_question_gone",
                       stepIs(left, ClaudeTrustStep::None) && left.next.hash == 0 && left.next.keyAt == 0);
            expectTrue("step_same_box_again_answered",
                       stepIs(claudeTrustStep(left.next, look(s, T + 6000)), ClaudeTrustStep::Down));
        }

        // The typing hold-off: no key while the person typed in the last
        // kClaudeTrustTypingMs, and the box not latched meanwhile.
        {
            const ClaudeTrustStep held = claudeTrustStep(fresh, look(s, T, T - 1000));
            expectTrue("step_typing_hold_off",
                       stepIs(held, ClaudeTrustStep::Wait) && held.waitMs == kClaudeTrustTypingMs - 1000
                       && held.next.hash == 0 && held.next.keyAt == 0);
            expectTrue("step_typing_hold_off_over",
                       stepIs(claudeTrustStep(held.next, look(s, T + kClaudeTrustTypingMs - 1000, T - 1000)),
                              ClaudeTrustStep::Down));
        }

        // The keys' bytes follow the cursor-key mode (DECCKM).
        expectTrue("trust_keys_normal_mode", claudeTrustKey(false, false) == QStringLiteral("\x1b[B")
                                             && claudeTrustKey(true, false) == QStringLiteral("\x1b[A"));
        expectTrue("trust_keys_application_mode", claudeTrustKey(false, true) == QStringLiteral("\x1bOB")
                                                  && claudeTrustKey(true, true) == QStringLiteral("\x1bOA"));
    }

    // --- The prompt path: the AI programs other than Claude Code ----------------
    // Their prompts are found with the daemon's recogniser (prompt_block.cpp) and
    // answered with Enter on option 1. The screens are real ones, read from the
    // folder given as argv[1]; a capture that is not there is skipped, not failed.
    {
        auto check = [&](const char *name, bool ok) {
            std::printf("[%s] %s\n", ok ? "PASS" : "FAIL", name);
            if (!ok) ++g_fail;
        };
        const QVector<AutoAnswerPhrase> defaults = autoAnswerDefaultPhrases();
        setAutoAnswerPhrases(defaults);

        // Every shipped id names its AI, and only Claude Code's are on as shipped.
        bool prefixed = true, claudeOn = true, othersOff = true;
        for (const AutoAnswerPhrase &p : defaults) {
            const AutoAnswerAi *ai = autoAnswerAiOfId(p.id);
            if (!ai) { prefixed = false; continue; }
            if (ai->claude && !p.defaultEnabled) claudeOn = false;
            if (!ai->claude && p.defaultEnabled) othersOff = false;
        }
        check("defaults_every_id_prefixed", prefixed);
        check("defaults_claude_on_others_off", claudeOn && othersOff);
        check("ai_of_bare_id_is_none",
              !autoAnswerAiOfId(QStringLiteral("proceed")) && !autoAnswerAiOfId(QStringLiteral("user.123")));
        const AutoAnswerAi *claude  = autoAnswerAiOfProgram(QStringLiteral("claude"));
        const AutoAnswerAi *codex   = autoAnswerAiOfProgram(QStringLiteral("codex"));
        const AutoAnswerAi *gemini  = autoAnswerAiOfProgram(QStringLiteral("gemini"));
        const AutoAnswerAi *copilot = autoAnswerAiOfProgram(QStringLiteral("copilot"));
        const AutoAnswerAi *agy     = autoAnswerAiOfProgram(QStringLiteral("agy"));
        check("ai_of_every_program", claude && codex && gemini && copilot && agy
                                     && claude->claude && !codex->claude
                                     && QString::fromLatin1(agy->prefix) == QStringLiteral("antigravity"));
        check("ai_of_shell_is_none", !autoAnswerAiOfProgram(QStringLiteral("zsh")));
        bool codexOnly = true;
        for (const AutoAnswerPhrase &p : autoAnswerPhrasesOf(*codex))
            if (!p.id.startsWith(QStringLiteral("codex."))) codexOnly = false;
        check("phrases_of_codex_are_codex_only", codexOnly);

        auto armedOf = [&](const AutoAnswerAi &ai) {
            QSet<QString> s;
            for (const AutoAnswerPhrase &p : autoAnswerPhrasesOf(ai)) s.insert(p.id);
            return s;
        };
        auto readScreen = [&](const char *file, QString &out) -> bool {
            if (argc < 2) return false;
            QFile f(QString::fromUtf8(argv[1]) + QLatin1Char('/') + QString::fromLatin1(file)
                    + QStringLiteral(".txt"));
            if (!f.open(QIODevice::ReadOnly)) return false;
            out = QString::fromUtf8(f.readAll());
            return true;
        };
        // wantPhrase: the phrase of that program found in the question;
        // wantMatched: whether Enter would be sent (the pointer on option 1).
        auto screenCase = [&](const char *file, const AutoAnswerAi &ai, const char *wantPhrase,
                              bool wantMatched) {
            QString screen;
            if (!readScreen(file, screen)) { std::printf("[SKIP] %s: no capture\n", file); return; }
            const AutoAnswerPromptMatch m = matchAutoAnswerPrompt(screen, autoAnswerPhrasesOf(ai), armedOf(ai));
            const bool ok = m.prompt && m.matched == wantMatched
                            && m.phraseId == QString::fromLatin1(wantPhrase);
            std::printf("[%s] %s: prompt=%d matched=%d pointerOnFirst=%d phrase=%s opt1=\"%s\"\n",
                        ok ? "PASS" : "FAIL", file, m.prompt, m.matched, m.pointerOnFirst,
                        m.phraseId.toUtf8().constData(), m.option.toUtf8().constData());
            if (!ok) ++g_fail;
        };
        screenCase("codex-mcp-tool-args",       *codex,   "codex.tool",        true);
        screenCase("codex-mcp-tool-noargs",     *codex,   "codex.tool",        true);
        screenCase("codex-trust-current",       *codex,   "codex.trust",       true);
        screenCase("copilot-tool-pointer-on-1", *copilot, "copilot.tool",      true);
        screenCase("copilot-tool-pointer-on-2", *copilot, "copilot.tool",      false);
        screenCase("copilot-run-command",       *copilot, "copilot.command",   true);
        screenCase("copilot-trust",             *copilot, "copilot.trust",     true);
        screenCase("antigravity-mcp-tool",      *agy,     "antigravity.tool",  true);
        screenCase("antigravity-trust",         *agy,     "antigravity.trust", true);
        screenCase("gemini-trust",              *gemini,  "gemini.trust",      true);

        // A standing grant as option 1 is never answered: the phrase's own
        // answer, the once-only "Allow" or "Yes", has to be option 1. The
        // captures with their first two options' labels swapped.
        auto swappedCase = [&](const char *name, const char *file, const AutoAnswerAi &ai,
                               std::initializer_list<std::pair<const char *, const char *>> edits,
                               const char *wantPhrase) {
            QString screen;
            if (!readScreen(file, screen)) { std::printf("[SKIP] %s: no capture\n", name); return; }
            QString edited = screen;
            for (const auto &e : edits)
                edited.replace(QString::fromUtf8(e.first), QString::fromUtf8(e.second));
            const AutoAnswerPromptMatch m = matchAutoAnswerPrompt(edited, autoAnswerPhrasesOf(ai), armedOf(ai));
            const bool ok = edited != screen && m.prompt && m.pointerOnFirst && !m.matched
                            && m.phraseId.isEmpty()
                            && m.answerNotFirstPhraseId == QString::fromLatin1(wantPhrase);
            std::printf("[%s] %s: prompt=%d matched=%d answerNotFirst=%s opt1=\"%s\"\n",
                        ok ? "PASS" : "FAIL", name, m.prompt, m.matched,
                        m.answerNotFirstPhraseId.toUtf8().constData(), m.option.toUtf8().constData());
            if (!ok) ++g_fail;
        };
        swappedCase("codex_tool_session_grant_first_not_answered", "codex-mcp-tool-noargs", *codex,
                    {{"› 1. Allow                   ", "› 1. Allow for this session  "},
                     {"2. Allow for this session  ", "2. Allow                   "}},
                    "codex.tool");
        swappedCase("copilot_command_dont_ask_again_first_not_answered", "copilot-run-command", *copilot,
                    {{"❯ 1. Yes ", "❯ 1. Yes, and don't ask again for `printf` "},
                     {"2. Yes, and don't ask again for `printf` in this directory (/private/tmp/claude-501/.../ABC-103)",
                      "2. Yes"}},
                    "copilot.command");
        swappedCase("copilot_tool_dont_ask_again_first_not_answered", "copilot-tool-pointer-on-1", *copilot,
                    {{"❯ 1. Yes ", "❯ 1. Yes, and don't ask again "}},
                    "copilot.tool");
        swappedCase("antigravity_tool_always_allow_first_not_answered", "antigravity-mcp-tool", *agy,
                    {{"> 1. Yes, allow tool call", "> 1. Yes, and always allow tool 'crt-plus/report' in this conversation"},
                     {"  2. Yes, and always allow tool 'crt-plus/report' in this conversation", "  2. Yes, allow tool call"}},
                    "antigravity.tool");

        // A phrase this session has off is reported, not answered.
        {
            QString screen;
            if (!readScreen("copilot-tool-pointer-on-1", screen)) {
                std::printf("[SKIP] unarmed_phrase_reported_not_answered: no capture\n");
            } else {
                const AutoAnswerPromptMatch m =
                    matchAutoAnswerPrompt(screen, autoAnswerPhrasesOf(*copilot), QSet<QString>());
                check("unarmed_phrase_reported_not_answered",
                      m.prompt && !m.matched && m.phraseId.isEmpty()
                      && m.unarmedPhraseId == QStringLiteral("copilot.tool"));
            }
        }

        // A Claude Code phrase does not fire in a Codex tab: a question Claude
        // Code's list knows, laid out as Codex lays its prompts out, with every
        // phrase of both programs armed. Only the Codex tab's own phrases are
        // tried there, and that is what keeps it silent -- the same screen
        // against Claude Code's phrases would match.
        const QString codexStyle = QString::fromUtf8(
            "  Do you want to proceed?\n"
            "\n"
            "  › 1. Yes\n"
            "    2. No\n"
            "  enter to submit | esc to cancel\n");
        QSet<QString> both = armedOf(*codex);
        both.unite(armedOf(*claude));
        const AutoAnswerPromptMatch inCodex  = matchAutoAnswerPrompt(codexStyle, autoAnswerPhrasesOf(*codex),  both);
        const AutoAnswerPromptMatch inClaude = matchAutoAnswerPrompt(codexStyle, autoAnswerPhrasesOf(*claude), both);
        check("claude_phrase_silent_in_codex_tab", inCodex.prompt && !inCodex.matched && inCodex.phraseId.isEmpty());
        check("filter_is_what_keeps_it_silent",
              inClaude.matched && inClaude.phraseId == QStringLiteral("claude.proceed"));

        // The one-shot latch key. The same prompt repainted -- its tool's bullet
        // blinking further up included -- keys the same, so it is answered once;
        // a second tool call with the same options keys differently, so it is
        // answered too instead of waiting as the one already answered.
        {
            QString screen;
            if (!readScreen("codex-mcp-tool-args", screen)) {
                std::printf("[SKIP] latch_key: no capture\n");
            } else {
                auto keyOf = [&](const QString &text) {
                    return matchAutoAnswerPrompt(text, autoAnswerPhrasesOf(*codex), armedOf(*codex)).signature;
                };
                QString blinked = screen;
                blinked.replace(QString::fromUtf8("◦ Calling"), QString::fromUtf8("• Calling"));
                QString otherTool = screen;
                otherTool.replace(QStringLiteral("run tool \"report\""), QStringLiteral("run tool \"read_tab\""));
                QString otherArgs = screen;
                otherArgs.replace(QStringLiteral("text: inbox test"), QStringLiteral("text: other test"));
                check("latch_key_same_for_a_repaint", keyOf(screen) == keyOf(blinked) && blinked != screen);
                check("latch_key_differs_for_another_tool", keyOf(screen) != keyOf(otherTool) && otherTool != screen);
                check("latch_key_differs_for_other_arguments", keyOf(screen) != keyOf(otherArgs) && otherArgs != screen);
            }
        }

        // A plain question keys on itself alone: output over it that repaints while
        // the prompt waits -- a status, a timer -- does not make it a new prompt.
        {
            auto plainScreen = [](const char *status) {
                return QString::fromUtf8("  ") + QString::fromUtf8(status) + QString::fromUtf8(
                    "\n"
                    "\n"
                    "  Do you want to use this tool?\n"
                    "\n"
                    "  ❯ 1. Yes\n"
                    "    2. No\n"
                    "  ↑/↓ to navigate · enter to select · esc to cancel\n");
            };
            const AutoAnswerPromptMatch a = matchAutoAnswerPrompt(plainScreen("Elapsed: 1s"),
                                                                  autoAnswerPhrasesOf(*copilot), armedOf(*copilot));
            const AutoAnswerPromptMatch b = matchAutoAnswerPrompt(plainScreen("Elapsed: 2s"),
                                                                  autoAnswerPhrasesOf(*copilot), armedOf(*copilot));
            check("latch_key_ignores_output_over_a_plain_question",
                  a.matched && b.matched && a.phraseId == QStringLiteral("copilot.tool") && a.signature == b.signature);

        // The recheck after an answer on this path: the prompt answered, still
        // there, the same, gets Enter again kAutoAnswerRecheckFirstMs after the
        // first Enter and every kAutoAnswerRecheckMs after that, its output
        // repainting under it or not, up to kAutoAnswerPromptTries in all -- a
        // prompt quoted in a reply stays too, and where the cursor is does not
        // tell for every program; the prompt gone, nothing more. `sends` holds
        // the milliseconds at which an Enter went.
        {
            struct PromptTabClock {
                QVector<AutoAnswerPhrase> phrases; QSet<QString> armed;
                QString signature; int sent = 0; int timerAt = -1; QVector<int> sends;
                void scan(const QString &screen, int now, bool recheckDue) {
                    const AutoAnswerPromptMatch m = matchAutoAnswerPrompt(screen, phrases, armed);
                    if (!m.prompt) { signature.clear(); return; }
                    if (m.phraseId.isEmpty() || !m.pointerOnFirst) return;
                    if (signature == m.signature) {
                        if (recheckDue && sent < kAutoAnswerPromptTries) {
                            ++sent; sends.append(now); timerAt = now + autoAnswerRecheckDelayMs(sent);
                        }
                        return;
                    }
                    signature = m.signature; sent = 1; sends.append(now);
                    timerAt = now + autoAnswerRecheckDelayMs(sent);
                }
                void run(const QVector<QPair<int, QString>> &output, int until) {
                    QString shown;
                    int next = 0;
                    for (int now = 0; now <= until; ++now) {
                        while (next < output.size() && output.at(next).first == now)
                            scan(shown = output.at(next++).second, now, false);
                        if (timerAt == now) {
                            timerAt = -1;
                            scan(shown, now, true);
                            if (timerAt < 0 && !signature.isEmpty()) timerAt = now + kAutoAnswerRecheckMs;
                        }
                    }
                }
            };
            auto sendsAt = [](const QVector<int> &got, std::initializer_list<int> want) {
                QString s;
                for (int t : got) s += QString::number(t) + QLatin1Char(' ');
                std::printf("    Enter at: %s\n", s.toUtf8().constData());
                return got == QVector<int>(want);
            };
            const QString waiting1 = plainScreen("Elapsed: 1s");
            const QString waiting2 = plainScreen("Elapsed: 2s");
            const QString answered = QString::fromUtf8("  ● Running the tool\n\n  > \n");
            PromptTabClock stays{autoAnswerPhrasesOf(*copilot), armedOf(*copilot)};
            stays.run({{0, waiting1}, {1500, waiting2}, {2500, waiting1}}, 30000);
            check("prompt_recheck_left_waiting_enter_again_twice_then_no_more",
                  sendsAt(stays.sends, {0, 1000, 6000}) && !stays.signature.isEmpty());
            PromptTabClock gone{autoAnswerPhrasesOf(*copilot), armedOf(*copilot)};
            gone.run({{0, waiting1}, {50, answered}}, 12000);
            check("prompt_recheck_prompt_answered_no_second_enter",
                  sendsAt(gone.sends, {0}) && gone.signature.isEmpty() && gone.timerAt < 0);
        }
        }

        // --- A remote login (ssh and the others): the AI on the far end is not known.
        // runAutoAnswerScan tries Claude Code's box first, as in a Claude Code tab,
        // and only when no box matched, the prompt path with the phrases of every
        // other AI. A shell, an editor or any other program gets neither.
        check("remote_login_programs",
              autoAnswerRemoteLogin(QStringLiteral("ssh")) && autoAnswerRemoteLogin(QStringLiteral("mosh-client"))
              && autoAnswerRemoteLogin(QStringLiteral("et")) && autoAnswerRemoteLogin(QStringLiteral("telnet")));
        check("shell_editor_ai_are_not_remote_logins",
              !autoAnswerRemoteLogin(QStringLiteral("zsh")) && !autoAnswerRemoteLogin(QStringLiteral("bash"))
              && !autoAnswerRemoteLogin(QStringLiteral("vim")) && !autoAnswerRemoteLogin(QStringLiteral("claude"))
              && !autoAnswerRemoteLogin(QStringLiteral("codex")) && !autoAnswerRemoteLogin(QString()));
        check("shell_gets_no_path",
              !autoAnswerAiOfProgram(QStringLiteral("zsh")) && !autoAnswerRemoteLogin(QStringLiteral("zsh")));
        {
            QSet<QString> want;
            for (const AutoAnswerAi *ai : {codex, gemini, copilot, agy})
                for (const AutoAnswerPhrase &p : autoAnswerPhrasesOf(*ai)) want.insert(p.id);
            QSet<QString> got;
            bool noClaude = true, once = true;
            for (const AutoAnswerPhrase &p : autoAnswerRemotePhrases()) {
                if (p.id.startsWith(QStringLiteral("claude."))) noClaude = false;
                if (got.contains(p.id)) once = false;
                got.insert(p.id);
            }
            check("remote_phrases_are_every_other_ai_once",
                  noClaude && once && got == want && got.contains(QStringLiteral("codex.tool"))
                  && got.contains(QStringLiteral("gemini.trust")) && got.contains(QStringLiteral("copilot.tool"))
                  && got.contains(QStringLiteral("antigravity.tool")));
        }

        // What one scan in a remote-login tab would send, in runAutoAnswerScan's
        // order: Enter for a Claude Code box (with its phrase on), else for an
        // armed phrase of another AI with the pointer on option 1, else nothing.
        // The box's misfire guard is checked as runAutoAnswerScan computes it.
        // A tab keeps both one-shot latches from scan to scan, as KSession does,
        // and the cursor is the emulator's, a row of `rows`. A box is taken to have
        // been up for kAutoAnswerFirstMs (ClaudeTabClock has that wait).
        struct RemoteTab { bool latchActive = false; quint32 latchHash = 0; QString latchSignature; bool fromBox = false; };
        // `recheckDue` is the scan KSession's recheck timer starts after an
        // answer (aaRecheckSoon): the prompt answered, still there, the same, is
        // answered again.
        auto remoteScan = [&](RemoteTab &tab, const QVector<QString> &rows, int cursorRow,
                              const QSet<QString> &armed, QString &phrase, bool recheckDue = false) -> QString {
            phrase.clear();
            QStringList lines;
            for (const QString &r : rows) lines.append(r);
            const QString screen = lines.join(QLatin1Char('\n'));
            const AutoAnswerMatch box = detectAutoAnswerPrompt(rows, nullptr, true);
            if (box.matched) {
                phrase = box.phraseId;
                int lastNonBlank = -1;
                for (int i = rows.size() - 1; i >= 0; --i)
                    if (!rows.at(i).trimmed().isEmpty()) { lastNonBlank = i; break; }
                const QString promptSignature =
                    matchAutoAnswerPrompt(screen, autoAnswerRemotePhrases(), armed).signature;
                if (promptSignature != tab.latchSignature)
                    tab.latchSignature.clear();
                if (box.lastRow < lastNonBlank - qMax(12, int(rows.size()) / 3)) return QString();
                if (box.footerRow >= 0 && !autoAnswerKeyHintRow(rows.at(box.footerRow))) return QString();
                if (!autoAnswerCursorAtPrompt(rows, box.questionRow, box.lastRow, cursorRow, true)) return QString();
                if (!box.phraseId.isEmpty() && !armed.contains(box.phraseId)) return QString();
                if (tab.latchActive && tab.latchHash == box.regionHash)
                    return recheckDue ? QStringLiteral("\r") : QString();
                if (!promptSignature.isEmpty() && promptSignature == tab.latchSignature && !tab.fromBox) {
                    if (!recheckDue) return QString();
                    tab.latchActive = true;
                    tab.latchHash = box.regionHash;
                    tab.fromBox = true;
                    return QStringLiteral("\r");
                }
                tab.latchActive = true;
                tab.latchHash = box.regionHash;
                tab.latchSignature = promptSignature;
                tab.fromBox = true;
                return QStringLiteral("\r");
            }
            const AutoAnswerPromptMatch m = matchAutoAnswerPrompt(screen, autoAnswerRemotePhrases(), armed);
            if (!(tab.fromBox && !tab.latchSignature.isEmpty() && m.signature == tab.latchSignature)) {
                tab.latchActive = false;
                tab.latchHash = 0;
            }
            phrase = m.phraseId;
            if (!m.prompt) { tab.latchSignature.clear(); return QString(); }
            if (m.phraseId.isEmpty() || !m.pointerOnFirst) return QString();
            if (!autoAnswerCursorAtPrompt(rows, m.firstRow, m.lastRow, cursorRow, false)) return QString();
            if (tab.latchSignature == m.signature) return recheckDue ? QStringLiteral("\r") : QString();
            tab.latchSignature = m.signature;
            tab.fromBox = false;
            return QStringLiteral("\r");
        };
        // Where a cursor sits on a captured screen when none was recorded: on the
        // pointed row (the last row that starts with a pointer, past any border).
        auto pointerRow = [](const QVector<QString> &rows) {
            for (int i = rows.size() - 1; i >= 0; --i) {
                QString s = rows.at(i).trimmed();
                if (s.startsWith(QString::fromUtf8("│"))) s = s.mid(1).trimmed();
                for (const char *p : {"❯", "›", "●", ">"})
                    if (s.startsWith(QString::fromUtf8(p))) return i;
            }
            return int(rows.size()) - 1;
        };
        auto remoteAnswer = [&](const QVector<QString> &rows, const QSet<QString> &armed, QString &phrase) {
            RemoteTab tab;
            return remoteScan(tab, rows, pointerRow(rows), armed, phrase);
        };
        QSet<QString> allArmed;
        for (const AutoAnswerPhrase &p : defaults) allArmed.insert(p.id);
        QSet<QString> shippedArmed;   // only Claude Code's, as shipped
        for (const AutoAnswerPhrase &p : defaults) if (p.defaultEnabled) shippedArmed.insert(p.id);
        auto remoteCase = [&](const char *name, const QVector<QString> &rows, const QSet<QString> &armed,
                              const char *wantSent, const char *wantPhrase) {
            QString phrase;
            const QString sent = remoteAnswer(rows, armed, phrase);
            const bool ok = sent == QString::fromLatin1(wantSent) && phrase == QString::fromLatin1(wantPhrase);
            std::printf("[%s] ssh_tab_%s: sent=\"%s\" phrase=%s\n", ok ? "PASS" : "FAIL", name,
                        sent == QStringLiteral("\r") ? "Enter" : sent.toUtf8().constData(),
                        phrase.toUtf8().constData());
            if (!ok) ++g_fail;
        };
        auto rowsOf = [](const QString &screen) {
            QVector<QString> v;
            for (const QString &r : screen.split(QLatin1Char('\n'))) v.append(r);
            return v;
        };
        const QVector<QString> claudeBox = grid({
            " (some earlier output)",
            " Do you want to proceed?",
            " ❯ 1. Yes",
            "   2. No",
            "",
            " Esc to cancel · Tab to amend · ctrl+e to explain",
        });
        remoteCase("claude_box_answered", claudeBox, shippedArmed, "\r", "claude.proceed");
        {
            // The recheck after an answer, over ssh: the box answered still
            // there gets Enter again on each recheck, and nothing on a redraw.
            RemoteTab tab;
            QString phrase;
            const int cur = pointerRow(claudeBox);
            const QString s1 = remoteScan(tab, claudeBox, cur, shippedArmed, phrase);
            const QString s2 = remoteScan(tab, claudeBox, cur, shippedArmed, phrase);
            const QString s3 = remoteScan(tab, claudeBox, cur, shippedArmed, phrase, true);
            const QString s4 = remoteScan(tab, claudeBox, cur, shippedArmed, phrase, true);
            check("ssh_tab_recheck_box_still_there_answered_again",
                  s1 == QStringLiteral("\r") && s2.isEmpty() && s3 == QStringLiteral("\r") && s4 == QStringLiteral("\r"));
            // Gone from the screen: the recheck sends nothing, and the latch is let go.
            const QVector<QString> after = grid({" (some earlier output)", " ⏺ Done.", "", " > "});
            const QString s5 = remoteScan(tab, after, 3, shippedArmed, phrase, true);
            check("ssh_tab_recheck_box_gone_nothing_sent",
                  s5.isEmpty() && !tab.latchActive && tab.latchSignature.isEmpty());
        }
        {
            QSet<QString> off = shippedArmed;
            off.remove(QStringLiteral("claude.proceed"));
            remoteCase("claude_box_phrase_off_not_answered", claudeBox, off, "", "claude.proceed");
        }
        remoteCase("claude_box_pointer_on_2_not_answered", grid({
            " Do you want to proceed?",
            "   1. Yes",
            " ❯ 2. No",
            " Esc to cancel · Tab to amend",
        }), allArmed, "", "");
        {
            // A Windows (ConPTY) far end: a 54-row grid, the box ending on row 33,
            // the 20 rows below it blank.
            QVector<QString> conpty;
            for (int i = 0; i < 28; ++i) conpty.append(QStringLiteral(" output line %1").arg(i));
            conpty += grid({
                " Do you want to make this edit to main.cpp?",
                " ❯ 1. Yes",
                "   2. Yes, allow all edits during this session",
                "   3. No, and tell Claude what to do differently",
                "",
                " Esc to cancel · Tab to amend",
            });
            while (conpty.size() < 54) conpty.append(QString(80, QLatin1Char(' ')));
            remoteCase("conpty_claude_box_answered", conpty, shippedArmed, "\r", "claude.edit");
        }
        // The MacBook Pro's box over ssh: its lower-case key hints count as key hints.
        remoteCase("mbp_edit_box_lowercase_key_hints_answered", mbpBox, shippedArmed, "\r", "claude.edit");
        struct RemoteScreen { const char *file; const char *wantSent; const char *wantPhrase; };
        // Both Gemini CLI and Copilot CLI ask "Do you trust the files in this
        // folder?"; each phrase's own answer tells them apart: Gemini CLI's
        // "Trust folder" is not Copilot CLI's option 1, "Yes".
        const RemoteScreen remoteScreens[] = {
            {"codex-mcp-tool-args",       "\r", "codex.tool"},
            {"codex-mcp-tool-noargs",     "\r", "codex.tool"},
            {"codex-trust-current",       "\r", "codex.trust"},
            {"copilot-tool-pointer-on-1", "\r", "copilot.tool"},
            {"copilot-tool-pointer-on-2", "",   "copilot.tool"},
            {"copilot-run-command",       "\r", "copilot.command"},
            {"copilot-trust",             "\r", "copilot.trust"},
            {"antigravity-mcp-tool",      "\r", "antigravity.tool"},
            {"antigravity-trust",         "\r", "antigravity.trust"},
            {"gemini-trust",              "\r", "gemini.trust"},
            {"claude-model-menu",         "",   ""},
        };
        for (const RemoteScreen &s : remoteScreens) {
            QString screen;
            if (!readScreen(s.file, screen)) { std::printf("[SKIP] ssh_tab_%s: no capture\n", s.file); continue; }
            remoteCase(s.file, rowsOf(screen), allArmed, s.wantSent, s.wantPhrase);
        }
        {
            // The enabled set still decides: as shipped only Claude Code's phrases
            // are on, so another AI's prompt over ssh is left alone.
            QString screen;
            if (!readScreen("codex-mcp-tool-args", screen))
                std::printf("[SKIP] ssh_tab_shipped_set_leaves_codex_alone: no capture\n");
            else
                remoteCase("shipped_set_leaves_codex_alone", rowsOf(screen), shippedArmed, "", "");
        }

        // The cursor decides whether a prompt on a remote screen is live: it must
        // be on the prompt's rows, or below them with only blank rows between. A
        // prompt printed earlier, with the far end's shell line under it, is old
        // output -- an Enter would go to the shell.
        auto padTo = [](QVector<QString> rows, int n) {
            while (rows.size() < n) rows.append(QString());
            return rows;
        };
        auto scanOnce = [&](const char *name, const QVector<QString> &rows, int cursorRow,
                            const QSet<QString> &armed, const char *wantSent) {
            RemoteTab tab;
            QString phrase;
            const QString sent = remoteScan(tab, rows, cursorRow, armed, phrase);
            const bool ok = sent == QString::fromLatin1(wantSent);
            std::printf("[%s] ssh_tab_%s: sent=\"%s\" phrase=%s\n", ok ? "PASS" : "FAIL", name,
                        sent == QStringLiteral("\r") ? "Enter" : sent.toUtf8().constData(),
                        phrase.toUtf8().constData());
            if (!ok) ++g_fail;
        };
        scanOnce("printed_prompt_over_shell_line_not_answered", padTo(grid({
            "Do you want to run this command?",
            "❯ 1. Yes",
            "  2. No",
            "",
            "remote$ printf READY",
        }), 24), 4, allArmed, "");
        scanOnce("printed_claude_box_over_shell_line_not_answered", padTo(grid({
            "Do you want to proceed?",
            "❯ 1. Yes",
            "  2. No",
            "",
            "Esc to cancel · Tab to amend",
            "remote$ printf READY",
        }), 24), 5, shippedArmed, "");
        {
            // Measured: Claude Code 2.1.289's permission box on a 40-row screen,
            // question on row 17, four options on 18-21, a blank row, the footer
            // on 23; the cursor (hidden) on row 18, the pointed option.
            QVector<QString> rows;
            for (int i = 0; i < 17; ++i) rows.append(QStringLiteral(" output line %1").arg(i));
            rows += grid({
                " Do you want to proceed?",
                " ❯ 1. Yes",
                "   2. Yes, and always allow access to /etc from this project",
                "   3. Yes, and switch to auto mode",
                "   4. No",
                "",
                " Esc to cancel · Tab to amend",
            });
            scanOnce("measured_claude_box_cursor_on_option_answered", padTo(rows, 40), 18, shippedArmed, "\r");
        }
        // Measured: Codex's trust prompt on a 40-row screen, options on rows 9-10,
        // the footer on 12, only blank rows under it; the cursor (hidden) on row 36.
        scanOnce("measured_codex_trust_cursor_at_bottom_answered", padTo(grid({
            "",
            "  Folder access",
            "  /private/tmp/example/project",
            "  /codexdir",
            "",
            "  Trust this folder? Codex can read, edit, and run files here, subject to your permission settings. Folder",
            "  settings can run code automatically, even without a model request. Continue only if you trust these files.",
            "  Your trust decision will be saved.",
            "",
            "› 1. Trust and continue",
            "  2. Back to Agent Command Center",
            "",
            "  enter continue · esc back",
        }), 40), 36, allArmed, "\r");
        {
            // Measured: Claude Code on a Windows host (ConPTY) over ssh, a box
            // waiting on rows 30-35 of a 50-row screen, the cursor parked ABOVE it
            // on row 23, column 27, at the end of that row's text.
            QVector<QString> rows;
            for (int i = 0; i < 23; ++i) rows.append(QStringLiteral(" output line %1").arg(i));
            rows += grid({
                "  ⎿  \"**/watch-launch.ps1\"",
                "",
                "────────────────────────────────────────────────────────────────────────────────",
                " Read file",
                "",
                "  Search(pattern: ...)",
                "",
                " Do you want to proceed?",
                " ❯ 1. Yes",
                "   2. Yes, allow reading from /c/Users/... during this session",
                "   3. No",
                "",
                " Esc to cancel · Tab to amend",
            });
            scanOnce("measured_conpty_cursor_above_box_answered", padTo(rows, 50), 23, shippedArmed, "\r");
            // Measured later on the same host: the cursor on the "Search(...)"
            // row just above the question, at the screen's last column.
            scanOnce("measured_conpty_cursor_on_search_row_answered", padTo(rows, 50), 28, shippedArmed, "\r");
        }
        {
            // tmux over ssh, two panes: the focused shell above, Claude Code's box
            // in the pane under it, tmux's status line at the bottom. The cursor is
            // the shell's, above the box. Accepted: a cursor anywhere above a
            // Claude Code box passes, as a Windows host parks it anywhere there,
            // so this layout gets Enter (into the shell pane, by tmux's routing).
            QVector<QString> rows = padTo(QVector<QString>(), 24);
            rows[2]  = QStringLiteral("remote$ printf READY");
            rows[11] = QStringLiteral("────────────────────────────────────────────────");
            rows[15] = QStringLiteral("Do you want to proceed?");
            rows[16] = QString::fromUtf8("❯ 1. Yes");
            rows[17] = QStringLiteral("  2. No");
            rows[19] = QString::fromUtf8("Esc to cancel · Tab to amend");
            rows[23] = QStringLiteral("[0] 0:ssh*                                  \"host\" 12:00");
            scanOnce("tmux_shell_pane_above_claude_box_answered_accepted", rows, 2, shippedArmed, "\r");
        }
        {
            // tmux, the shell pane on the right over the box's full-width pane:
            // the cursor's row is blank on the left, then the pane border, then
            // the shell line (cursor at column 60). And the same with Claude Code
            // transcript on the left of that row. Accepted as above: answered.
            auto sideBySide = [&](const QString &left) {
                QVector<QString> rows = padTo(QVector<QString>(), 24);
                rows[2]  = left.leftJustified(39, QLatin1Char(' ')) + QString::fromUtf8("│remote$ printf READY");
                rows[11] = QString(80, QChar(0x2500));
                rows[15] = QStringLiteral("Do you want to proceed?");
                rows[16] = QString::fromUtf8("❯ 1. Yes");
                rows[17] = QStringLiteral("  2. No");
                rows[19] = QString::fromUtf8("Esc to cancel · Tab to amend");
                rows[23] = QStringLiteral("[0] 0:ssh*                                  \"host\" 12:00");
                return rows;
            };
            scanOnce("tmux_shell_pane_right_above_claude_box_answered_accepted", sideBySide(QString()), 2, shippedArmed, "\r");
            scanOnce("tmux_transcript_left_shell_right_above_box_answered_accepted",
                     sideBySide(QString::fromUtf8("  ⎿ done")), 2, shippedArmed, "\r");
        }
        // The prompt path does not take a cursor above its prompt, even on a
        // row that reads as Claude Code's transcript.
        scanOnce("prompt_with_cursor_above_not_answered", padTo(grid({
            "  ⎿  \"**/watch-launch.ps1\"",
            "",
            "Do you want to run this command?",
            "❯ 1. Yes",
            "  2. No",
        }), 24), 0, allArmed, "");
        {
            // The prompt's rows reach its key hints; a cursor above the prompt, or
            // none known, is not at it.
            const QVector<QString> rows = padTo(grid({
                "Trust this folder?",
                "",
                "› 1. Trust and continue",
                "  2. Quit",
                "",
                "  enter continue · esc quit",
                "",
                "remote$ ",
            }), 12);
            QStringList lines;
            for (const QString &r : rows) lines.append(r);
            const AutoAnswerPromptMatch m = matchAutoAnswerPrompt(lines.join(QLatin1Char('\n')),
                                                                  autoAnswerRemotePhrases(), allArmed);
            check("prompt_rows_reach_the_key_hints", m.prompt && m.firstRow == 2 && m.lastRow == 5);
            for (bool box : {false, true}) {
                check(box ? "box_cursor_on_prompt_rows" : "cursor_on_prompt_rows",
                      autoAnswerCursorAtPrompt(rows, 2, 5, 2, box) && autoAnswerCursorAtPrompt(rows, 2, 5, 5, box));
                check(box ? "box_cursor_below_past_blank_rows" : "cursor_below_past_blank_rows",
                      autoAnswerCursorAtPrompt(rows, 2, 5, 6, box));
                check(box ? "box_cursor_below_a_shell_line_not_at_prompt" : "cursor_below_a_shell_line_not_at_prompt",
                      !autoAnswerCursorAtPrompt(rows, 2, 5, 7, box) && !autoAnswerCursorAtPrompt(rows, 2, 5, 11, box));
                check(box ? "box_cursor_unknown_not_at_prompt" : "cursor_unknown_not_at_prompt",
                      !autoAnswerCursorAtPrompt(rows, 2, 5, -1, box));
            }
            // Above: the prompt path never; a Claude Code box from any row.
            check("cursor_above_prompt_not_at_it", !autoAnswerCursorAtPrompt(rows, 2, 5, 0, false));
            check("cursor_above_box_at_it",
                  autoAnswerCursorAtPrompt(rows, 2, 5, 0, true)         // "Trust this folder?" at column 0
                  && autoAnswerCursorAtPrompt(rows, 2, 5, 1, true)      // blank
                  && autoAnswerCursorAtPrompt(QVector<QString>{QStringLiteral("  Search(pattern: ...)"), QString(), QString()}, 2, 2, 0, true));
        }
        {
            // A prompt answered (A), a Claude Code box in its place (B), then A
            // again: each is its own prompt and is answered once.
            const QVector<QString> a = padTo(grid({
                "Do you want to use this tool?",
                "❯ 1. Yes",
                "  2. No",
                "",
            }), 24);
            const QVector<QString> b = padTo(grid({
                "Do you want to proceed?",
                "❯ 1. Yes",
                "  2. No",
                "",
                "Esc to cancel · Tab to amend",
            }), 24);
            RemoteTab tab;
            QString phrase;
            const QString s1 = remoteScan(tab, a, 23, allArmed, phrase);
            const QString s2 = remoteScan(tab, b, 1, allArmed, phrase);
            const QString s3 = remoteScan(tab, a, 23, allArmed, phrase);
            const QString s4 = remoteScan(tab, a, 23, allArmed, phrase);
            check("ssh_tab_prompt_after_a_claude_box_answered_again",
                  s1 == QStringLiteral("\r") && s2 == QStringLiteral("\r") && s3 == QStringLiteral("\r") && s4.isEmpty());
        }
        // A shell line straight under the options, no blank row between: it is
        // not indented as an option's wrapped text, so it is not the prompt's.
        scanOnce("shell_line_right_under_options_not_answered", padTo(grid({
            "Do you want to run this command?",
            "❯ 1. Yes",
            "  2. No",
            "remote$ printf READY",
        }), 24), 3, allArmed, "");
        {
            // What does belong to the prompt: a label wrapped at its own column,
            // then the key hints -- Claude Code's, inside a box, under a blank row.
            const AutoAnswerPromptMatch m = matchAutoAnswerPrompt(QString::fromUtf8(
                "│ Do you want to proceed?\n"
                "│ ❯ 1. Yes\n"
                "│   2. Yes, and don't ask again for printf commands in\n"
                "│      /private/tmp/project\n"
                "│   3. No\n"
                "│\n"
                "│ Esc to cancel · Tab to amend\n"
                "remote$ \n"), autoAnswerRemotePhrases(), allArmed);
            check("prompt_rows_take_a_wrapped_label_and_key_hints", m.prompt && m.firstRow == 1 && m.lastRow == 6);
        }
        // Key names typed at the shell are not the prompt's key hints.
        scanOnce("shell_line_naming_keys_not_answered", padTo(grid({
            "Do you want to run this command?",
            "❯ 1. Yes",
            "  2. No",
            "",
            "remote$ echo enter esc",
        }), 24), 4, allArmed, "");
        scanOnce("shell_line_saying_press_enter_not_answered", padTo(grid({
            "Do you want to run this command?",
            "❯ 1. Yes",
            "  2. No",
            "",
            "remote$ echo Press enter to go",
        }), 24), 4, allArmed, "");
        {
            // One prompt, two paths: another AI's phrase edited to read as Claude
            // Code's question answers it with Enter before its footer is drawn;
            // the footer then arriving makes it a Claude Code box, which must not
            // get one too -- nor, the footer gone again, a second Enter.
            QVector<AutoAnswerPhrase> edited = defaults;
            for (AutoAnswerPhrase &p : edited)
                if (p.id == QStringLiteral("copilot.command")) p.text = QStringLiteral("Do you want to proceed?");
            setAutoAnswerPhrases(edited);
            const QSet<QString> armed = {QStringLiteral("claude.proceed"), QStringLiteral("copilot.command")};
            const QVector<QString> noFooter = padTo(grid({
                "Do you want to proceed?",
                "❯ 1. Yes",
                "  2. No",
            }), 24);
            const QVector<QString> withFooter = padTo(grid({
                "Do you want to proceed?",
                "❯ 1. Yes",
                "  2. No",
                "",
                "Esc to cancel · Tab to amend",
            }), 24);
            RemoteTab tab;
            QString phrase;
            const QString s1 = remoteScan(tab, noFooter, 1, armed, phrase);
            const QString s2 = remoteScan(tab, withFooter, 1, armed, phrase);
            const QString s3 = remoteScan(tab, noFooter, 1, armed, phrase);
            std::printf("    delayed footer: \"%s\" \"%s\" \"%s\"\n", s1 == QStringLiteral("\r") ? "Enter" : qPrintable(s1),
                        s2 == QStringLiteral("\r") ? "Enter" : qPrintable(s2), s3 == QStringLiteral("\r") ? "Enter" : qPrintable(s3));
            check("ssh_tab_delayed_footer_answered_once",
                  s1 == QStringLiteral("\r") && s2.isEmpty() && s3.isEmpty());
            // ...and the other way round: the box first, then the footer gone.
            RemoteTab tab2;
            const QString t1 = remoteScan(tab2, withFooter, 1, armed, phrase);
            const QString t2 = remoteScan(tab2, noFooter, 1, armed, phrase);
            check("ssh_tab_claude_answer_then_footer_gone_answered_once", t1 == QStringLiteral("\r") && t2.isEmpty());
            // The Enter lost: on the recheck the box, drawn whole by then and
            // still there, takes another, and is latched as a box from then on.
            RemoteTab tab3;
            const QString u1 = remoteScan(tab3, noFooter, 1, armed, phrase);
            const QString u2 = remoteScan(tab3, withFooter, 1, armed, phrase);
            const QString u3 = remoteScan(tab3, withFooter, 1, armed, phrase, true);
            const QString u4 = remoteScan(tab3, withFooter, 1, armed, phrase);
            const QString u5 = remoteScan(tab3, withFooter, 1, armed, phrase, true);
            check("ssh_tab_delayed_footer_recheck_answers_the_box",
                  u1 == QStringLiteral("\r") && u2.isEmpty() && u3 == QStringLiteral("\r") && u4.isEmpty()
                  && u5 == QStringLiteral("\r") && tab3.latchActive && tab3.fromBox);
            setAutoAnswerPhrases(defaults);
        }
        // A shell line holding a Claude Code footer's words is not its footer.
        scanOnce("shell_line_holding_footer_words_not_answered", padTo(grid({
            "Do you want to proceed?",
            "❯ 1. Yes",
            "  2. No",
            "",
            "remote$ echo 'Esc to cancel'",
        }), 24), 4, shippedArmed, "");
        // WebFetch's box has no footer, and needs none over ssh either.
        scanOnce("webfetch_box_without_footer_answered", padTo(grid({
            " Do you want to allow Claude to fetch this content?",
            " ❯ 1. Yes",
            "   2. Yes, and don't ask again for example.com",
            "   3. No, and tell Claude what to do differently",
        }), 24), 1, allArmed, "\r");
        {
            // Two Claude Code boxes for two commands, alike but for the command:
            // the second replaces the first before a scan sees the screen without
            // one. Each is answered.
            auto touchBox = [&](const char *command) {
                return padTo(grid({
                    command,
                    "",
                    "Do you want to proceed?",
                    "❯ 1. Yes",
                    "  2. No",
                    "",
                    "Esc to cancel · Tab to amend",
                }), 24);
            };
            RemoteTab tab;
            QString phrase;
            const QString s1 = remoteScan(tab, touchBox("touch /tmp/a"), 3, shippedArmed, phrase);
            const QString s2 = remoteScan(tab, touchBox("touch /tmp/b"), 3, shippedArmed, phrase);
            const QString s3 = remoteScan(tab, touchBox("touch /tmp/b"), 3, shippedArmed, phrase);
            check("ssh_tab_two_claude_boxes_for_two_commands_answered",
                  s1 == QStringLiteral("\r") && s2 == QStringLiteral("\r") && s3.isEmpty());
        }
        {
            // A box answered, its footer cleared for a scan by a redraw, then back:
            // still the one box, answered once. With the stock phrases.
            const QVector<QString> withFooter = padTo(grid({
                "Do you want to proceed?",
                "❯ 1. Yes",
                "  2. No",
                "",
                "Esc to cancel · Tab to amend",
            }), 24);
            const QVector<QString> footerCleared = padTo(grid({
                "Do you want to proceed?",
                "❯ 1. Yes",
                "  2. No",
            }), 24);
            RemoteTab tab;
            QString phrase;
            const QString s1 = remoteScan(tab, withFooter, 1, shippedArmed, phrase);
            const QString s2 = remoteScan(tab, footerCleared, 1, shippedArmed, phrase);
            const QString s3 = remoteScan(tab, withFooter, 1, shippedArmed, phrase);
            check("ssh_tab_box_redrawn_without_its_footer_answered_once",
                  s1 == QStringLiteral("\r") && s2.isEmpty() && s3.isEmpty());
        }

        // The other programs' phrases follow every list the app sets, one
        // without any Claude Code phrase too, and an empty list means none.
        {
            AutoAnswerPhrase narrowed;
            narrowed.id = QStringLiteral("codex.tool");
            narrowed.text = QStringLiteral("Allow the crt-plus MCP server to run tool \"list_tabs\"");
            narrowed.defaultEnabled = true;
            narrowed.setApart = true;
            setAutoAnswerPhrases({narrowed});
            const QVector<AutoAnswerPhrase> now = autoAnswerPhrasesOf(*codex);
            check("codex_phrase_edit_applies_without_claude_phrases",
                  now.size() == 1 && now.front().text == narrowed.text);
            setAutoAnswerPhrases({});
            check("an_empty_list_means_no_phrases", autoAnswerPhrasesOf(*codex).isEmpty());
            setAutoAnswerPhrases(defaults);
        }
    }

    std::printf("\n%s (%d failure%s)\n", g_fail ? "FAILURES" : "ALL PASS",
                g_fail, g_fail == 1 ? "" : "s");
    return g_fail ? 1 : 0;
}
CPP

SHARED="$SCRIPT_DIR/../shared"
SCREENS="$SCRIPT_DIR/../dev-tests/prompt-screens"

echo "==> Compiling app-side auto-answer detector test"
c++ -std=gnu++17 -stdlib=libc++ -Wno-error=implicit-function-declaration \
    -O2 -Wall -Wextra \
    -I"$INC" -I"$SHARED" -I"$QT_LIBS/QtCore.framework/Headers" -F"$QT_LIBS" \
    -o "$BIN" "$DRIVER" "$DET" "$SHARED/prompt_block.cpp" -framework QtCore

echo "==> Running tests"
DYLD_FRAMEWORK_PATH="$QT_LIBS" "$BIN" "$SCREENS"
