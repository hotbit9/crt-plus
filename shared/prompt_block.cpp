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

#include "prompt_block.h"

#include "local_protocol.h"

#include <algorithm>
#include <cctype>
#include <cstring>

namespace {

// Leading box border and whitespace removed, and the column where content
// starts (used to tell an option line from prose).
std::string strip_border(const std::string &line, size_t &content_col) {
    static const char *const kBorders[] = {"\xe2\x94\x82", "\xe2\x94\x83"};   // │ ┃
    size_t i = 0;
    for (;;) {
        if (i < line.size() && (line[i] == ' ' || line[i] == '\t')) { ++i; continue; }
        bool border = false;
        for (const char *b : kBorders)
            if (line.compare(i, 3, b) == 0) { i += 3; border = true; break; }
        if (!border) break;
    }
    content_col = i;
    std::string s = line.substr(i);
    // and the trailing border, if the line is boxed
    while (!s.empty() && (s.back() == ' ' || s.back() == '\t')) s.pop_back();
    for (const char *b : kBorders)
        if (s.size() >= 3 && s.compare(s.size() - 3, 3, b) == 0) { s.erase(s.size() - 3); break; }
    while (!s.empty() && (s.back() == ' ' || s.back() == '\t')) s.pop_back();
    return s;
}

// A pointer glyph at the start of `s`, and how many bytes it takes together with
// the space after it -- a plain one, or the no-break space Claude Code puts
// after the pointer of its input box. Copilot CLI drops the space when the
// pointed option is long ("❯2. Yes, and don't ask again ..."), so a glyph run
// straight into a number counts too; not for ">", which starts too much else.
size_t pointer_length(const std::string &s) {
    static const char *const kPointers[] = {
        "\xe2\x80\xba",  // ›  Codex
        "\xe2\x9d\xaf",  // ❯  Copilot, Claude Code
        "\xe2\x97\x8f",  // ●  Gemini
        "\xe2\x96\xb6",  // ▶
        "\xe2\x97\x89",  // ◉
        // Not "•": no CLI has been seen pointing with it, and Codex starts every
        // paragraph of an answer with one, numbered lists included.
        ">",                 //    Antigravity
    };
    for (const char *ptr : kPointers) {
        const size_t n = strlen(ptr);
        if (s.compare(0, n, ptr) != 0) continue;
        if (s.size() > n && s[n] == ' ') return n + 1;
        if (s.compare(n, 2, "\xc2\xa0") == 0) return n + 2;
        if (n > 1 && s.size() > n && isdigit(static_cast<unsigned char>(s[n]))) return n;
    }
    return 0;
}

// "1. Yes" -> "Yes"; anything else unchanged.
std::string without_number(const std::string &s) {
    size_t i = 0;
    while (i < s.size() && isdigit(static_cast<unsigned char>(s[i]))) ++i;
    if (i == 0 || i >= s.size() || s[i] != '.') return s;
    size_t j = i + 1;
    while (j < s.size() && s[j] == ' ') ++j;
    return j > i + 1 ? s.substr(j) : s;
}

bool looks_like_footer(const std::string &s) {
    static const char *const kHints[] = {"to navigate", "enter to", "Enter to", "Press enter",
                                         "esc to", "Esc to", "Navigate", "\xe2\x86\x91/\xe2\x86\x93"};
    for (const char *h : kHints)
        if (s.find(h) != std::string::npos) return true;
    return false;
}

std::vector<std::string> split_lines(const std::string &screen) {
    std::vector<std::string> lines;
    size_t start = 0;
    for (;;) {
        const size_t nl = screen.find('\n', start);
        lines.push_back(screen.substr(start, nl == std::string::npos ? std::string::npos : nl - start));
        if (nl == std::string::npos) break;
        start = nl + 1;
    }
    return lines;
}

std::string without_spaces(const std::string &s) {
    std::string out;
    for (char c : s)
        if (c != ' ' && c != '\t' && c != '\n' && c != '\r') out += c;
    return out;
}

// A row drawn with box-drawing characters (U+2500 to U+257F: ─ ━ ═ ╌ │ ╭ ╰ ...)
// and nothing else: a rule, or the top or bottom of a box. Every CLI seen so far
// draws one where one thing ends and another begins -- around a question, over
// a menu, under an input box -- so it is the one separator that says so
// itself, which a blank row does not.
bool is_rule_row(const std::string &line) {
    bool drawn = false;
    for (size_t i = 0; i < line.size();) {
        const unsigned char c = static_cast<unsigned char>(line[i]);
        if (c == ' ' || c == '\t') { ++i; continue; }
        // U+2500..U+257F is E2 94 80 .. E2 95 BF in UTF-8.
        if (c != 0xE2 || i + 2 >= line.size()) return false;
        const unsigned char second = static_cast<unsigned char>(line[i + 1]);
        if (second != 0x94 && second != 0x95) return false;
        drawn = true;
        i += 3;
    }
    return drawn;
}

// What a screen row is, for telling where a paragraph, a list or a box ends.
// Blank comes first: a row with nothing between a box's side borders is made of
// box-drawing characters too, and is an empty row of that box, not a rule.
enum class Row { Blank, Rule, Text };
Row row_kind(const std::string &line) {
    size_t col = 0;
    if (strip_border(line, col).empty()) return Row::Blank;
    return is_rule_row(line) ? Row::Rule : Row::Text;
}

// Whether a row begins with a pointer glyph, borders and spaces apart.
bool starts_with_pointer(const std::string &line) {
    size_t col = 0;
    return pointer_length(strip_border(line, col)) > 0;
}

// A screen line as an input box holds it: border, pointer and spaces removed.
std::string bare_line(const std::string &line) {
    size_t col = 0;
    std::string s = strip_border(line, col);
    const size_t n = pointer_length(s);
    if (n > 0) s.erase(0, n);
    return without_spaces(s);
}

// Whether `s`, a row with its border removed, is a pointer glyph and nothing
// else: the first row of an input box with nothing typed on it. The app trims the
// blanks a row ends with, so the space after the glyph is gone -- all but the
// no-break space of Claude Code's.
bool pointer_alone(const std::string &s) {
    const size_t n = pointer_length(s + ' ');
    return n > 0 && n >= s.size();
}

// The list of options around the pointer on `pointed_line`, if it is one.
// `whole` says whether the list can be addressed by number: see find_prompt.
bool prompt_at(const std::vector<std::string> &lines, int pointed_line, PromptBlock &block, bool &whole) {
    size_t label_col = 0;
    {
        size_t col = 0;
        strip_border(lines[pointed_line], col);
        // The pointer is ONE column however many bytes it takes (❯ is three):
        // the other options put a space there, then a space, then their text.
        label_col = col + 2;
    }

    // Numbered lists ("1. Yes") begin an option only on a numbered line; in an
    // unnumbered list every line at the label column does. Any other non-blank,
    // non-footer line inside the group is the CONTINUATION of a long option that
    // wrapped -- Antigravity wraps at column 0, Copilot inside its box at the
    // label column -- and belongs to the option above it. A blank line, a rule
    // or box border, or a footer ends the group: a list does not run on through
    // the line that closes its box into whatever is on the other side of it.
    auto is_numbered = [](const std::string &s) {
        size_t i = 0;
        while (i < s.size() && isdigit(static_cast<unsigned char>(s[i]))) ++i;
        return i > 0 && i < s.size() && s[i] == '.';
    };
    // The number a numbered line carries ("12. Yes" -> 12).
    auto number_of = [](const std::string &s) {
        unsigned n = 0;
        constexpr size_t kMaxDigits = 6;     // longer than any option number, and n cannot overflow
        for (size_t i = 0; i < s.size() && i < kMaxDigits && isdigit(static_cast<unsigned char>(s[i])); ++i)
            n = n * 10 + static_cast<unsigned>(s[i] - '0');
        return n;
    };
    {
        size_t col = 0;
        const std::string s = strip_border(lines[pointed_line], col);
        block.numbered = is_numbered(s.substr(pointer_length(s)));
    }
    enum Kind { None, Option, Continuation };
    // `number` is set for an Option of a numbered list, and only then.
    auto kind_at = [&](int i, PromptOption &out, unsigned &number) -> Kind {
        size_t col = 0;
        std::string s = strip_border(lines[i], col);
        if (row_kind(lines[i]) != Row::Text) return None;
        const size_t n = pointer_length(s);
        if (n > 0) {
            // In a numbered list a pointed line with no number is something
            // else under the list (Claude Code: "● High effort"), and ends it.
            if (block.numbered && !is_numbered(s.substr(n))) return None;
            out.pointed = true;
            out.label = without_number(s.substr(n));
            if (block.numbered) out.number = number = number_of(s.substr(n));
            return Option;
        }
        // A numbered option may sit a column off: Copilot CLI starts a long
        // one a column to the left of its neighbours.
        const bool starts_option = block.numbered
                                       ? is_numbered(s) && col + 1 >= label_col && col <= label_col + 1
                                       : col == label_col;
        // The footer test comes AFTER the option test: "3. No (Esc to stop)" is
        // an option that happens to mention Esc, not the "esc to cancel" footer.
        if (!starts_option && looks_like_footer(s)) return None;
        out.pointed = false;
        out.label = starts_option ? without_number(s) : s;
        out.number = 0;
        if (starts_option && block.numbered) out.number = number = number_of(s);
        return starts_option ? Option : Continuation;
    };

    // Downwards: options and their continuations, until the group ends.
    int first = pointed_line, last = pointed_line;
    PromptOption probe;
    unsigned number = 0, first_number = 0;
    kind_at(pointed_line, probe, first_number);
    while (last + 1 < static_cast<int>(lines.size()) && kind_at(last + 1, probe, number) != None) ++last;
    // Upwards: the option above, however many rows it wrapped over. Its first row
    // is looked for past ALL of its continuation rows -- a fixed few would drop a
    // longer option and shift every number under it -- and what bounds the search
    // is the list itself, not a count:
    //  - the group: a blank row, a rule, a footer or the top of the screen ends it,
    //    and continuation rows with no option over them by then are the prose that
    //    introduces the list, not part of it;
    //  - in a numbered list, the numbers: the option above carries a SMALLER number
    //    than the one under it, so numbered prose over a list ("1. Read the file",
    //    "2. Edit it", set on "1. Yes") is never taken for more options, and nothing
    //    is looked for above option 1 but a 0. The one exception is an option 0
    //    that closes a list ("1. Bad", "2. Fine", "0. Dismiss"): over it, any
    //    number but another 0.
    // A list with no numbers has only the first bound. There a row at the label
    // column over continuation rows IS an option's first row, by the only
    // definition such a list allows; the one CLI seen with such a list
    // (Antigravity) sets its prose at the first column, where it cannot be one.
    for (;;) {
        int above = first - 1;
        Kind k = None;
        while (above >= 0 && (k = kind_at(above, probe, number)) == Continuation) --above;
        if (above < 0 || k != Option) break;
        if (block.numbered && (first_number == 0 ? number == 0 : number >= first_number)) break;
        first = above;
        first_number = number;
    }

    block.options.clear();
    block.signature.clear();
    for (int i = first; i <= last; ++i) {
        PromptOption option;
        const Kind k = kind_at(i, option, number);
        if (k == None) continue;
        if (k == Continuation) {
            if (!block.options.empty()) block.options.back().label += " " + option.label;
        } else {
            if (option.pointed) block.pointed = block.options.size();
            block.options.push_back(option);
        }
        block.signature += lines[i] + "\n";
    }
    block.first_line = static_cast<size_t>(first);
    block.last_line = static_cast<size_t>(last);
    // Numbers are how an answer is addressed ("option 2"). A numbered list that
    // does not start at 1 has its top missing -- scrolled off the screen, or not
    // read for a reason nobody has met yet -- and every number would land on
    // another option than the one the screen shows beside it.
    whole = !block.numbered || first_number == 1;
    return block.options.size() >= 2;
}

// Lower case (ASCII) with every run of spaces made one, for comparing wording.
std::string folded(const std::string &s) {
    std::string out;
    bool space = false;
    for (char c : s) {
        if (c == ' ' || c == '\t' || c == '\n' || c == '\r') { space = !out.empty(); continue; }
        if (space) out += ' ';
        space = false;
        out += static_cast<char>(tolower(static_cast<unsigned char>(c)));
    }
    return out;
}

// Whether a row of the Claude Code box over row `line` passes `test`, given the
// row with its border removed: the rows over `line` up to the box's top rule (a
// row of U+2500 alone) or a finished call of the transcript ("⏺"), or the top of
// the screen. Its own rows only: a dashed rule inside the box does not end the search.
template <typename Test>
bool claude_box_row(const std::vector<std::string> &lines, size_t line, Test test) {
    static const std::string kBoxTop = "\xe2\x94\x80";   // ─
    static const std::string kCall = "\xe2\x8f\xba";     // ⏺
    for (size_t i = std::min(line, lines.size()); i-- > 0;) {
        size_t col = 0;
        const std::string row = strip_border(lines[i], col);
        if (row.compare(0, kCall.size(), kCall) == 0) return false;
        bool top = !row.empty() && row.size() % kBoxTop.size() == 0;
        for (size_t at = 0; top && at < row.size(); at += kBoxTop.size())
            top = row.compare(at, kBoxTop.size(), kBoxTop) == 0;
        if (top) return false;
        if (test(row)) return true;
    }
    return false;
}

// Whether `block` is Claude Code's folder-trust question: "Yes, I trust this
// folder" among its options, and a row of the same box over them opening with
// the question's own words, "Quick safety check:". Both, because each alone is
// another program's too: Antigravity CLI asks its trust question with the very
// same options, and the words can stand in an AI's output over a list of its own.
// Any box with both is that question, whatever else it lists -- hooks, MCP
// servers, a home folder, other options -- and however it is laid out.
bool claude_trust_box(const std::vector<std::string> &lines, const PromptBlock &block) {
    static const std::string kQuestion = "Quick safety check:";
    static const std::string kYes = "yes, i trust this folder";   // as label_core gives it
    const bool yes = std::any_of(block.options.begin(), block.options.end(),
                                 [](const PromptOption &option) { return label_core(option.label) == kYes; });
    return yes && claude_box_row(lines, block.first_line, [](const std::string &row) {
               return row.compare(0, kQuestion.size(), kQuestion) == 0;
           });
}

}  // namespace

