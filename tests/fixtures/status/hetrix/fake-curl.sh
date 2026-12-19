#!/usr/bin/env bash
set -u

config="" url=""
while (( $# )); do
    case $1 in
        -K) config=$2; shift 2 ;;
        -*) shift ;;
        *) url=$1; shift ;;
    esac
done

token=$(sed -n 's/^header = "Authorization: Bearer \(.*\)"$/\1/p' "$config")
page=1
[[ $url =~ [?\&]page=([0-9]+) ]] && page=${BASH_REMATCH[1]}

[[ $config == /dev/fd/* ]] || exit 22
[[ $url == */v3/uptime-monitors\?* ]] || exit 22
cat "$(dirname "${BASH_SOURCE[0]}")/$token/page-$page.json" 2>/dev/null || exit 22
