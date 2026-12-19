#!/usr/bin/env bash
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

finish
