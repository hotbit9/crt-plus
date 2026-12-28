# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com -- hotbit9 on GitHub
#
# A stand-in for Claude Code, for the Dashboard's tests:
#   ARGV0=claude zsh -f ai-standin.zsh <session id> <ms a turn works> <ms its transcript lags> [pictures]
# Named "claude" in its argv[0] (ARGV0), it is taken for Claude Code
# (AiSessionLookup::programOf), and its session found by
# ~/.claude/sessions/<its pid>.json, its transcript by
# ~/.claude/projects/*/<session id>.jsonl.
#
# Each line typed, a paste of it too, is a prompt, written to the transcript at
# once, as Claude Code does. The turn then works: the mark of its title turns
# and its screen is drawn again five times a second, and each second a call of
# the model is written, of 100 tokens in and 10 out, its words "Step <k> of
# <n>" before the tool it calls. Then its answer, "Answer <n>: <prompt>", is
# drawn as Claude Code draws a turn that ended, the mark rests, and the last
# call, with that answer and 7000 tokens in and 50 out, is written <ms its
# transcript lags> later. A prompt that starts with "quick" works 150 ms; one
# that starts with "later" too, and leaves two tasks running, whose ends wake
# it after it answered, as Claude Code's tasks in the background do: a second
# apart, each a "task-notification" in the transcript (no prompt of the
# person's), then the mark turns half a second, and its reply "Later <k>:
# <prompt>" is written. One that starts with "woken" works 150 ms too, and is
# woken so 100 ms after its answer is written, to work <ms a turn works>
# without a word, as Claude Code does over its tools: each second a call of
# the model, its thinking and the tool it calls; then its reply "Woken:
# <prompt>". One that starts with "agent" works 150 ms and leaves an agent
# of its working in the background, as Claude Code 2.1.353 was measured to:
# its turn ended in the transcript, its title's mark turns all the same for
# <ms a turn works>, its turn's end line "✻ Waiting for 1 background agent to
# finish" in place of its time, the agent on a row of the footer under its
# prompt ("◯ general-purpose"), nothing written; then the agent's end wakes
# it, a "task-notification", and it works 4 s without a word, a call of the
# model each second, its box drawn again with no agent under it, before its
# reply "Agent done: <prompt>". A line typed while the agent works is the next
# prompt at once, its turn as any other, the agent's row still drawn above it
# (its end not told after that). One that starts with "shell" ends as with a
# shell left running, "✻ Cooked for 1s · done 11:33 AM · 1 shell still
# running", its title at rest. One that starts with "notified" works
# 150 ms, then two tasks end as Claude Code's were measured to: both wait in
# its queue, the second taken first (its record names it by "sentAtMs", its
# enqueue's time), it works 300 ms and replies "Notified: <prompt>", the first
# then taken mid-turn ("remove"); its Stop hooks then take <ms a turn works>,
# the mark turning, a line typed meanwhile waiting in its queue
# (pictures). One that starts with "silent" works
# without a word too, as Claude Code does under its display "updates": each
# second a call of the model, its thinking an empty block, and the tool it
# calls; and so on after a line taken in meanwhile (⌃X ⌃S, below). One that
# starts with "asks" works 150 ms, then asks leave to run a command, as Claude
# Code does (pictures): the call written, its box drawn ("Do you want to
# proceed?", "❯ 1. Yes") with the cursor on the pointed option, its title at
# rest (AiCatalog's restsToAsk), the mark turning on instead while
# ~/.claude/standin-<session id>.asks says "turning". Up and Down move its
# pointer, between "1. Yes" and "2. No, ...", the cursor going with it. "1",
# or Return on Yes, lets it, and the turn ends as any other; "2", Return on
# No or Escape alone refuses it, and the turn ends there ("[Request
# interrupted by user for tool use]"). Either way the box is gone once
# answered. One that starts with "chooses" works 150 ms, then asks a question
# as Antigravity CLI does (pictures; agy 1.6.1, as read from a live tab): two
# blank rows, "Question 1/1: Which color do you pick?", a blank row, "> 1.
# Red", "2. Green", "3. Blue", "4. Write-in...", a blank row, its key hints
# and its status row, the cursor first at the start of the status row, and
# once the pointer has moved, on the second option's row at its 11th column,
# wherever the pointer is. Return on Red, Green or Blue picks it ("Picked:
# Green" under the call); on Write-in... the list stays, "Your answer:" and
# its field under it, the key hints "enter Submit · esc Back", the cursor in
# the field, which shows what is typed, and the line typed or pasted there is
# the pick, or Escape alone closes the field; Escape alone on the list skips
# it ("(skipped)"). Then the turn ends as any other. One that starts with
# "ponder" writes nothing while it works, as Claude Code thinking at length
# does (pictures), its prompt drawn empty under the turn meanwhile: Escape
# alone then gives the prompt back, as Claude Code 2.1.354 was measured to,
# writing nothing: its title at rest, the prompt's row in the turn gone, the
# prompt drawn again at its prompt as typed there, which Return sends again
# and Backspace takes from. "ponder busy" leaves the mark in its title as it
# was, as an agent of Claude Code's at work in the background keeps it
# turning (2.1.353). Each prompt's record names a parent, the record
# before it ("parentUuid"), and a place ("turnPosition"), the next; one sent
# after another was given back, edited or not, those of that one, as Claude
# Code's does.
#
# With "pictures", it takes pictures as Claude Code does: it asks for pastes
# bracketed, and a paste of a picture's path alone, escaped or not, is that
# picture, its mark "[Image #<k>]" drawn in its place 300 ms later, as Claude
# Code takes a while over one; anything else is typed, and echoed. All it reads
# goes to ~/.claude/standin-<session id>.input (a Return as the terminal hands
# it over, a line feed), with "<taken k>" where it drew a mark, "<taken k
# early>" when more had come by then: the sender did not wait for the mark.
# It reads while a turn works too, as Claude Code does: a line sent meanwhile
# waits in its queue ("queue-operation" "enqueue" in the transcript), the
# first one taken as the turn ends ("dequeue", the records of its Stop hooks,
# then its prompt, which names it by "sentAtMs", when it was sent); ⌃X ⌃S takes
# them all at once ("remove", then the "attachment" "queued_command" of each),
# the turn going on with the last; Up takes them all back ("popAll"), dropped
# here, but in a "ponder" turn into its prompt, a line each, which Backspace
# takes from; a turn whose prompt has "lasting" in it lasts 9 s; Escape alone
# stops the turn ("[Request interrupted by user]"). ⌃X and ⌃S at its prompt do nothing.
# A line that starts with "/" and a letter is a slash command, which Claude
# Code runs itself, no turn of its model's: written as its three records, the
# caveat, the command and what it wrote back, once it is done; for /agents
# what it wrote back, for /context both, as records of the program's own.
# "/model" alone opens a menu first, which Escape ("Kept model as …") or
# Return ("Set model to …") closes, taking it off the screen (pictures only);
# "/compact" writes its line
# in the terminal's dim marks, as Claude Code's does; any other "Ran /<name>".
# "/compact" first compacts as Claude Code does: ~/.claude/standin-<session
# id>.compact ms (none without it), its title at rest, "✻ Compacting
# conversation…" drawn once and nothing written but what is sent meanwhile,
# which waits in its queue with no words ("enqueue" with no "content", as
# Claude Code 2.1.355 writes it); then the first of them taken ("dequeue"),
# the boundary and the summary, before the command's records, and its prompt,
# named by "sentAtMs", after them. A slash command sent meanwhile waits with
# its words, and Escape alone calls the compact off: "Compaction canceled.",
# a record of the program's own, no boundary nor summary.
# Backspace (DEL) takes the last character typed, at its prompt and while a
# turn works. With "composer" after "pictures", its prompt is Claude Code's
# box as a turn ends: what is typed is drawn in it, each line of it a row two
# spaces in, the box's rule and the footer under it, the cursor after it; a
# faint placeholder while it is empty, the cursor on it. A line wider than
# the box is not wrapped.
# Under the rule below its prompt, drawn as a turn ends, it draws what
# ~/.claude/standin-<session id>.footer holds, if there is one, as Claude Code
# draws its mode, its agents and the context left there.

