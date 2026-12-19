#!/usr/bin/env bash
set -euo pipefail

replay=false recording=false streaming=false

# The process name is truncated to 15 characters, so a plain pattern never matches.
lines=$(${GSR_PGREP:-pgrep -a -x gpu-screen-reco} 2>/dev/null || true)

while IFS= read -r line; do
    [[ -n $line ]] || continue
    if [[ $line == *" -r "* ]]; then
        replay=true
    elif [[ $line =~ \ -o\ (rtmps?|srt|rtsp):// ]]; then
        streaming=true
    elif [[ $line == *" -o "* ]]; then
        recording=true
    fi
done <<< "$lines"

jq -cn --argjson replay "$replay" --argjson recording "$recording" --argjson streaming "$streaming" \
    '{replay: $replay, recording: $recording, streaming: $streaming}'
