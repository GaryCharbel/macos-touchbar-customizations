#!/usr/bin/env bash
# Applies .github/rulesets/protected-branches.json to a GitHub repo and checks
# that main then requires the "CI passed" status check.
#   scripts/apply-ruleset.sh <owner/repo>           create or update, then verify
#   scripts/apply-ruleset.sh --check <owner/repo>   verify only (read-only)
# Idempotent: it updates the existing ruleset with the same name instead of
# adding a second one. Rulesets need a public repo, or GitHub Pro for a private one.
# Needs the GitHub CLI (gh), logged in with admin rights on the repo.
set -euo pipefail
cd "$(dirname "$0")/.."

usage="usage: scripts/apply-ruleset.sh [--check] <owner/repo>"
check_only=false
if [[ "${1:-}" == "--check" ]]; then check_only=true; shift; fi
[[ $# -eq 1 && "$1" == */* ]] || { echo "$usage" >&2; exit 2; }
repo="$1"
file=.github/rulesets/protected-branches.json
required="CI passed"
[[ -f "$file" ]] || { echo "✖ $file not found" >&2; exit 2; }
command -v gh >/dev/null || { echo "✖ the GitHub CLI (gh) is not installed" >&2; exit 2; }

verify() {
  local rules
  rules=$(gh api "repos/$repo/rules/branches/main") || { echo "✖ could not read the rules for main on $repo" >&2; exit 1; }
  printf '%s' "$rules" | python3 -I -c 'import json,sys; [print("  main rule:", r["type"]) for r in json.load(sys.stdin)]'
  if printf '%s' "$rules" | python3 -I -c '
import json, sys
want = sys.argv[1]
rules = json.load(sys.stdin)
ok = any(c.get("context") == want
         for r in rules if r.get("type") == "required_status_checks"
         for c in r.get("parameters", {}).get("required_status_checks", []))
sys.exit(0 if ok else 1)' "$required"; then
    echo "✔ main on $repo requires \"$required\""
  else
    echo "✖ main on $repo does not require \"$required\"" >&2
    exit 1
  fi
}

if [[ "$check_only" == true ]]; then verify; exit 0; fi

name=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["name"])' "$file")
if ! list=$(gh api "repos/$repo/rulesets" 2>&1); then
  echo "✖ GitHub refused: $list" >&2
  echo "  Rulesets on a private repo need GitHub Pro, or a public repo." >&2
  exit 1
fi
existing=$(printf '%s' "$list" | python3 -I -c '
import json, sys
print(next((str(r["id"]) for r in json.load(sys.stdin) if r["name"] == sys.argv[1]), ""))' "$name")
if [[ -n "$existing" ]]; then
  gh api -X PUT "repos/$repo/rulesets/$existing" --input "$file" >/dev/null
  echo "✔ Updated ruleset '$name' (#$existing) on $repo"
else
  gh api -X POST "repos/$repo/rulesets" --input "$file" >/dev/null
  echo "✔ Created ruleset '$name' on $repo"
fi
verify