zmodload zsh/datetime zsh/zselect
id=$1 turnMs=$2 lagMs=$3
file=~/.claude/projects/-standin/$id.jsonl
footer=~/.claude/standin-$id.footer
compactMs=~/.claude/standin-$id.compact
asksMode=~/.claude/standin-$id.asks
mkdir -p ~/.claude/projects/-standin ~/.claude/sessions
: >> $file
print -r -- '{"pid":'$$',"sessionId":"'$id'","cwd":"'$PWD'"}' > ~/.claude/sessions/$$.json

json() {
    local s="$1"
    s=${s//\\/\\\\}; s=${s//\"/\\\"}
    s=${s//$'\n'/\\n}; s=${s//$'\t'/\\t}; s=${s//$'\e'/\\u001b}
    print -rn -- "\"$s\""
}
title() { print -rn -- $'\e]0;'"$1"$'\a' }
# Each record says when it was written, in UTC, as Claude Code's do. All of
# it quoted: run as csh (without "pictures"), what an unquoted word expands to
# is a pattern, and a record's "[" makes it one that matches no file.
record() {
    local now=$EPOCHREALTIME stamp
    TZ=UTC strftime -s stamp '%Y-%m-%dT%H:%M:%S' ${now%.*}
    # Its time in ms, for a record that names it so ("sentAtMs").
    recordedMs=$(( ${now%.*} * 1000 + 10#${${now#*.}[1,3]} ))
    print -r -- "{\"timestamp\":\"$stamp.${${now#*.}[1,3]}Z\",${1#\{}" >> $file
    (( written++ ))
}
rule="────────────────────────────────────────"
# The records written; the prompts' places; those of the prompt given back
# (ponder), and the prompt.
integer written=0 places=0 heldPlace=0
heldParent= restored=
marks=(◐ ◑)

# Named "claude", it runs as csh, to which a parameter not given is an error.
pictures=${4-}
composer=${5-}
if [[ $pictures == pictures ]]; then
    # As zsh: named "claude", it takes itself for csh (by its name's first
    # letter), whose patterns and words go wrong over a paste's marks ("~"
    # read as $HOME) and a picture's ("[Image #1]" a glob).
    emulate zsh
    input=~/.claude/standin-$id.input
    : > $input
    # ⌃S a key, not the terminal's stop of its output.
    stty -icanon -echo -ixon min 1 time 0
    print -rn -- $'\e[?2004h'
    # The terminal as it was, also on ⌃C; not as a $(...) ends, which runs it too.
    TRAPEXIT() { (( ZSH_SUBSHELL )) || { stty icanon echo ixon; print -rn -- $'\e[?2004l' } }
    TRAPINT() { exit 130 }
fi
integer taken=0
# A "ponder" turn's prompt while it holds what Up took back.
editing=
integer editRow=0
# What is typed drawn at the cursor; in the box ("composer"), with the rest
# of the box under it drawn again, the cursor back after it (by rows, as the
# screen may scroll).
shown() {
    if [[ $composer != composer ]]; then
        print -rn -- "$1"
        return
    fi
    # (Named "claude", it runs as csh, whose $'…' is plain text where it
    # replaces.)
    local indent=$'\n  '
    print -rn -- "${1//$'\n'/$indent}"$'\e[K\r\n\e[J'"$rule"
    integer up=1
    if [[ -r $footer ]]; then
        local drawn="$(<$footer)"
        if [[ -n $drawn ]]; then
            print -rn -- $'\r\n'"$drawn"
            local -a rows=("${(@f)drawn}")
            up+=${#rows}
        fi
    fi
    local last=${line##*$'\n'}
    print -rn -- $'\e['$up$'A\e['$(( 3 + ${#last} ))'G'
}
# The box drawn again from its first row, holding `line`; the cursor is on
# the row after the first by $1.
redrawn() {
    (( $1 )) && print -rn -- $'\e['$1'A'
    print -rn -- $'\r\e[J❯ '
    shown "$line"
    [[ -z $line ]] && placeholder
}
# Its placeholder, faint, the cursor back before it (the box's third column).
placeholder() { print -rn -- $'\e[2mTry "a stand-in prompt"\e[22m\e[3G' }
# The next line of the person's into `line`; false at the end of what comes.
nextLine() {
    [[ $pictures == pictures ]] || { IFS= read -r line; return }
    # A prompt given back, drawn there already.
    line=$restored restored=
    local c held= paste= file
    integer inPaste=0
    while IFS= read -r -k 1 -u 0 c; do
        print -rn -- "$c" >> $input
        if (( inPaste )); then
            paste+=$c
            [[ $paste == *$'\e[201~' ]] || continue
            paste=${paste%$'\e[201~'}
            inPaste=0
            file=${(Q)paste}
            if [[ $file == /*.(png|jpg|jpeg|gif|webp) && -f $file ]]; then
                (( taken++ ))
                zselect -t 30
                if zselect -t 0 -r 0; then print -rn -- "<taken $taken early>" >> $input
                else print -rn -- "<taken $taken>" >> $input; fi
                paste="[Image #$taken]"
            fi
            line+=$paste
            shown "$paste"
            continue
        fi
        if [[ -n $held || $c == $'\e' ]]; then
            held+=$c
            if [[ $held == $'\e[200~' ]]; then
                held= paste= inPaste=1
            elif [[ $'\e[200~' != "$held"* ]]; then
                # Not a paste: as is (an arrow moves the cursor).
                print -rn -- "$held"; line+=$held; held=
            fi
            continue
        fi
        if [[ $c == $'\n' ]]; then
            # Out of the box, its rule and what is under it.
            [[ $composer == composer ]] && print -rn -- $'\e[J'
            print
            return 0
        fi
        [[ $c == $'\x18' || $c == $'\x13' ]] && continue
        if [[ $c == $'\x7f' ]]; then
            [[ -n $line ]] || continue
            local -a rows=("${(@ps:\n:)line}")
            line=${line[1,-2]}
            if [[ $composer == composer ]]; then redrawn $(( ${#rows} - 1 ))
            else print -rn -- $'\b \b'; fi
            continue
        fi
        line+=$c
        shown "$c"
    done
    return 1
}
# What comes while a turn works (pictures): see the top.
# Each line waiting, and when it was sent, in ms; that of the one taken.
typeset -a queue queueSent
sentAt=
meanwhile=
integer chordX=0 stopped=0 absorbed=0 wordless=0 dequeuedEarly=0
takeMeanwhile() {
    local c seq
    while zselect -t 0 -r 0; do
        IFS= read -r -k 1 -u 0 c || return
        print -rn -- "$c" >> $input
        if [[ $c == $'\e' ]] && ! zselect -t 5 -r 0; then
            stopped=1
            continue
        fi
        # Up; any other sequence (a paste's marks) goes on as typed.
        if [[ $c == $'\e' ]]; then
            IFS= read -r -k 2 -u 0 seq || return
            print -rn -- "$seq" >> $input
            if [[ $seq == '[A' ]]; then
                if (( ${#queue} )); then
                    record '{"type":"queue-operation","operation":"popAll"}'
                    if (( ponder )); then
                        editing=${(pj:\n:)queue}
                        print -rn -- $'\r\e[2B'
                        editRow=0
                        edited
                    fi
                    queue=() queueSent=()
                fi
                continue
            fi
            c+=$seq
        fi
        if [[ $c == $'\x18' ]]; then
            chordX=1
            continue
        fi
        if (( chordX )) && [[ $c == $'\x13' ]]; then
            chordX=0
            sendNow
            continue
        fi
        chordX=0
        if [[ $c == $'\x7f' ]]; then
            if [[ -n $editing ]]; then
                editing=${editing[1,-2]}
                edited
                [[ -z $editing ]] && print -rn -- $'\r\e[2A'
                continue
            fi
            meanwhile=${meanwhile[1,-2]}
            continue
        fi
        if [[ $c == $'\n' ]]; then
            meanwhile=${meanwhile//$'\e[200~'/}
            meanwhile=${meanwhile//$'\e[201~'/}
            if [[ -n ${meanwhile//[[:space:]]/} ]]; then
                queue+=("$meanwhile")
                if (( wordless )) && [[ $meanwhile != /* ]]; then
                    record '{"type":"queue-operation","operation":"enqueue"}'
                else
                    record '{"type":"queue-operation","operation":"enqueue","content":'"$(json "$meanwhile")"'}'
                fi
                queueSent+=($recordedMs)
            fi
            meanwhile=
            continue
        fi
        meanwhile+=$c
    done
}
# What was taken back into the prompt of a "ponder" turn drawn there again,
# the cursor after it.
edited() {
    local -a rows=("${(@ps:\n:)editing}")
    (( editRow )) && print -rn -- $'\e['$editRow'A'
    print -rn -- $'\r\e[J❯ '"${(pj:\r\n  :)rows}"$'\r\n'"$rule"$'\e[1A\e['$(( 3 + ${#rows[-1]} ))'G'
    editRow=$(( ${#rows} - 1 ))
}
sendNow() {
    local q
    for q in "${queue[@]}"; do
        record '{"type":"queue-operation","operation":"remove","reason":"absorbed_mid_turn","content":'"$(json "$q")"'}'
        record '{"type":"attachment","attachment":{"type":"queued_command","prompt":'"$(json "$q")"',"origin":{"kind":"human"},"commandMode":"prompt"}}'
        (( n++ ))
        line=$q
        absorbed=1
    done
    queue=() queueSent=()
}
# An agent in the background after the turn ended, under its prompt as
# Claude Code draws it: see the top.
background() {
    print -r -- "  ⏵⏵ auto mode on (shift+tab to cycle) · ↓ to manage"
    print
    print -r -- "  ⏺ main"
    print -r -- "  ◯ general-purpose  Sleeping                    0s · ↓ 1.2k tokens"
    float started=$EPOCHREALTIME
    integer frame=0
    while (( (EPOCHREALTIME - started) * 1000 < turnMs )); do
        title "${marks[frame % 2 + 1]} Stand-in"
        (( frame++ ))
        # A line typed meanwhile: the next prompt, read as any other.
        zselect -t 20 -r 0 && return
    done
    record '{"type":"user","origin":{"kind":"task-notification"},"message":{"role":"user","content":"<task-notification>Agent ended</task-notification>"}}'
    # Woken, its box with no agent under it.
    print
    print -r -- $rule
    print -r -- "❯ "
    print -r -- $rule
    print -r -- "  esc to interrupt"
    started=$EPOCHREALTIME
    integer calls=0
    while (( (EPOCHREALTIME - started) * 1000 < 4000 )); do
        title "${marks[frame % 2 + 1]} Stand-in"
        (( frame++ ))
        if (( (EPOCHREALTIME - started) >= calls + 1 )); then
            (( calls++ ))
            for block in '{"type":"thinking","thinking":""}' '{"type":"tool_use","name":"Read","input":{"file_path":"agent'$calls'.txt"}}'; do
                record '{"type":"assistant","message":{"id":"m'$n'-agent'$calls'","content":['$block'],"stop_reason":"tool_use","usage":{"input_tokens":100,"output_tokens":10}}}'
            done
        fi
        zselect -t 20
    done
    print -r -- "⏺ Agent done: $line"
    print
    print -r -- $rule
    print -r -- "❯ "
    print -r -- $rule
    [[ -r $footer ]] && print -rn -- "$(<$footer)"
    title "✳ Stand-in"
    record '{"type":"assistant","message":{"id":"m'$n'-agent","content":[{"type":"text","text":'"$(json "Agent done: $line")"'}],"stop_reason":"end_turn","usage":{"input_tokens":7100,"output_tokens":20}}}'
}
# A /compact's while, and its boundary and summary: see the top.
compacting() {
    local ms=0
    [[ -r $compactMs ]] && ms=$(<$compactMs)
    if (( ms > 0 )); then
        print -rn -- "✻ Compacting conversation…"
        local -F from=$EPOCHREALTIME
        wordless=1
        while (( (EPOCHREALTIME - from) * 1000 < ms )); do
            workAWhile
            (( stopped )) && break
        done
        wordless=0
        print -rn -- $'\r\e[2K'
        if (( stopped )); then
            stopped=0
            return 1
        fi
    fi
    if (( ${#queue} )); then
        record '{"type":"queue-operation","operation":"dequeue"}'
        dequeuedEarly=1
    fi
    record '{"type":"system","subtype":"compact_boundary","content":"Conversation compacted","level":"info","compactMetadata":{"trigger":"manual","preTokens":7000,"durationMs":'$ms'}}'
    record '{"type":"user","isCompactSummary":true,"isVisibleInTranscriptOnly":true,"message":{"role":"user","content":"This session is being continued from a previous conversation that ran out of context. Stand-in summary."}}'
}
# One key as asks and chooses read it, into `k`: up, down, esc (Escape
# alone), enter, or the character; false at the end of what comes.
key() {
    local c d e
    IFS= read -r -k 1 -u 0 c || return 1
    print -rn -- "$c" >> $input
    k=$c
    [[ $c == $'\n' ]] && k=enter
    [[ $c == $'\e' ]] || return 0
    if ! zselect -t 5 -r 0; then k=esc; return 0; fi
    IFS= read -r -k 1 -u 0 d && IFS= read -r -k 1 -u 0 e
    print -rn -- "$d$e" >> $input
    k=
    [[ $d == (\[|O) && $e == A ]] && k=up
    [[ $d == (\[|O) && $e == B ]] && k=down
    return 0
}
# Leave asked for a command, and the answer read (asks): see the top. False
# when refused.
asks() {
    local k answer= mode=
    integer at=1
    [[ -r $asksMode ]] && mode=$(<$asksMode)
    record '{"type":"assistant","message":{"id":"m'$n'-ask","content":[{"type":"tool_use","id":"t'$n'","name":"Bash","input":{"command":"ls"}}],"stop_reason":"tool_use","usage":{"input_tokens":100,"output_tokens":10}}}'
    print -r -- "⏺ Bash(ls)"
    print
    print -r -- $rule
    print -r -- " Bash command"
    print
    print -r -- "   ls"
    print
    print -r -- " Do you want to proceed?"
    print -r -- " ❯ 1. Yes"
    print -r -- "   2. No, and tell Claude what to do differently (esc)"
    print
    print -rn -- " Esc to cancel"$'\e[3A\r'
    integer frame=0
    [[ $mode == turning ]] || title "✳ Stand-in"
    while [[ -z $answer ]]; do
        if [[ $mode == turning ]]; then
            title "${marks[frame % 2 + 1]} Stand-in"
            (( frame++ ))
        fi
        zselect -t 20 -r 0 || continue
        key || return 1
        case $k in
            esc|2) answer=no ;;
            1) answer=yes ;;
            enter) (( at == 1 )) && answer=yes || answer=no ;;
            up|down)
                # Both options drawn again, the cursor on the pointed one.
                (( at == 2 )) && print -rn -- $'\e[A'
                [[ $k == up ]] && at=1 || at=2
                if (( at == 1 )); then
                    print -rn -- $'\r\e[2K ❯ 1. Yes\r\n\e[2K   2. No, and tell Claude what to do differently (esc)\e[A\r'
                else
                    print -rn -- $'\r\e[2K   1. Yes\r\n\e[2K ❯ 2. No, and tell Claude what to do differently (esc)\r'
                fi ;;
        esac
    done
    # Up from the pointed option to the row under the call, and all below it
    # cleared.
    print -rn -- $'\e['$(( 6 + at ))$'A\r\e[J'
    if [[ $answer == no ]]; then
        record '{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t'$n'","is_error":true,"content":"The user doesn'"'"'t want to proceed with this tool use."}]}}'
        record '{"type":"user","message":{"role":"user","content":[{"type":"text","text":"[Request interrupted by user for tool use]"}]}}'
        return 1
    fi
    record '{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t'$n'","content":"step1.txt"}]}}'
    print -r -- "  ⎿  step1.txt"
    return 0
}
# A question asked as Antigravity CLI asks one, and its answer read
# (chooses): see the top.
chooses() {
    local k picked=
    local -a options=(Red Green Blue Write-in...)
    integer p=1 at=0
    record '{"type":"assistant","message":{"id":"m'$n'-ask","content":[{"type":"tool_use","id":"t'$n'","name":"AskUserQuestion","input":{"question":"Which color do you pick?"}}],"stop_reason":"tool_use","usage":{"input_tokens":100,"output_tokens":10}}}'
    print
    print
    print -r -- "Question 1/1: Which color do you pick?"
    print
    print -r -- "> 1. Red"
    print -r -- "  2. Green"
    print -r -- "  3. Blue"
    print -r -- "  4. Write-in..."
    print
    print -r -- "  ↑/↓ Navigate · enter Select · esc Skip"
    print -rn -- "esc to cancel   …auto · Stand-in · high · ⚑ 1 needs you"$'\r'
    title "✳ Stand-in"
    # Rows counted from the status row's (0), up the screen negative: the
    # question's at -8, the options' at -6 to -3.
    toRow() {
        (( $1 < at )) && print -rn -- $'\e['$(( at - $1 ))'A'
        (( $1 > at )) && print -rn -- $'\e['$(( $1 - at ))'B'
        print -rn -- $'\r'
        at=$1
    }
    while [[ -z $picked ]]; do
        zselect -t 20 -r 0 || continue
        key || return 1
        case $k in
            esc) picked="(skipped)" ;;
            enter)
                if (( p < 4 )); then
                    picked=${options[p]}
                else
                    # As Antigravity CLI 1.6.1 opens its write-in: the list
                    # kept, "Your answer:" and the field under it, the key
                    # hints changed, the cursor in the field. The question's
                    # row is at -13 from then on.
                    toRow -2
                    print -rn -- $'\e[J'
                    print
                    print -r -- "  Your answer:"
                    print
                    print
                    print
                    print
                    print -r -- "  enter Submit · esc Back"
                    print -rn -- "esc to cancel   …auto · Stand-in · high · ⚑ 1 needs you"
                    at=0
                    toRow -5
                    print -rn -- $'\e[3G'
                    # What is typed shown in the field as it comes, a paste's
                    # marks and arrows left out; Return takes it, Escape alone
                    # closes the field, the list and its hints as they were.
                    local text= c
                    while :; do
                        IFS= read -r -k 1 -u 0 c || return 1
                        print -rn -- "$c" >> $input
                        [[ $c == $'\n' ]] && break
                        if [[ $c == $'\e' ]] && ! zselect -t 5 -r 0; then text=$'\e'; break; fi
                        text+=$c
                        text=${${${text//$'\e[200~'/}//$'\e[201~'/}//$'\e'\[[ABCD]/}
                        [[ $c == [[:print:]] && $text != *$'\e'* ]] && print -rn -- "$c"
                    done
                    if [[ $text == $'\e' ]]; then
                        toRow -7
                        print -rn -- $'\e[J'
                        print
                        print -r -- "  ↑/↓ Navigate · enter Select · esc Skip"
                        print -rn -- "esc to cancel   …auto · Stand-in · high · ⚑ 1 needs you"
                        at=0
                        toRow -5
                        print -rn -- $'\e[11G'
                        continue
                    fi
                    picked=$text
                    # The question's row taken as -8, where the redraw below
                    # clears from.
                    at=-5
                    toRow -13
                    at=-8
                fi ;;
            up|down)
                [[ $k == up ]] && (( p > 1 )) && (( p-- ))
                [[ $k == down ]] && (( p < 4 )) && (( p++ ))
                integer i
                for i in 1 2 3 4; do
                    toRow $(( i - 7 ))
                    (( i == p )) && print -rn -- $'\e[2K> ' || print -rn -- $'\e[2K  '
                    print -rn -- "$i. ${options[i]}"
                done
                toRow -5
                print -rn -- $'\e[11G' ;;
        esac
    done
    toRow -8
    print -rn -- $'\e[J'
    [[ $picked == "(skipped)" ]] || picked="Picked: $picked"
    record '{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t'$n'","content":'"$(json $picked)"'}]}}'
    print -r -- "  ⎿  $picked"
    return 0
}
# The slash command in `line`: see the top.
slash() {
    # `## #` strips the spaces after the name: `#` is a pattern only with
    # extendedglob, a plain `#` without it.
    setopt localoptions extendedglob
    local name=${${line%% *}#/} args= out c
    [[ $line == *' '* ]] && args=${${line#* }## #}
    if [[ $pictures == pictures && $name == model && -z $args ]]; then
        print -r -- "❯ $line"
        print -r -- "  Select model"
        print -r -- "  ❯ 1. Stand-in"
        print -r -- "    2. Stand-in 2"
        print -rn -- "  Enter to confirm · Esc to exit"
        while [[ -z $out ]] && IFS= read -r -k 1 -u 0 c; do
            print -rn -- "$c" >> $input
            if [[ $c == $'\e' ]] && ! zselect -t 5 -r 0; then out='Kept model as `Stand-in`'
            elif [[ $c == $'\n' ]]; then out='Set model to `Stand-in 2`'; fi
        done
        # Gone from the screen as it closes, as the real tools' menus are
        # (Claude Code 2.1.354, Codex, Copilot CLI, agy: none left after Esc).
        print -rn -- $'\r\e[3A\e[J'
    elif [[ $name == compact ]]; then
        out=$'\e[2mCompacted (ctrl+o to see full summary)\e[22m'
        compacting || out="Compaction canceled."
    elif [[ $name == model ]]; then
        out="Set model to \`$args\`"
    else
        out="Ran /$name"
    fi
    record '{"type":"user","isMeta":true,"message":{"role":"user","content":"<local-command-caveat>Caveat: generated while running local commands.</local-command-caveat>"}}'
    # On one line: run as csh (without "pictures"), a quote can't span two.
    local nl=$'\n            '
    local cmd="<command-name>/$name</command-name>$nl<command-message>$name</command-message>$nl<command-args>$args</command-args>"
    local said="<local-command-stdout>$out</local-command-stdout>"
    # As Claude Code writes some of its commands: what /agents wrote back as a
    # record of the program's own ("system", "local_command"), /context its
    # line too.
    if [[ $name == context ]]; then
        record '{"type":"system","subtype":"local_command","content":'"$(json "$cmd")"',"level":"info","isMeta":false}'
    else
        record '{"type":"user","message":{"role":"user","content":'"$(json "$cmd")"'}}'
    fi
    if [[ $name == agents || $name == context || $out == "Compaction canceled." ]]; then
        record '{"type":"system","subtype":"local_command","content":'"$(json "$said")"',"level":"info","commandRun":{"command":'"$(json "$name")"',"args":'"$(json "$args")"'},"isMeta":false}'
    else
        record '{"type":"user","message":{"role":"user","content":'"$(json "$said")"'}}'
    fi
    print -r -- "  ⎿  $out"
}
# The first line waiting in the queue into `line`, and when it was sent into
# `sentAt`, as a turn ended: then the records of its Stop hooks, before the
# prompt's own.
dequeue() {
    (( ${#queue} )) || return 1
    line=$queue[1] sentAt=$queueSent[1]
    shift queue
    shift queueSent
    if (( dequeuedEarly )); then
        dequeuedEarly=0
        return 0
    fi
    record '{"type":"queue-operation","operation":"dequeue"}'
    record '{"type":"attachment","attachment":{"type":"hook_success","hookName":"Stop","hookEvent":"Stop","content":""}}'
    record '{"type":"system","subtype":"stop_hook_summary","hookCount":1}'
    record '{"type":"system","subtype":"turn_duration","durationMs":1000}'
}
# A fifth of a second of a turn's work, what is typed meanwhile taken in
# (pictures).
workAWhile() {
    if [[ $pictures == pictures ]]; then
        zselect -t 20 -r 0 && takeMeanwhile
    else
        zselect -t 20
    fi
}
# Two tasks ending after its answer, then its Stop hooks: see the top.
notified() {
    local first="<task-notification>Task A of $n ended</task-notification>"
    local second="<task-notification>Task B of $n ended</task-notification>"
    zselect -t 10
    record '{"type":"queue-operation","operation":"enqueue","content":'"$(json "$first")"'}'
    zselect -t 15
    record '{"type":"queue-operation","operation":"enqueue","content":'"$(json "$second")"'}'
    local secondAt=$recordedMs
    record '{"type":"queue-operation","operation":"dequeue"}'
    record '{"type":"user","origin":{"kind":"task-notification"},"promptSource":"system","sentAtMs":'$secondAt',"message":{"role":"user","content":'"$(json "$second")"'}}'
    float started=$EPOCHREALTIME
    integer frame=0
    while (( (EPOCHREALTIME - started) * 1000 < 300 )); do
        title "${marks[frame % 2 + 1]} Stand-in"
        (( frame++ ))
        workAWhile
    done
    print -r -- "⏺ Notified: $line"
    record '{"type":"assistant","message":{"id":"m'$n'-notified","content":[{"type":"text","text":'"$(json "Notified: $line")"'}],"stop_reason":"end_turn","usage":{"input_tokens":7100,"output_tokens":20}}}'
    record '{"type":"queue-operation","operation":"remove","reason":"absorbed_mid_turn","content":'"$(json "$first")"'}'
    started=$EPOCHREALTIME
    while (( (EPOCHREALTIME - started) * 1000 < turnMs )); do
        title "${marks[frame % 2 + 1]} Stand-in"
        (( frame++ ))
        workAWhile
    done
    title "✳ Stand-in"
}

title "✳ Stand-in"
integer n=0
while dequeue || nextLine; do
    line=${line//$'\e[200~'/}
    line=${line//$'\e[201~'/}
    [[ -z ${line//[[:space:]]/} ]] && continue
    if [[ $line == /[[:alnum:]]* ]]; then
        slash
        continue
    fi
    (( n++ ))
    queuedAs=
    [[ -n $sentAt ]] && queuedAs=',"promptSource":"queued","sentAtMs":'$sentAt
    if [[ -n $heldParent ]]; then
        parent=$heldParent place=$heldPlace heldParent=
    else
        parent=r$written place=$(( ++places ))
    fi
    record '{"type":"user","origin":{"kind":"human"},"uuid":"p'$n'","parentUuid":"'$parent'","turnPosition":{"promptIndex":'$place',"turnIndex":'$place'}'"$queuedAs"',"message":{"role":"user","content":'"$(json $line)"'}}'
    sentAt=
    float works=$turnMs started=$EPOCHREALTIME
    [[ $line == (quick|later|woken|agent|notified|asks|chooses)* ]] && works=150
    [[ $line == *lasting* ]] && works=9000
    integer frame=0 calls=0 silent=0 ponder=0
    [[ $line == silent* ]] && silent=1
    [[ $line == ponder* ]] && ponder=1
    # Its prompt under the row that turns, empty (see the top).
    (( ponder )) && print -rn -- $'\r\n'"$rule"$'\r\n❯ \r\n'"$rule"$'\e[3A\r'
    while (( (EPOCHREALTIME - started) * 1000 < works )); do
        title "${marks[frame % 2 + 1]} Stand-in"
        [[ -z $editing ]] && print -rn -- $'\r\e[2K'"${marks[frame % 2 + 1]} Working on it… $frame"
        (( frame++ ))
        if (( ! ponder && (EPOCHREALTIME - started) >= calls + 1 )); then
            (( calls++ ))
            if (( silent )); then
                for block in '{"type":"thinking","thinking":"","signature":"s'$calls'"}' '{"type":"tool_use","name":"Read","input":{"file_path":"step'$calls'.txt"}}'; do
                    record '{"type":"assistant","thinkingDisplay":"updates","message":{"id":"m'$n-$calls'","content":['$block'],"stop_reason":"tool_use","usage":{"input_tokens":100,"output_tokens":10}}}'
                done
            else
                for block in '{"type":"text","text":"Step '$calls' of '$n'"}' '{"type":"tool_use","name":"Read","input":{"file_path":"step'$calls'.txt"}}'; do
                    record '{"type":"assistant","message":{"id":"m'$n-$calls'","content":['$block'],"stop_reason":"tool_use","usage":{"input_tokens":100,"output_tokens":10}}}'
                done
            fi
        fi
        if [[ $pictures != pictures ]]; then
            zselect -t 20
            continue
        fi
        zselect -t 20 -r 0 && takeMeanwhile
        (( stopped )) && break
        if (( absorbed )); then
            absorbed=0
            works=$turnMs started=$EPOCHREALTIME calls=0
            [[ $line == (quick|later|woken|agent|notified)* ]] && works=150
        fi
    done
    (( ponder )) && print -rn -- $'\r\e[J'
    print -r -- $'\r\e[2K'
    (( ! stopped )) && [[ $pictures == pictures && $line == chooses* ]] && chooses
    if (( ! stopped )) && [[ $pictures == pictures && $line == asks* ]] && ! asks; then
        print -r -- "  ⎿  User rejected"
        print -r -- $rule
        print -r -- "❯ "
        print -r -- $rule
        title "✳ Stand-in"
        continue
    fi
    if (( stopped && ponder )); then
        # Given back: see the top.
        stopped=0
        heldParent=$parent heldPlace=$place restored=$line
        # From the rule over the prompt's row in the turn.
        print -rn -- $'\e[3A\r\e[J'
        print -r -- $rule
        [[ $line == "ponder busy"* ]] || title "✳ Stand-in"
        if [[ $composer == composer ]]; then
            redrawn 0
        else
            print -rn -- "❯ $line"
        fi
        continue
    fi
    if (( stopped )); then
        stopped=0
        print -r -- "❯ $line"
        print -r -- "  ⎿  Interrupted"
        title "✳ Stand-in"
        record '{"type":"user","message":{"role":"user","content":[{"type":"text","text":"[Request interrupted by user]"}]}}'
        continue
    fi
    print -r -- "❯ $line"
    print
    print -r -- "⏺ Answer $n: $line"
    print
    if [[ $line == agent* ]]; then
        print -r -- "✻ Waiting for 1 background agent to finish"
    elif [[ $line == shell* ]]; then
        print -r -- "✻ Cooked for 1s · done 11:33 AM · 1 shell still running"
    else
        print -r -- "✻ Cooked for 1s"
    fi
    print
    print -r -- $rule
    if [[ $composer == composer ]]; then
        # Empty; `line` is the turn's still.
        ( line=; redrawn 0 )
    else
        print -r -- "❯ "
        print -r -- $rule
        [[ -r $footer ]] && print -rn -- "$(<$footer)"
    fi
    # Its agent at work, the mark goes on turning.
    [[ $line == agent* ]] || title "✳ Stand-in"
    (( lagMs > 0 )) && zselect -t $(( lagMs / 10 ))
    record '{"type":"assistant","message":{"id":"m'$n'-last","content":[{"type":"text","text":'"$(json "Answer $n: $line")"'}],"stop_reason":"end_turn","usage":{"input_tokens":7000,"output_tokens":50}}}'
    if [[ $line == agent* ]]; then
        background
        continue
    fi
    if [[ $line == notified* ]]; then
        notified
        continue
    fi
    if [[ $line == woken* ]]; then
        zselect -t 10
        record '{"type":"user","origin":{"kind":"task-notification"},"message":{"role":"user","content":"<task-notification>Task ended</task-notification>"}}'
        started=$EPOCHREALTIME calls=0 frame=0
        while (( (EPOCHREALTIME - started) * 1000 < turnMs )); do
            title "${marks[frame % 2 + 1]} Stand-in"
            print -rn -- $'\r\e[2K'"${marks[frame % 2 + 1]} Working on it… $frame"
            (( frame++ ))
            if (( (EPOCHREALTIME - started) >= calls + 1 )); then
                (( calls++ ))
                for block in '{"type":"thinking","thinking":""}' '{"type":"tool_use","name":"Read","input":{"file_path":"woken'$calls'.txt"}}'; do
                    record '{"type":"assistant","message":{"id":"m'$n'-woken'$calls'","content":['$block'],"stop_reason":"tool_use","usage":{"input_tokens":100,"output_tokens":10}}}'
                done
            fi
            zselect -t 20
        done
        print -r -- $'\r\e[2K'"⏺ Woken: $line"
        title "✳ Stand-in"
        record '{"type":"assistant","message":{"id":"m'$n'-woken","content":[{"type":"text","text":'"$(json "Woken: $line")"'}],"stop_reason":"end_turn","usage":{"input_tokens":7100,"output_tokens":20}}}'
        continue
    fi
    [[ $line == later* ]] || continue
    integer k
    for k in 1 2; do
        zselect -t 100
        record '{"type":"user","origin":{"kind":"task-notification"},"message":{"role":"user","content":"<task-notification>Task '$k' ended</task-notification>"}}'
        title "${marks[1]} Stand-in"
        zselect -t 50
        print -r -- "⏺ Later $k: $line"
        title "✳ Stand-in"
        record '{"type":"assistant","message":{"id":"m'$n'-later'$k'","content":[{"type":"text","text":'"$(json "Later $k: $line")"'}],"stop_reason":"end_turn","usage":{"input_tokens":7100,"output_tokens":20}}}'
    done
done
