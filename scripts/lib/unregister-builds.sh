#!/usr/bin/env bash
# Removes LaunchServices registrations for built copies of the app under a build
# directory, so macOS (for example the login item at startup) never picks a Debug
# or staging copy instead of the installed one.
#   scripts/lib/unregister-builds.sh <derived-data-or-build-dir>
# Safe when the directory is missing or holds no app: it does nothing and exits 0.
# Never touches /Applications: a directory inside it is refused, and any app found
# whose real path is inside it is skipped.
# Env: TBC_LSREGISTER overrides the lsregister path (used by the gates' test).
set -uo pipefail

dir="${1:-}"
[[ -n "$dir" ]] || { echo "usage: unregister-builds.sh <dir>" >&2; exit 2; }
lsregister="${TBC_LSREGISTER:-/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister}"

in_applications() { # <real path>
  [[ "$1" == /Applications || "$1" == /Applications/* \
    || "$1" == /System/Volumes/Data/Applications || "$1" == /System/Volumes/Data/Applications/* ]]
}

[[ -d "$dir" ]] || exit 0
real_dir="$(cd "$dir" 2>/dev/null && pwd -P)" || exit 0
if in_applications "$real_dir"; then
  echo "unregister-builds: refusing $dir (inside /Applications)" >&2
  exit 0
fi
[[ -x "$lsregister" ]] || exit 0

while IFS= read -r -d '' app; do
  real_app="$(cd "$app" 2>/dev/null && pwd -P)" || continue
  in_applications "$real_app" && continue
  "$lsregister" -u "$real_app" >/dev/null 2>&1 || true
done < <(find "$real_dir" -type d -name 'Touchbar Customizations.app' -prune -print0 2>/dev/null)
exit 0
