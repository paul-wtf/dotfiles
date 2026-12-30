#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source ./helpers.sh

script=../.config/quickshell/scripts/claude-usage.py
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

entry() {
    # entry <timestamp> <session> <message id> <model> <input> <output> <cache_create> <cache_read> [extra json]
    printf '{"type":"assistant","timestamp":"%s","sessionId":"%s","requestId":"req_%s","message":{"id":"%s","model":"%s","usage":{"input_tokens":%d,"output_tokens":%d,"cache_creation_input_tokens":%d,"cache_read_input_tokens":%d}}%s}\n' \
        "$1" "$2" "$3" "$3" "$4" "$5" "$6" "$7" "$8" "${9:-}"
}
prompt() {
    # prompt <timestamp> <session> <content json> [extra json]
    printf '{"type":"user","timestamp":"%s","sessionId":"%s","message":{"role":"user","content":%s}%s}\n' "$1" "$2" "$3" "${4:-}"
}

mkdir -p "$tmp/projects/-a/A/subagents" "$tmp/projects/-b"
{
    prompt 2026-10-13T11:00:00Z A '"hi"'
    prompt 2026-10-13T11:00:00Z A '[{"type":"tool_result","content":"ok"}]'
    prompt 2026-10-13T11:00:00Z A '"<command-name>/clear</command-name>"' ',"isMeta":true'
    entry  2026-10-13T11:00:00Z A msg_1 claude-opus-5-5 10 20 100 1000
    entry  2026-10-13T11:00:00Z A msg_1 claude-opus-5-5 10 20 100 1000
    entry  2026-10-13T02:00:00Z A msg_2 claude-opus-5-5 1 2 3 4
    echo 'not json'
} > "$tmp/projects/-a/A.jsonl"
{
    prompt 2026-10-10T12:00:00Z A '"subagent task"' ',"isSidechain":true'
    entry  2026-10-10T12:00:00Z A msg_3 claude-opus-5-5 5 5 0 0 ',"isSidechain":true'
} > "$tmp/projects/-a/A/subagents/agent-x.jsonl"
{
    prompt 2026-10-11T15:00:00Z B '"hello"'
    entry  2026-10-11T15:00:00Z B msg_5 claude-sonnet-5-5 0 0 0 5000
    entry  2026-10-01T12:00:00Z B msg_4 claude-opus-5-5 7 7 7 7
} > "$tmp/projects/-b/B.jsonl"

mkdir -p "$tmp/agy/brain/conv-1/.system_generated/logs" "$tmp/agy/brain/conv-sub/.system_generated/logs"
{
    printf '{"type":"USER_INPUT","source":"USER_EXPLICIT","created_at":"2026-10-13T10:00:00Z","content":"hi"}\n'
    printf '{"type":"PLANNER_RESPONSE","source":"MODEL","created_at":"2026-10-13T10:01:00Z","model":"gemini-4-neon-high","input_tokens":100,"output_tokens":50,"cache_read_tokens":2000}\n'
    printf '{"type":"PLANNER_RESPONSE","source":"MODEL","created_at":"2026-10-12T08:00:00Z","model":"claude-opus-5-5-high","input_tokens":20,"output_tokens":30,"cache_read_tokens":100}\n'
    echo 'not json'
} > "$tmp/agy/brain/conv-1/.system_generated/logs/transcript.jsonl"
{
    printf '{"type":"SYSTEM_MESSAGE","source":"SYSTEM_SDK","created_at":"2026-10-12T09:00:00Z"}\n'
    printf '{"type":"PLANNER_RESPONSE","source":"MODEL","created_at":"2026-10-12T09:01:00Z","model":"gemini-4-neon-high","input_tokens":10,"output_tokens":5,"cache_read_tokens":500}\n'
} > "$tmp/agy/brain/conv-sub/.system_generated/logs/transcript.jsonl"

out="$(TZ=UTC CLAUDE_CONFIG_DIR="$tmp" AGY_DATA_DIR="$tmp/agy" CLAUDE_USAGE_REMOTE= CLAUDE_USAGE_CACHE_DIR="$tmp/cache" CLAUDE_USAGE_NOW=2026-10-13T12:00:00Z python3 -I "$script" stats)"
get() { python3 -c 'import json,sys; d=json.loads(sys.argv[1]); print(eval(sys.argv[2], {}, {"d": d}))' "$out" "$1"; }
w() { get "d[\"claude\"][\"windows\"][\"$1\"][\"$2\"]"; }
aw() { get "d[\"antigravity\"][\"windows\"][\"$1\"][\"$2\"]"; }

