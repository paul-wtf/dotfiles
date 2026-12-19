#!/usr/bin/env bash
set -euo pipefail

api=${HETRIX_API:-https://api.hetrixtools.com}
service=${HETRIX_SERVICE:-hetrixtools}
max_pages=50

# secret-tool search prints the "secret = " lines to stdout and the attributes to stderr.
# A locked collection can leave it waiting on an unlock prompt, hence the timeout.
keyring_tokens() {
    timeout "${HETRIX_KEYRING_TIMEOUT:-10}" secret-tool search --all service "$service" 2>/dev/null \
        | sed -n 's/^secret = //p'
}

fetch_down() {
    local key=$1 page=1 body next
    while (( page <= max_pages )); do
        body=$(printf 'Authorization: Bearer %s\n' "$key" | ${HETRIX_CURL:-curl} -sf -m 15 --connect-timeout 5 -H @- \
            "$api/v3/uptime-monitors?per_page=200&page=$page&uptime_status=down") || return 1
        jq -e '.monitors | type == "array"' <<< "$body" > /dev/null || return 1
        jq -r '.monitors[] | select(.uptime_status == "down" and .monitor_status == "active") | .name' <<< "$body" || return 1
        next=$(jq -r '.meta.pagination.next // empty' <<< "$body") || return 1
        [[ -n $next ]] || return 0
        page=$next
    done
}

if [[ -n ${HETRIX_TOKENS_CMD:-} ]]; then
    mapfile -t tokens < <(bash -c "$HETRIX_TOKENS_CMD" 2>/dev/null || true)
else
    mapfile -t tokens < <(keyring_tokens || true)
fi

keys=0 failed=0
down=()

for key in "${tokens[@]}"; do
    [[ -n $key ]] || continue
    keys=$((keys + 1))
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
