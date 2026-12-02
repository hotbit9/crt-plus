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

#ifndef CRT_PROMPT_BLOCK_H
#define CRT_PROMPT_BLOCK_H

#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

// Recognising a question on a terminal screen, given as plain text.
//
// Every AI CLI seen so far (Claude Code, Codex, Copilot CLI, Gemini CLI,
// Antigravity CLI) asks the same way: a list of options, one of them marked by
// a pointer at the start of its line, the others aligned under it -- numbered
// ("1. Yes") or not ("Yes, I trust this folder"). Boxes, footers ("↑/↓ to
// navigate") and question text sit around the list. The list is what matters,
// and the live one is headed by the LAST pointed line on screen that has a list
// around it.
//
// Two users share this file so that they agree on what a question is: crtplus,
// which answers one (answer_prompt), and the daemon, which must never type a
// notice into one (the nudge).

struct PromptOption {
    std::string label;
    bool pointed = false;
    unsigned number = 0;           // the number shown beside it, in a numbered list
};

struct PromptBlock {
    std::vector<PromptOption> options;
    size_t pointed = 0;            // index into options
    bool numbered = false;         // "1. Yes" lists, as against bare "Yes"
    std::string signature;         // the option lines as read, for change detection
    size_t first_line = 0;         // the screen lines the list starts and ends on
    size_t last_line = 0;
};

// The live question on `screen`, if there is one: at least two options, one of
// them pointed at. An option may wrap over any number of rows; what bounds the
// list is a blank row, a rule or box border, a footer -- and, in a numbered
// list, the numbers, which fall going up (an option 0 may close one, as in
// "0. Dismiss"). A numbered list that does not start
// at option 1 (its top is off the screen) is NOT handed out: an answer given by
// number would land on another option than the one shown beside that number.
//
// Nor is Claude Code's folder-trust question ("Quick safety check: ..." over
// "Yes, I trust this folder"), whatever its box lists: the app answers that one
// by itself, under a switch of its own, with keys it checks one look at a time,
// and only that switch may. Every answerer of a listed question reads the screen
// with this function -- the daemon's, a helper's keys and the check the daemon
// makes of them, the app's prompt path -- and a row of the person's list that
// happened to fit that box (its question reads "Security guide") would have
// one of them press keys into it too. The box is the live question all the same,
// so nothing further up is handed out in its place, and question_on_screen still
// counts it: no notice is typed into it.
bool find_prompt(const std::string &screen, PromptBlock &block);

// The person's list of answerable questions (MSG_TAB_RULES) is matched with the
// two functions below. A row allows one answer to one question.

// Whether the question asked above `block` contains `phrase`. The question is
// found by where it is, not by looking for a question mark up the screen: it is
// the paragraph nearest over the list, whole, however many rows it wrapped over.
//
// `set_apart` is the row's own say on whether its question may sit ONE paragraph
// further up, with a paragraph of the CLI's between -- an explanation
// (Antigravity, Gemini) or an MCP tool's arguments (Codex). It is off for every
// other row on purpose: in a tab CRT Plus answers by itself, the paragraph over
// the prompt is the worker AI's own output, and a row that reached over it could
// be made to answer a question the person never listed.
//
// A paragraph is reached across at most two blank rows and never across a rule or
// a box border. Borders removed, compared without regard to case or spacing.
bool question_contains(const std::string &screen, const PromptBlock &block, const std::string &phrase,
                       bool set_apart);
// The question over `block` exactly as question_contains reads it: the paragraph
// nearest over the list and, with `set_apart`, the paragraph over that one too,
// borders removed and rows joined by spaces. Empty when no paragraph is within reach.
std::string question_text(const std::string &screen, const PromptBlock &block, bool set_apart);

bool answer_names_option(const PromptBlock &block, size_t target, const std::string &answer);

// The core of an option's label, as answer_names_option compares it: the label
// without the description some menus set in a second column after a run of
// spaces ("Allow      Run the tool and continue." -> "allow"), in lower case and
// with every run of spaces made one. For a caller that must tell whether two
// labels name the same option by the same cut, rather than copy it.
std::string label_core(const std::string &label);

