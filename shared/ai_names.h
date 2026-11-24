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

#pragma once

// The AI CLIs CRT Plus knows, in the order Settings lists them. One table for
// the daemon and crt-note alike: the prefix a row of the person's two lists
// carries in its id, the program as a tab's foreground names it, the value bits
// 4-6 of a rule's flags carry (TAB_AI_*, see local_protocol.h), and the name people
// use. The shells a handed-over tab may be typed into are listed at the end.

#include "local_protocol.h"

#include <cstdint>
#include <cstring>

struct AiName {
    const char *prefix;    // of a row's id: "codex" in "codex.user.1790000000000"
    const char *program;   // the foreground process: "agy" is Antigravity CLI
    uint8_t     wire;      // TAB_AI_*
    const char *label;     // what people call it
};

inline constexpr AiName kAiNames[] = {
    {"claude",      "claude",  TAB_AI_CLAUDE,      "Claude Code"},
    {"codex",       "codex",   TAB_AI_CODEX,       "Codex"},
    {"gemini",      "gemini",  TAB_AI_GEMINI,      "Gemini CLI"},
    {"copilot",     "copilot", TAB_AI_COPILOT,     "Copilot CLI"},
    {"antigravity", "agy",     TAB_AI_ANTIGRAVITY, "Antigravity CLI"},
};

// The AI whose program is `name`, or TAB_AI_ANY when it is not one of the five.
inline uint8_t ai_of_program(const char *name) {
    for (const AiName &ai : kAiNames)
        if (strcmp(name, ai.program) == 0) return ai.wire;
    return TAB_AI_ANY;
}

// The AI a rule's flags byte names. A value the table does not know reads as
// TAB_AI_ANY.
inline uint8_t ai_of_rule_flags(uint8_t flags) {
    const uint8_t ai = static_cast<uint8_t>((flags & TAB_RULE_AI_MASK) >> TAB_RULE_AI_SHIFT);
    return ai > TAB_AI_ANTIGRAVITY ? TAB_AI_ANY : ai;
}

// Whether a rule for `rule_ai` counts in a tab whose foreground runs `tab_ai`:
// a TAB_AI_ANY row in every tab, another row only in its own AI's tab. A tab
// with no known AI (`tab_ai` TAB_AI_ANY) gets the TAB_AI_ANY rows alone.
inline bool ai_rule_fits(uint8_t rule_ai, uint8_t tab_ai) {
    return rule_ai == TAB_AI_ANY || rule_ai == tab_ai;
}

// The programs a line may be typed into as a command, in a tab the person handed
// over to an AI tool (MSG_TAB_HANDOVER_REQ): shells, and the remote logins whose
// far end is one. MSG_TAB_RUN starts a program at a shell here only, never down
// a remote login. Named as a tab's foreground names them: the program's file
// name, a login shell's leading '-' dropped.
inline constexpr const char *TAB_SHELL_PROGRAMS[] = {
    "sh", "bash", "zsh", "fish", "dash", "ksh", "mksh", "tcsh", "csh", "nu", "elvish", "xonsh", "pwsh",
};
inline constexpr const char *TAB_REMOTE_LOGIN_PROGRAMS[] = {"ssh", "mosh-client", "et", "telnet"};

inline bool is_shell_program(const char *name) {
    for (const char *shell : TAB_SHELL_PROGRAMS)
        if (strcmp(name, shell) == 0) return true;
    return false;
}

inline bool is_remote_login_program(const char *name) {
    for (const char *login : TAB_REMOTE_LOGIN_PROGRAMS)
        if (strcmp(name, login) == 0) return true;
    return false;
}
