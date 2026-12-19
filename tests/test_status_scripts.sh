#!/usr/bin/env bash
# HetrixTools API v3 (https://docs.hetrixtools.com/api/v3/, spec at api.yaml next to it):
# GET https://api.hetrixtools.com/v3/uptime-monitors, header "Authorization: Bearer <key>".
# Pagination: query page (from 1) and per_page (max 200); .meta.pagination.next is the next page or null.
# Response: {"monitors":[{"name","uptime_status":"up|down","monitor_status":"active|paused|disabled|maint|maint_dnd"}],"meta":{...}}.
# Paused, disabled and maintenance monitors are marked only by monitor_status; uptime_status can still be "down" for them.
# Errors: 401 for a bad key, 429 when rate limited; the filters uptime_status=down and monitor_status take one value each.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source ./helpers.sh

scripts=../.config/quickshell/scripts
fx="$PWD/fixtures/status"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

run_json() {
    "$@" | jq -c .
}

gsr() {
    GSR_PGREP="cat $fx/$1.txt" run_json bash "$scripts/gsr-state.sh"
}

assert_eq "$(gsr gsr_replay_only)" '{"replay":true,"recording":false,"streaming":false}' "gsr: replay only"
assert_eq "$(gsr gsr_recording)" '{"replay":false,"recording":true,"streaming":false}' "gsr: recording to a file"
assert_eq "$(gsr gsr_streaming)" '{"replay":false,"recording":false,"streaming":true}' "gsr: streaming to rtmp"
assert_eq "$(gsr gsr_none)" '{"replay":false,"recording":false,"streaming":false}' "gsr: nothing running"
assert_eq "$(gsr gsr_helper)" '{"replay":false,"recording":false,"streaming":false}' "gsr: helper invocations without an output are not recording"
assert_eq "$(cat "$fx/gsr_replay_only.txt" "$fx/gsr_recording.txt" > "$tmp/both.txt"; GSR_PGREP="cat $tmp/both.txt" run_json bash "$scripts/gsr-state.sh")" \
    '{"replay":true,"recording":true,"streaming":false}' "gsr: replay and recording together"

mkdir -p "$tmp/store"
touch "$tmp/store/initrd" "$tmp/store/modules" "$tmp/store/kernel-a" "$tmp/store/kernel-b"

make_system() {
    # make_system <dir> <kernel target>
    mkdir -p "$1"
    ln -s "$tmp/store/initrd" "$1/initrd"
    ln -s "$tmp/store/modules" "$1/kernel-modules"
    ln -s "$2" "$1/kernel"
}

nixos() {
    BOOTED="$1" CURRENT="$2" NOW="$(date -u -d 2026-12-19 +%s)" \
        NIXOS_VERSION_CMD="cat $fx/nixos_version.json" run_json bash "$scripts/nixos-state.sh"
}

make_system "$tmp/booted-same" "$tmp/store/kernel-a"
make_system "$tmp/current-same" "$tmp/store/kernel-a"
make_system "$tmp/current-new-kernel" "$tmp/store/kernel-b"

assert_eq "$(nixos "$tmp/booted-same" "$tmp/current-same")" '{"reboot":false,"ageDays":3}' "nixos: same kernel, three days old"
assert_eq "$(nixos "$tmp/booted-same" "$tmp/current-new-kernel")" '{"reboot":true,"ageDays":3}' "nixos: kernel differs"

battery() {
    SOLAAR_SHOW="$1" run_json bash "$scripts/peripheral-battery.sh"
}

assert_eq "$(battery "cat $fx/solaar_discharging.txt")" \
    '[{"name":"PRO X 2","kind":"mouse","percent":12,"charging":false}]' "battery: discharging mouse"
assert_eq "$(battery "cat $fx/solaar_recharging.txt")" \
    '[{"name":"PRO X 2","kind":"mouse","percent":80,"charging":true}]' "battery: recharging mouse"
assert_eq "$(battery "cat $fx/solaar_asleep.txt")" '[]' "battery: device without battery line"
assert_eq "$(battery false)" '[]' "battery: solaar fails"
assert_eq "$(battery /nonexistent/solaar)" '[]' "battery: solaar missing"