// An option's label without the description some menus put in a second column.
std::string label_core(const std::string &label) {
    const size_t gap = label.find("  ");
    return folded(gap == std::string::npos ? label : label.substr(0, gap));
}

std::string question_text(const std::string &screen, const PromptBlock &block, bool set_apart) {
    const std::vector<std::string> lines = split_lines(screen);
    // The question is found by WHERE it is, not by what it looks like: it is the
    // text set on the list. The paragraph nearest over the list is the question,
    // always and whole -- every row of it, however many it wrapped over ("Do you
    // want to create" / a path over three rows / "probe.txt?").
    //
    // Some CLIs set one paragraph of their own between the question and the list:
    // Antigravity's and Gemini's trust questions put an explanation there, Codex an
    // MCP tool's arguments. A row of the person's list says whether ITS question is
    // set apart that way (`set_apart`), and only then is that paragraph reached over.
    // Every other row reads the prompt's own words alone -- which matters, because
    // in a tab CRT Plus answers by itself the paragraph over the prompt is the
    // WORKER'S OWN OUTPUT: it could otherwise print a phrase from the person's list
    // over a question they never listed and have it answered.
    //
    // A paragraph is reached across one or two blank rows (two is the most seen:
    // Gemini) and never across a rule or a box border, which is where a CLI says
    // that something else begins. Further off is not "over the list".
    constexpr size_t kMaxBlankRows = 2;
    auto text_at = [&](size_t i) {
        size_t col = 0;
        return strip_border(lines[i], col);
    };
    // The paragraph over row `under`, as [from, to) and its text; false when there
    // is none within reach.
    auto paragraph_over = [&](size_t under, size_t &from, std::string &text) {
        size_t i = under, blank = 0;
        while (i > 0 && row_kind(lines[i - 1]) == Row::Blank) { --i; ++blank; }
        if (blank > kMaxBlankRows || i == 0 || row_kind(lines[i - 1]) != Row::Text) return false;
        const size_t to = i;
        while (i > 0 && row_kind(lines[i - 1]) == Row::Text) --i;
        from = i;
        text.clear();
        for (size_t row = from; row < to; ++row) text += text_at(row) + " ";
        return true;
    };
    size_t from = 0;
    std::string question, over;
    if (!paragraph_over(std::min(block.first_line, lines.size()), from, question)) return std::string();
    if (set_apart && paragraph_over(from, from, over)) question = over + question;
    return question;
}

