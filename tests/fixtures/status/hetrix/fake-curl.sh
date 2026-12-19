#!/usr/bin/env bash
set -u

[[ -z ${HETRIX_ARGV_LOG:-} ]] || printf '%s\n' "$*" >> "$HETRIX_ARGV_LOG"

header="" url=""
while (( $# )); do
    case $1 in
        -H) header=$2; shift 2 ;;
        -*) shift ;;
        *) url=$1; shift ;;
    esac
done

[[ $header == @- ]] || exit 22
[[ $url == */v3/uptime-monitors\?* ]] || exit 22

token=$(sed -n 's/^Authorization: Bearer //p')
page=1
[[ $url =~ [?\&]page=([0-9]+) ]] && page=${BASH_REMATCH[1]}

cat "$(dirname "${BASH_SOURCE[0]}")/$token/page-$page.json" 2>/dev/null || exit 22