hetrix() {
    # hetrix <token>...  (the tokens command prints one token per line)
    local list="$tmp/hetrix-tokens" token
    : > "$list"
    for token in "$@"; do
        printf '%s\n' "$token" >> "$list"
    done
    rm -f "$tmp/hetrix-argv"
    HETRIX_TOKENS_CMD="cat $list" HETRIX_ARGV_LOG="$tmp/hetrix-argv" HETRIX_CURL="bash $fx/hetrix/fake-curl.sh" \
        run_json bash "$scripts/hetrix-status.sh"
}

assert_eq "$(hetrix)" '{"keys":0,"failed":0,"down":[]}' "hetrix: no tokens"
assert_eq "$(HETRIX_TOKENS_CMD=false run_json bash "$scripts/hetrix-status.sh")" \
    '{"keys":0,"failed":0,"down":[]}' "hetrix: tokens command fails"
assert_eq "$(printf 'tok-alpha\n\n' > "$tmp/blank"; HETRIX_TOKENS_CMD="cat $tmp/blank" HETRIX_CURL="bash $fx/hetrix/fake-curl.sh" \
    run_json bash "$scripts/hetrix-status.sh")" '{"keys":1,"failed":0,"down":["web-2"]}' "hetrix: blank lines are not tokens"
assert_eq "$(hetrix tok-alpha)" '{"keys":1,"failed":0,"down":["web-2"]}' \
    "hetrix: one down, one up, paused/maintenance/disabled ignored"
assert_eq "$(hetrix tok-alpha tok-gone)" '{"keys":2,"failed":1,"down":["web-2"]}' \
    "hetrix: one key fails, the other still reported"
assert_eq "$(hetrix tok-beta)" '{"keys":1,"failed":0,"down":["db-1","db-2"]}' "hetrix: follows pagination"
assert_eq "$(hetrix tok-alpha tok-beta)" '{"keys":2,"failed":0,"down":["web-2","db-1","db-2"]}' "hetrix: merges keys"
assert_eq "$(hetrix tok-garbage)" '{"keys":1,"failed":1,"down":[]}' "hetrix: unparsable body counts as failed"
assert_eq "$(hetrix tok-empty)" '{"keys":1,"failed":1,"down":[]}' "hetrix: empty body counts as failed"
assert_eq "$(hetrix tok-dash)" '{"keys":1,"failed":0,"down":["-n"]}' "hetrix: monitor name that looks like an option"
assert_eq "$(HETRIX_TOKENS_CMD="echo tok-alpha" HETRIX_CURL=false run_json bash "$scripts/hetrix-status.sh")" \
    '{"keys":1,"failed":1,"down":[]}' "hetrix: curl error counts as failed"

hetrix tok-alpha tok-beta > /dev/null
assert_eq "$(grep -c . "$tmp/hetrix-argv")" "3" "hetrix: curl ran once per page and token"
assert_eq "$(grep -c 'tok-' "$tmp/hetrix-argv")" "0" "hetrix: no token in the curl arguments"

keyring() {
    PATH="$fx/hetrix/bin:$PATH" HETRIX_CURL="bash $fx/hetrix/fake-curl.sh" run_json bash "$scripts/hetrix-status.sh"
}

assert_eq "$(keyring)" '{"keys":2,"failed":0,"down":["web-2","db-1","db-2"]}' \
    "hetrix: default command reads secret lines from stdout, not attributes from stderr"
assert_eq "$(FAKE_SECRET_SERVICE=hetrixtools-selftest HETRIX_SERVICE=hetrixtools-selftest keyring)" \
    '{"keys":2,"failed":0,"down":["web-2","db-1","db-2"]}' "hetrix: HETRIX_SERVICE selects the keyring items"
assert_eq "$(FAKE_SECRET_HANG=1 HETRIX_KEYRING_TIMEOUT=1 keyring)" '{"keys":0,"failed":0,"down":[]}' \
    "hetrix: secret-tool waiting on an unlock prompt times out"
assert_eq "$(HETRIX_SERVICE=other keyring)" '{"keys":0,"failed":0,"down":[]}' "hetrix: no item for the service"
mkdir -p "$tmp/no-secret-tool"
for tool in bash jq sed cat timeout; do
    ln -s "$(command -v $tool)" "$tmp/no-secret-tool/$tool"
done
assert_eq "$(PATH="$tmp/no-secret-tool" run_json bash "$scripts/hetrix-status.sh" 2>&1)" \
    '{"keys":0,"failed":0,"down":[]}' "hetrix: secret-tool missing"

finish