bool question_contains(const std::string &screen, const PromptBlock &block, const std::string &phrase,
                       bool set_apart) {
    const std::string wanted = folded(phrase);
    if (wanted.empty()) return false;
    const std::string question = question_text(screen, block, set_apart);
    return !question.empty() && folded(question).find(wanted) != std::string::npos;
}

bool answer_names_option(const PromptBlock &block, size_t target, const std::string &answer) {
    const std::string wanted = folded(answer);
    if (wanted.empty() || target >= block.options.size()) return false;
    size_t equal = 0, equalling = 0, starts = 0, starting = 0;
    for (size_t i = 0; i < block.options.size(); ++i) {
        const std::string core = label_core(block.options[i].label);
        if (core == wanted) { equal = i; ++equalling; }
        if (core.compare(0, wanted.size(), wanted) == 0) { starts = i; ++starting; }
    }
    // One option, either way. Two options with one core ("Allow  once", "Allow
    // for this project") are told apart by their description columns alone --
    // which a menu redraws as it pleases -- so an answer that fits both names
    // neither, and this question waits for the person.
    if (equalling > 0) return equalling == 1 && equal == target;
    return starting == 1 && starts == target;
}

// The live question is the LAST pointed line on screen that heads a list: a
// pointer glyph also marks lines that are no option at all -- a prompt already
// sent, an empty input box, a setting shown under a menu -- and those are
// passed over. A numbered list that cannot be read from its option 1 is not
// passed over: it is the live question, and it is not handed out, because an
// answer given by number would land on another option. Looking further up the
// screen instead would answer a question that is no longer the one being asked.
// Claude Code's folder-trust question is not handed out, nor passed over, the
// same way: see prompt_block.h.
bool find_prompt(const std::string &screen, PromptBlock &block) {
    const std::vector<std::string> lines = split_lines(screen);
    unsigned candidates = 0;
    for (int i = static_cast<int>(lines.size()) - 1; i >= 0; --i) {
        if (!starts_with_pointer(lines[i])) continue;
        if (++candidates > 32) return false;  // bounded work; never answer an ambiguous screen
        PromptBlock found;
        bool whole = false;
        if (!prompt_at(lines, i, found, whole)) continue;
        if (!whole || claude_trust_box(lines, found)) return false;
        block = found;
        return true;
    }
    return false;
}

