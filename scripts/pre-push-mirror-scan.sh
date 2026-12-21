#!/usr/bin/env bash
# Runs the public-mirror leak scan on HEAD, so private-doc citations are caught
# before a push, not at release time. The hook refuses a dirty tree, so HEAD is what
# a plain push sends; pushing another ref (git push origin other:x) scans HEAD instead.
# Words file: $TBC_SCAN_WORDS, else the untracked scan-words file in the main
# checkout's private release folder (found through the git common dir). Missing = warn and skip
# (exit 0): other clones and the public repo do not have it. Never prints the
# words file. Exit non-zero = leftover private content (the scan lists the hits).
set -euo pipefail
cd "$(dirname "$0")/.."

mirror="scripts/make-public""-mirror.sh"  # split: the public export strips that script
[[ -x "$mirror" ]] || exit 0   # the public repo has no mirror script

words="${TBC_SCAN_WORDS:-}"
if [[ -z "$words" ]]; then
  common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"
  [[ -z "$common" ]] || words="$(dirname "$common")/.super""powers/release/scan-words.txt"  # split, as above
fi
if [[ -z "$words" || ! -s "$words" ]]; then
  echo "⚠ Public-mirror leak scan skipped: no scan-words file (set TBC_SCAN_WORDS or keep the file in the main checkout's private release folder)." >&2
  exit 0
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
echo "▶ Public-mirror leak scan (HEAD)" >&2
if ! "$mirror" HEAD "$tmp/out" --list "$tmp/list.txt" --words "$words" >"$tmp/scan.log" 2>&1; then
  cat "$tmp/scan.log" >&2
  echo "✖ Public-mirror leak scan found private content in HEAD. Fix it before pushing." >&2
  exit 1
fi
echo "✔ Public-mirror leak scan clean." >&2
