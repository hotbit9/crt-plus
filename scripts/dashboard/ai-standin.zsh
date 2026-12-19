# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com -- hotbit9 on GitHub
#
# A stand-in for Claude Code, for the Dashboard's tests:
#   ARGV0=claude zsh -f ai-standin.zsh <session id> <ms a turn works> <ms its transcript lags>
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
# transcript lags> later. A prompt that starts with "quick" works 150 ms.

zmodload zsh/datetime zsh/zselect
id=$1 turnMs=$2 lagMs=$3
file=~/.claude/projects/-standin/$id.jsonl
mkdir -p ~/.claude/projects/-standin ~/.claude/sessions
: >> $file
print -r -- '{"pid":'$$',"sessionId":"'$id'","cwd":"'$PWD'"}' > ~/.claude/sessions/$$.json

json() { local s=$1; s=${s//\\/\\\\}; s=${s//\"/\\\"}; print -rn -- "\"$s\"" }
title() { print -rn -- $'\e]0;'"$1"$'\a' }
record() { print -r -- "$1" >> $file }
rule="────────────────────────────────────────"
marks=(◐ ◑)

title "✳ Stand-in"
integer n=0
while IFS= read -r line; do
    line=${line//$'\e[200~'/}
    line=${line//$'\e[201~'/}
    [[ -z ${line//[[:space:]]/} ]] && continue
    (( n++ ))
    record '{"type":"user","origin":{"kind":"human"},"message":{"role":"user","content":'"$(json $line)"'}}'
    float works=$turnMs started=$EPOCHREALTIME
    [[ $line == quick* ]] && works=150
    integer frame=0 calls=0
    while (( (EPOCHREALTIME - started) * 1000 < works )); do
        title "${marks[frame % 2 + 1]} Stand-in"
        print -rn -- $'\r\e[2K'"${marks[frame % 2 + 1]} Working on it… $frame"
        (( frame++ ))
        if (( (EPOCHREALTIME - started) >= calls + 1 )); then
            (( calls++ ))
            for block in '{"type":"text","text":"Step '$calls' of '$n'"}' '{"type":"tool_use","name":"Read","input":{"file_path":"step'$calls'.txt"}}'; do
                record '{"type":"assistant","message":{"id":"m'$n-$calls'","content":['$block'],"stop_reason":"tool_use","usage":{"input_tokens":100,"output_tokens":10}}}'
            done
        fi
        zselect -t 20
    done
    print -r -- $'\r\e[2K'
    print -r -- "❯ $line"
    print
    print -r -- "⏺ Answer $n: $line"
    print
    print -r -- "✻ Cooked for 1s"
    print
    print -r -- $rule
    print -r -- "❯ "
    print -r -- $rule
    title "✳ Stand-in"
    (( lagMs > 0 )) && zselect -t $(( lagMs / 10 ))
    record '{"type":"assistant","message":{"id":"m'$n'-last","content":[{"type":"text","text":'"$(json "Answer $n: $line")"'}],"stop_reason":"end_turn","usage":{"input_tokens":7000,"output_tokens":50}}}'
done