assert_eq "$(w 5h tokens)"       1130       "5h counts a response written twice once"
assert_eq "$(w 5h io)"           30         "5h in+out"
assert_eq "$(w 5h cache)"        1100       "5h cache sums creation and reads"
assert_eq "$(w 5h prompts)"      1          "tool results and meta lines are not prompts"
assert_eq "$(w 5h model)"        "Opus 5.5" "model names are shortened"
assert_eq "$(w 24h tokens)"      1140       "24h includes the 02:00 response"
assert_eq "$(w 7d tokens)"       6150       "7d includes subagents and drops entries older than a week"
assert_eq "$(w 7d prompts)"      2          "subagent prompts are not counted"
assert_eq "$(w 7d sessions)"     2          "subagent transcripts belong to their parent session"
assert_eq "$(w 7d active_days)"  3          "active days are distinct local dates"
assert_eq "$(w 7d peak_hour)"    15         "peak hour is the hour of day with most tokens"
assert_eq "$(w 7d model)"        "Sonnet 5.5" "preferred model is the one with most tokens"
assert_eq "$(get 'd["claude"]["heatmap"]["days"]')" "['Mi', 'Do', 'Fr', 'Sa', 'So', 'Mo', 'Di']" "heatmap rows run from six days ago to today"
assert_eq "$(get 'd["claude"]["heatmap"]["cells"][6][11]')" 1130 "heatmap cell holds tokens per hour"
assert_eq "$(get 'd["claude"]["heatmap"]["cells"][4][15]')" 5000 "heatmap rows follow the calendar day"
assert_eq "$(get 'sum(map(sum, d["claude"]["heatmap"]["cells"]))')" 6150 "heatmap total matches the 7d window"
assert_eq "$(get 'd["remote"]')" None "remote is None when disabled and uncached"

assert_eq "$(aw 7d tokens)"      2815          "antigravity 7d sums top-level and subagent tokens"
assert_eq "$(aw 7d io)"          215           "antigravity 7d io sums input and output"
assert_eq "$(aw 7d cache)"       2600          "antigravity 7d cache sums cache reads"
assert_eq "$(aw 7d prompts)"     1             "antigravity counts only USER_EXPLICIT prompts"
assert_eq "$(aw 7d sessions)"    1             "antigravity subagent conversations are not counted as sessions"
assert_eq "$(aw 7d model)"       "Gemini Neon" "antigravity model names strip version and effort"
assert_eq "$(get 'sum(map(sum, d["antigravity"]["heatmap"]["cells"]))')" 2815 "antigravity heatmap total matches 7d"

mkdir -p "$tmp/remote/projects/-r"
{
    prompt 2026-10-11T10:00:00Z R '"remote overlapping day"'
    entry  2026-10-11T10:00:00Z R msg_r1 claude-opus-5-5 40 60 0 900
    entry  2026-10-09T14:00:00Z R msg_r2 claude-opus-5-5 10 10 0 80
} > "$tmp/remote/projects/-r/R.jsonl"

out="$(TZ=UTC CLAUDE_USAGE_REMOTE="env CLAUDE_CONFIG_DIR=$tmp/remote AGY_DATA_DIR=$tmp/remote-agy" CLAUDE_USAGE_CACHE_DIR="$tmp/cache" CLAUDE_USAGE_NOW=2026-10-13T12:00:00Z python3 -I "$script" fetch-remote)"
assert_eq "$(get 'd["ok"]')" True "fetch-remote succeeds against a local command"

out="$(TZ=UTC CLAUDE_CONFIG_DIR="$tmp" AGY_DATA_DIR="$tmp/agy" CLAUDE_USAGE_REMOTE= CLAUDE_USAGE_CACHE_DIR="$tmp/cache" CLAUDE_USAGE_NOW=2026-10-13T12:00:00Z python3 -I "$script" stats)"
assert_eq "$(w 7d tokens)"               7250  "merged 7d tokens sum local and remote"
assert_eq "$(w 7d sessions)"             3     "merged sessions sum distinct ids"
assert_eq "$(w 7d active_days)"          4     "merged active days are the union of dates"
assert_eq "$(get 'd["remote"]["merged"]')" True  "fresh remote cache is merged"
assert_eq "$(get 'd["remote"]["error"]')"  None  "fresh remote cache has no error"

out="$(TZ=UTC CLAUDE_USAGE_REMOTE=false CLAUDE_USAGE_CACHE_DIR="$tmp/cache" CLAUDE_USAGE_NOW=2026-10-13T12:10:00Z python3 -I "$script" fetch-remote)"
assert_eq "$(get 'd["ok"]')" False "failing remote command reports ok False"