namespace {

// Options side by side on one line, the pointer before the chosen one ("❯ Yes,
// install      No, thanks", Copilot CLI) -- and not necessarily at the start of
// the line: that menu has artwork to its left. Two or more chunks of text set
// apart by a run of spaces, after a pointer glyph that is not the ambiguous ">".
// One chunk after a pointer is an input box, and does not count -- unless text
// with a column gap stands BEFORE the pointer, which puts it on the last option.
constexpr size_t kColumnGap = 3;      // the run of spaces that sets two columns apart

bool options_side_by_side(const std::string &line) {
    static const char *const kGlyphs[] = {"\xe2\x80\xba ", "\xe2\x9d\xaf ", "\xe2\x97\x8f ",
                                          "\xe2\x96\xb6 ", "\xe2\x97\x89 "};       // › ❯ ● ▶ ◉
    for (const char *glyph : kGlyphs) {
        const size_t at = line.find(glyph);
        if (at == std::string::npos) continue;
        size_t col = 0;
        const std::string rest = strip_border(line.substr(at + strlen(glyph)), col);
        const size_t gap = rest.find(std::string(kColumnGap, ' '));
        if (gap != std::string::npos && gap > 0 && rest.find_first_not_of(' ', gap) != std::string::npos)
            return true;
        // The pointer may rest on the LAST option: then the others are before it.
        // Text, a run of spaces, the pointer. (Artwork or a border alone before
        // the pointer is not text: it has no letters.)
        const std::string before = line.substr(0, at);
        const size_t end_of_text = before.find_last_not_of(' ');
        if (end_of_text == std::string::npos) continue;             // nothing before it but blank
        bool letters = false;
        for (size_t i = 0; !letters && i <= end_of_text; ++i)
            letters = isalpha(static_cast<unsigned char>(before[i]));
        if (letters && before.size() - 1 - end_of_text >= kColumnGap && !rest.empty()) return true;
    }
    return false;
}

}  // namespace

