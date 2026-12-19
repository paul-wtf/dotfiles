#!/usr/bin/env bash
set -euo pipefail

out=$(timeout 30 ${SOLAAR_SHOW:-solaar show} 2>/dev/null || true)

name="" kind=""
devices=()

while IFS= read -r line; do
    if [[ $line =~ ^\ \ [0-9]+:\ (.+)$ ]]; then
        name=${BASH_REMATCH[1]}
        kind=""
    elif [[ -n $name && -z $kind && $line =~ ^\ {5}Kind\ *:\ (.+)$ ]]; then
        kind=${BASH_REMATCH[1]}
    elif [[ -n $name && $line =~ ^\ {5}Battery:\ ([0-9]+)%,\ BatteryStatus\.([A-Z_]+) ]]; then
        charging=true
        [[ ${BASH_REMATCH[2]} == DISCHARGING ]] && charging=false
        devices+=("$(jq -cn --arg name "$name" --arg kind "$kind" \
            --argjson percent "${BASH_REMATCH[1]}" --argjson charging "$charging" \
            '{name: $name, kind: $kind, percent: $percent, charging: $charging}')")
        name=""
    fi
done <<< "$out"

if (( ${#devices[@]} )); then
    printf '%s\n' "${devices[@]}" | jq -cs .
else
    echo '[]'
fi
