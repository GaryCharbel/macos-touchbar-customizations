#!/usr/bin/env bash
# Prints commit-message lines in <rev-range> that carry AI attribution.
# Usage: scripts/attribution-scan.sh <rev-range>   (run inside the repo to scan)
# Exit: 0 clean, 1 attribution found, 2 usage or git error (the gate fails closed).
#   - a co-author trailer at the start of a line (after optional ">" and spaces)
#   - "Generated with/by/using <AI tool>" anywhere in a message (ordinary uses such as
#     "generated with xcodegen" are fine)
set -uo pipefail
[[ $# -eq 1 ]] || { echo "usage: attribution-scan.sh <rev-range>" >&2; exit 2; }
# The tool names are assembled from pieces where a scan would otherwise match this file.
tools="clau""de|anthropic|chatgpt|openai|gpt|copilot|gemini|codex|cursor|codeium|cody|aider"
log=$(git log --format='%B' "$1") || { echo "attribution-scan: git log failed for $1" >&2; exit 2; }
bad=$(printf '%s\n' "$log" | grep -iE \
  "^[[:space:]>]*co-authored-by:|generated[[:space:]]+(with|by|using)[^[:alnum:]]*($tools)([^[:alnum:]]|$)")
rc=$?
case $rc in
  0) printf '%s\n' "$bad"; exit 1 ;;
  1) exit 0 ;;
  *) echo "attribution-scan: grep failed" >&2; exit 2 ;;
esac