bool claude_mcp_tool_box(const std::string &screen, size_t line) {
    static const std::string kMarker = "(MCP)";
    return claude_box_row(split_lines(screen), line, [](const std::string &row) {
        return row.size() >= kMarker.size() && row.compare(row.size() - kMarker.size(), kMarker.size(), kMarker) == 0;
    });
}

bool question_on_screen(const std::string &screen) {
    const std::vector<std::string> lines = split_lines(screen);
    for (size_t i = 0; i < lines.size(); ++i) {
        if (!options_side_by_side(lines[i])) continue;
        size_t col = 0;
        for (size_t j = i + 1; j < lines.size() && j <= i + 3; ++j)
            if (looks_like_footer(strip_border(lines[j], col))) return true;
    }
    unsigned candidates = 0;
    for (int i = static_cast<int>(lines.size()) - 1; i >= 0; --i) {
        if (!starts_with_pointer(lines[i])) continue;
        if (++candidates > 32) return true;   // bounded work; keep typing out on uncertainty
        PromptBlock block;
        bool whole = false;     // not asked for: a list with its top cut off is a question all the same
        if (!prompt_at(lines, i, block, whole)) continue;
        // Real numbered permission menus may have no footer at all.
        if (block.numbered) return true;
        size_t col = 0;
        for (size_t j = block.last_line + 1; j < lines.size() && j <= block.last_line + 3; ++j)
            if (looks_like_footer(strip_border(lines[j], col))) return true;
    }
    return false;
}

