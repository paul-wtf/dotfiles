#!/usr/bin/env bash
# Fails if a Catppuccin Mocha color occurs under any of the given paths.
set -uo pipefail

colors='f5e0dc|f2cdcd|f5c2e7|cba6f7|f38ba8|eba0ac|fab387|f9e2af|a6e3a1|94e2d5|89dceb|74c7ec|89b4fa'
colors+='|b4befe|cdd6f4|bac2de|a6adc8|9399b2|7f849c|6c7086|585b70|45475a|313244|1e1e2e|181825|11111b'

# Without a path, grep -R would search the current directory.
(($#)) || { echo "usage: ${0##*/} <path>..." >&2; exit 2; }

grep -RniEHI -- "$colors" "$@"
case $? in
    0) exit 1 ;;
    1) echo clean ;;
    *) exit 2 ;;
esac
