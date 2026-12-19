#!/usr/bin/env bash
set -euo pipefail

booted=${BOOTED:-/run/booted-system}
current=${CURRENT:-/run/current-system}

reboot=false
for part in kernel initrd kernel-modules; do
    if [[ $(readlink -f "$booted/$part" 2>/dev/null || true) != "$(readlink -f "$current/$part" 2>/dev/null || true)" ]]; then
        reboot=true
    fi
done

age=0
version=$(${NIXOS_VERSION_CMD:-nixos-version --json} 2>/dev/null | jq -r '.nixosVersion // empty' 2>/dev/null || true)
built=$(cut -d. -f3 <<< "$version")
if [[ $built =~ ^[0-9]{8}$ ]] && built_ts=$(date -u -d "$built" +%s 2>/dev/null); then
    now=${NOW:-$(date +%s)}
    age=$(( (now - built_ts) / 86400 ))
    (( age >= 0 )) || age=0
fi

jq -cn --argjson reboot "$reboot" --argjson age "$age" '{reboot: $reboot, ageDays: $age}'