namespace {

// How far in from a box's left edge its own rows may start: the one space a side
// border puts before them. Anything further in is what the box holds.
constexpr size_t kBoxInset = 1;

// The column a row begins on: the blank before its first character. A box begins
// on one column -- its side border's, or its pointer's when it has no border --
// and the rule or border that closes it begins there too.
size_t left_edge(const std::string &line) {
    size_t i = 0;
    while (i < line.size() && (line[i] == ' ' || line[i] == '\t')) ++i;
    return i;
}

// How many columns in from the left edge of its box a row's content starts: the
// spaces before it, counted from the box's side border when it has one.
size_t indent_of(const std::string &line) {
    size_t i = 0, indent = 0;
    while (i < line.size()) {
        if (line[i] == ' ' || line[i] == '\t') { ++i; ++indent; continue; }
        if (line.compare(i, 3, "\xe2\x94\x82") != 0 && line.compare(i, 3, "\xe2\x94\x83") != 0) break;   // │ ┃
        i += 3;
        indent = 0;
    }
    return indent;
}

// Whether the box beginning on column `edge` closes right under its row `last`,
// blank rows apart: at the end of the screen, or at the rule that closes it. That
// rule begins where the box does and is not set in within it. Box-drawing
// characters anywhere else under the text are a row of the draft -- a divider the
// person typed, "|----" and all -- and what follows them is theirs too. `next` is
// left on the first row under `last` that is not blank.
bool closes_after_blanks(const std::vector<std::string> &lines, size_t last, size_t edge, size_t &next) {
    next = last + 1;
    while (next < lines.size() && row_kind(lines[next]) == Row::Blank) ++next;
    return next == lines.size() || (row_kind(lines[next]) == Row::Rule && left_edge(lines[next]) == edge &&
                                    indent_of(lines[next].substr(edge)) <= kBoxInset);
}

// Whether the input box whose text ends on row `last` holds nothing under that
// text. What closes a box, as the real ones do it:
//  - a rule or a box border (Claude Code, Copilot, Antigravity): under the
//    text and down to that row there may be blank rows only. A blank row
//    does not close such a box: a draft with an empty line in it has one inside.
//  - nothing drawn at all (Codex, Gemini CLI): then the box runs to the end of
//    the screen, and the one thing that may stand there is a status block set
//    off by a blank row, with nothing after it: one row (Codex, "model ·
//    folder") or two set one on the other (Gemini CLI: the names of three
//    values, then the values). Anything more means the first was the person's.
// A row of text set DIRECTLY under the text is always more of the box, whatever
// it says: a status row and one more row of a draft look the same.
// `edge` is the column the box begins on, from its pointer's row.
bool box_ends_after(const std::vector<std::string> &lines, size_t last, size_t edge) {
    size_t i = 0;
    if (closes_after_blanks(lines, last, edge, i)) return true;
    if (i == last + 1) return false;              // no blank row under the text
    size_t below = i + 1;
    if (below < lines.size() && row_kind(lines[below]) == Row::Text) ++below;   // the block's second row
    for (; below < lines.size(); ++below)
        if (row_kind(lines[below]) != Row::Blank) return false;
    return true;
}

}  // namespace