out="$(TZ=UTC CLAUDE_CONFIG_DIR="$tmp" AGY_DATA_DIR="$tmp/agy" CLAUDE_USAGE_REMOTE= CLAUDE_USAGE_CACHE_DIR="$tmp/cache" CLAUDE_USAGE_NOW=2026-10-13T12:10:00Z python3 -I "$script" stats)"
assert_eq "$(get 'd["remote"]["merged"]')" True "failed fetch keeps merging a still-fresh cache"
assert_eq "$(get 'd["remote"]["error"] is not None')" True "failed fetch records an error"

out="$(TZ=UTC CLAUDE_CONFIG_DIR="$tmp" AGY_DATA_DIR="$tmp/agy" CLAUDE_USAGE_REMOTE= CLAUDE_USAGE_CACHE_DIR="$tmp/cache" CLAUDE_USAGE_NOW=2026-10-13T14:00:00Z python3 -I "$script" stats)"
assert_eq "$(get 'd["remote"]["merged"]')" False "stale remote cache is not merged after 1h"

cat > "$tmp/response.json" <<'EOF'
{"five_hour":{"utilization":37.0},"limits":[
 {"kind":"session","group":"session","percent":37,"severity":"normal","resets_at":"2026-10-13T21:40:00+00:00","scope":null},
 {"kind":"weekly_all","group":"weekly","percent":70,"severity":"warning","resets_at":"2026-10-15T09:00:00+00:00","scope":null},
 {"kind":"weekly_scoped","group":"weekly","percent":0,"severity":"normal","resets_at":"2026-10-15T09:00:00+00:00","scope":{"model":{"id":null,"display_name":"Fable"},"surface":null}}
]}
EOF
out="$(python3 -I "$script" limits --response "$tmp/response.json")"

assert_eq "$(get 'd["ok"]')"                          True       "a valid response is ok"
assert_eq "$(get '[l["label"] for l in d["limits"]]')" "['Woche', 'Woche Fable']" "limits are labelled by kind and scope, without the session limit"
assert_eq "$(get 'd["limits"][0]["severity"]')"        warning    "severity is passed through"
assert_eq "$(get 'd["limits"][0]["resets_at"]')"       1792054800 "reset time becomes a unix timestamp"

echo '{"error":{"type":"authentication_error"}}' > "$tmp/expired.json"
out="$(python3 -I "$script" limits --response "$tmp/expired.json")"
assert_eq "$(get 'd["ok"]')" False "an error response is not ok"

cat > "$tmp/agy-limits.json" <<'EOF'
{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[
 {"name":"Gemini Models","buckets":[
  {"id":"gemini-weekly","window":"weekly","remaining_fraction":0.9707753658294678,"reset_time":"2026-12-28T09:00:13Z"},
  {"id":"gemini-5h","window":"5h","reset_time":"2026-12-21T22:19:57Z"}
 ]},
 {"name":"Claude and GPT models","buckets":[
  {"id":"3p-weekly","window":"weekly","remaining_fraction":0.7657318711280823,"reset_time":"2026-12-28T19:09:30Z"},
  {"id":"3p-5h","window":"5h","remaining_fraction":0.5314638018608093,"reset_time":"2026-12-22T00:09:30Z"}
 ]}
]}}}
EOF
out="$(python3 -I "$script" agy-limits --response "$tmp/agy-limits.json")"
assert_eq "$(get 'd["ok"]')" True "valid agy-limits response is ok"
assert_eq "$(get '[l["label"] for l in d["limits"]]')" "['Gemini 5h', 'Gemini Woche', 'Claude/GPT 5h', 'Claude/GPT Woche']" "agy limits are ordered 5h then Woche per group"
assert_eq "$(get 'd["limits"][0]["percent"]')"  100.0    "missing remaining_fraction means 100% used"
assert_eq "$(get 'd["limits"][0]["severity"]')" critical "100% used is critical"
assert_eq "$(get 'd["limits"][2]["percent"]')"  46.9     "remaining 0.5314638 rounds to 46.9% used"
assert_eq "$(get 'd["limits"][2]["severity"]')" normal   "46.9% used is normal"

echo '{"status":"ERROR"}' > "$tmp/agy-error.json"
out="$(python3 -I "$script" agy-limits --response "$tmp/agy-error.json")"
assert_eq "$(get 'd["ok"]')" False "non-SUCCESS agy-limits response is not ok"

finish
