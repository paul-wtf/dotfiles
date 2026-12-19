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
    # hetrix <token>...  (one key file per token)
    local dir="$tmp/hetrix-keys" i=0 token
    rm -rf "$dir"; mkdir -p "$dir"
    for token in "$@"; do
        printf '%s\n' "$token" > "$dir/key$((++i)).key"
    done
    HETRIX_KEY_DIR="$dir" HETRIX_CURL="bash $fx/hetrix/fake-curl.sh" run_json bash "$scripts/hetrix-status.sh"
}

assert_eq "$(hetrix)" '{"keys":0,"failed":0,"down":[]}' "hetrix: no keys"
assert_eq "$(HETRIX_KEY_DIR="$tmp/missing-dir" run_json bash "$scripts/hetrix-status.sh")" \
    '{"keys":0,"failed":0,"down":[]}' "hetrix: key directory missing"
assert_eq "$(hetrix tok-alpha)" '{"keys":1,"failed":0,"down":["web-2"]}' \
    "hetrix: one down, one up, paused/maintenance/disabled ignored"
assert_eq "$(hetrix tok-alpha tok-gone)" '{"keys":2,"failed":1,"down":["web-2"]}' \
    "hetrix: one key fails, the other still reported"
assert_eq "$(hetrix tok-beta)" '{"keys":1,"failed":0,"down":["db-1","db-2"]}' "hetrix: follows pagination"
assert_eq "$(hetrix tok-alpha tok-beta)" '{"keys":2,"failed":0,"down":["web-2","db-1","db-2"]}' "hetrix: merges keys"
assert_eq "$(hetrix tok-garbage)" '{"keys":1,"failed":1,"down":[]}' "hetrix: unparsable body counts as failed"
assert_eq "$(hetrix tok-empty)" '{"keys":1,"failed":1,"down":[]}' "hetrix: empty body counts as failed"
assert_eq "$(hetrix tok-dash)" '{"keys":1,"failed":0,"down":["-n"]}' "hetrix: monitor name that looks like an option"
mkdir -p "$tmp/curl-error-keys"
printf 'tok-alpha\n' > "$tmp/curl-error-keys/only.key"
assert_eq "$(HETRIX_KEY_DIR="$tmp/curl-error-keys" HETRIX_CURL=false run_json bash "$scripts/hetrix-status.sh")" \
    '{"keys":1,"failed":1,"down":[]}' "hetrix: curl error counts as failed"

finish