unsigned count_alone_on_a_line(const std::string &screen, const std::string &text) {
    const std::string wanted = without_spaces(text);
    if (wanted.empty()) return 0;
    const std::vector<std::string> lines = split_lines(screen);
    unsigned count = 0;
    for (size_t i = 0; i < lines.size(); ++i) {
        // It has to START at a pointer: that is where an input box begins. Text
        // that merely fills a row by itself may be the last line of a draft whose
        // first line, with the pointer, is a row or two further up.
        if (!starts_with_pointer(lines[i])) continue;
        // And that pointer has to be the BOX's, which stands at the box's left
        // edge. The later rows of what a box holds are set in under its text, two
        // columns along (so in all five CLIs a pasted line was read from), and a
        // row of a draft that happens to begin with ">" -- a quotation the person
        // was about to fill in -- is one of those, not the start of a box.
        if (indent_of(lines[i]) > kBoxInset) continue;
        std::string sofar;
        for (size_t j = i; j < lines.size(); ++j) {
            // Only the box's first row has a pointer to leave out. The rows the
            // text wrapped onto are compared as they are: a ">" that begins one is
            // the text's, wrapped just before it.
            size_t col = 0;
            const std::string piece = j == i ? bare_line(lines[j]) : without_spaces(strip_border(lines[j], col));
            if (piece.empty() || wanted.compare(sofar.size(), piece.size(), piece) != 0) break;
            sofar += piece;
            if (sofar.size() == wanted.size()) {
                // The text is all there. It is ALONE only if the box ends with it:
                // a draft may go on under it just as well as over it.
                if (box_ends_after(lines, j, left_edge(lines[i]))) ++count;
                i = j;        // found or not, those rows are that box's: the scan goes on after them

                break;
            }
        }
    }
    return count;
}