// Whether a question is on `screen`, for a caller that must keep out of one and
// cannot test it by pressing a key. Stricter than find_prompt about unnumbered lists:
// text a person typed after a prompt glyph and that wrapped onto a
// second line has exactly that shape, so such a list counts only with its key
// hints ("enter to confirm") within a few lines under it, as the real ones have
// had. Numbered menus count even without hints, to keep typing out of permission prompts. Any list on the screen counts,
// not only the last, and so do options set
// side by side on one pointed line with key hints under them.
bool question_on_screen(const std::string &screen);

// Whether the Claude Code permission box over line `line` of `screen` (its
// question's row, or its list's first) is for an MCP tool: Claude Code ends the
// row that names the tool with "(MCP)". Looked for in the rows over `line` up to
// the box's top rule (a row of U+2500 alone) or a finished call of the
// transcript ("⏺"), or the top of the screen. Its own rows only: a dashed rule
// inside the box does not end the search. In a short window that row can be
// scrolled out of view, and the box then reads as one for any other tool.
bool claude_mcp_tool_box(const std::string &screen, size_t line);

// How many times `text` sits on `screen` as the WHOLE content of an input box,
// wrapped over as many rows as it needs. A caller presses Enter on the strength
// of this, so all of the box is accounted for:
//  - it starts right after the box's pointer, which stands at the box's left
//    edge: text further down, or after a ">" that begins a later row of a draft,
//    may be the end of a draft. The rows it wrapped onto are compared as they
//    are, a ">" that begins one included;
//  - nothing else is beside it;
//  - the box ends under it: down to the rule or border that closes the box, or
//    to the end of the screen, there are blank rows only. A box with no border
//    (Codex, Gemini CLI) may have one more thing under it, set off by a blank
//    row and last on the screen: its status block, of one row or two. A row of
//    text DIRECTLY under the text is always taken as more of the box -- a draft
//    going on -- and so is anything more than that block below.
// Spaces are ignored, because a wrap eats them.
unsigned count_alone_on_a_line(const std::string &screen, const std::string &text);

// How many times `text` appears on `screen` at all, spaces and line breaks
// ignored -- alone or run together with something else. Pointers are not left
// out: a ">" that begins a row `text` wrapped onto is part of it.
unsigned count_anywhere(const std::string &screen, const std::string &text);

// Whether the input box on `screen` holds a draft that a look after a paste could
// not tell from an empty box: the box's first row -- the lowest that starts with a
// pointer at a box's left edge -- shows the pointer and nothing beside it, and
// more follows under it before the box closes (blank rows apart, at the end of the
// screen or at the rule under the box). The person began a draft with an empty
// line and left the cursor on it: a line pasted there sits alone on that row, and
// the rows of theirs under it look like a status block to count_alone_on_a_line.
// An empty box with no border (Codex, Gemini CLI) shows its placeholder beside
// the pointer, and one with rules shows them right under it: neither is this.
bool draft_under_empty_input_row(const std::string &screen);

// Which AI tool's input box `screen` shows as the last thing on it: one of the
// TAB_AI_* of local_protocol.h, or TAB_AI_ANY when it shows none -- a shell prompt, a
// menu (which stands where the box was), anything else. For a tab whose
// foreground names no AI tool, as down a remote login it names only ssh. Each
// tool is known by its box, the lowest pointer at a box's edge:
//  - Claude Code: "❯" between two rules, at most three rows under the lower one;
//    Copilot CLI draws the same, and is told apart by its key hints under the
//    box ("/ commands", "? help", "@ files", "# issues");
//  - Antigravity CLI: ">" between two rules, the same way;
//  - Codex ("›") and Gemini CLI (">"): no rules, the text set off by a
//    blank row from a status block of one or two rows, last on the screen.
// A screen that shows a tool's box and a shell prompt under it, left by a tool
// that exited, is not told from that tool at work: a line pasted there lands
// at no box's pointer, so count_alone_on_a_line never lets it be entered.
uint8_t ai_on_screen(const std::string &screen);

#endif
