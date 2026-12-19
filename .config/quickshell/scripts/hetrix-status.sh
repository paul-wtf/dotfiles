#!/usr/bin/env bash
set -euo pipefail

key_dir=${HETRIX_KEY_DIR:-$HOME/.config/hetrixtools}
api=${HETRIX_API:-https://api.hetrixtools.com}
max_pages=50

fetch_down() {
    local key=$1 page=1 body next
    key=${key//\\/\\\\}
    key=${key//\"/\\\"}
    while (( page <= max_pages )); do
        body=$(${HETRIX_CURL:-curl} -sf -m 15 --connect-timeout 5 \
            -K <(printf 'header = "Authorization: Bearer %s"\n' "$key") \
            "$api/v3/uptime-monitors?per_page=200&page=$page&uptime_status=down") || return 1
        jq -e '.monitors | type == "array"' <<< "$body" > /dev/null || return 1
        jq -r '.monitors[] | select(.uptime_status == "down" and .monitor_status == "active") | .name' <<< "$body" || return 1
        next=$(jq -r '.meta.pagination.next // empty' <<< "$body") || return 1
        [[ -n $next ]] || return 0
        page=$next
    done
}

shopt -s nullglob
keys=0 failed=0
down=()

for file in "$key_dir"/*.key; do
    keys=$((keys + 1))
    key=""
    read -r key < "$file" || true
    if names=$(fetch_down "$key" 2>/dev/null); then
        while IFS= read -r name; do
            [[ -n $name ]] && down+=("$name")
        done <<< "$names"
    else
        failed=$((failed + 1))
    fi
done

jq -cn --argjson keys "$keys" --argjson failed "$failed" \
    '{keys: $keys, failed: $failed, down: $ARGS.positional}' --args -- "${down[@]}"