unsigned count_anywhere(const std::string &screen, const std::string &text) {
    const std::string wanted = without_spaces(text);
    if (wanted.empty()) return 0;
    std::string all;
    for (const std::string &line : split_lines(screen)) {
        size_t col = 0;
        all += without_spaces(strip_border(line, col));
    }
    unsigned count = 0;
    for (size_t at = all.find(wanted); at != std::string::npos; at = all.find(wanted, at + wanted.size()))
        ++count;
    return count;
}

bool draft_under_empty_input_row(const std::string &screen) {
    const std::vector<std::string> lines = split_lines(screen);
    for (size_t i = lines.size(); i-- > 0;) {
        if (indent_of(lines[i]) > kBoxInset) continue;
        size_t col = 0;
        const std::string s = strip_border(lines[i], col);
        const bool alone = pointer_alone(s);
        if (!alone && pointer_length(s) == 0) continue;
        // The lowest pointer at a box's edge is the input box's. With anything
        // beside it -- what is typed, or an empty box's placeholder -- the second
        // look sees whether a line sits alone there.
        size_t next = 0;
        return alone && !closes_after_blanks(lines, i, left_edge(lines[i]), next);
    }
    return false;
}

uint8_t ai_on_screen(const std::string &screen) {
    std::vector<std::string> lines = split_lines(screen);
    while (!lines.empty() && row_kind(lines.back()) == Row::Blank) lines.pop_back();
    size_t at = lines.size();
    for (size_t i = lines.size(); i-- > 0;) {
        if (indent_of(lines[i]) > kBoxInset) continue;
        size_t col = 0;
        const std::string s = strip_border(lines[i], col);
        if (pointer_length(s) > 0 || pointer_alone(s)) {
            at = i;
            break;
        }
    }
    if (at == lines.size()) return TAB_AI_ANY;
    size_t col = 0;
    const std::string first = strip_border(lines[at], col);
    const bool chevron = first.compare(0, 3, "\xe2\x9d\xaf") == 0;   // ❯
    const bool guillemet = first.compare(0, 3, "\xe2\x80\xba") == 0; // ›
    const bool angle = first.compare(0, 1, ">") == 0;
    if (!chevron && !guillemet && !angle) return TAB_AI_ANY;          // a menu's pointer
    // The box's text: its first row and the rows set in under it.
    const size_t edge = left_edge(lines[at]);
    size_t last = at;
    while (last + 1 < lines.size() && row_kind(lines[last + 1]) == Row::Text && left_edge(lines[last + 1]) > edge)
        ++last;
    const bool ruled_above = at > 0 && row_kind(lines[at - 1]) == Row::Rule;
    size_t next = 0;
    if (closes_after_blanks(lines, last, edge, next) && next < lines.size()) {
        if (!ruled_above || guillemet || lines.size() - next - 1 > 3) return TAB_AI_ANY;
        if (angle) return TAB_AI_ANTIGRAVITY;
        static const char *const kCopilotHints[] = {"/ commands", "? help", "@ files", "# issues"};
        for (size_t i = next + 1; i < lines.size(); ++i)
            for (const char *hint : kCopilotHints)
                if (lines[i].find(hint) != std::string::npos) return TAB_AI_COPILOT;
        return TAB_AI_CLAUDE;
    }
    if (ruled_above || chevron) return TAB_AI_ANY;
    size_t i = last + 1;
    if (i == lines.size() || row_kind(lines[i]) != Row::Blank) return TAB_AI_ANY;
    while (row_kind(lines[i]) == Row::Blank) ++i;      // the last row is not blank
    if (lines.size() - i > 2) return TAB_AI_ANY;
    for (; i < lines.size(); ++i)
        if (row_kind(lines[i]) != Row::Text) return TAB_AI_ANY;
    return guillemet ? TAB_AI_CODEX : TAB_AI_GEMINI;
}
