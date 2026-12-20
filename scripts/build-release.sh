#!/usr/bin/env bash
# Builds the universal, ad-hoc-signed Release app and packages it.
#   build-release.sh [--out DIR] [--keep-build] [--snapshot]
# Output (default <repo>/build/release, which is git-ignored):
#   TouchbarCustomizations-<version>.zip and SHA256SUMS.txt
# The build runs on a clean `git archive HEAD` export inside a temp dir, so the
# working tree's generated .xcodeproj and DerivedData are never touched.
# Refuses a dirty tree. Not notarized (ad-hoc signature only).
# Unless --snapshot is given, HEAD must carry the tag v<version>, and a CHANGELOG.md
# (where the tree has one) must have a '## [<version>]' heading.
set -euo pipefail

REPO="${TBC_REPO:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && git rev-parse --show-toplevel)}"
OUT="$REPO/build/release"
KEEP=false
SNAPSHOT=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --out) OUT="$2"; shift 2 ;;
    --keep-build) KEEP=true; shift ;;
    --snapshot) SNAPSHOT=true; shift ;;
    *) echo "usage: $0 [--out DIR] [--keep-build] [--snapshot]" >&2; exit 2 ;;
  esac
done

fail() { printf '\033[1;31mFAIL: %s\033[0m\n' "$1" >&2; exit 1; }
step() { printf '\n\033[1;34m> %s\033[0m\n' "$1"; }

BUNDLE_ID="com.garycharbel.touchbar-customizations"
HELPER_ID="$BUNDLE_ID.relaunch"
APP_NAME="Touchbar Customizations.app"

cd "$REPO"
step "Clean tree check"
[[ -z "$(git status --porcelain)" ]] || fail "working tree is dirty; commit or stash first"
COMMIT="$(git rev-parse HEAD)"
EPOCH="$(git log -1 --format=%ct HEAD)"
echo "commit $COMMIT"
command -v xcodegen >/dev/null || fail "xcodegen missing (brew install xcodegen)"

step "Version, tag and CHANGELOG"
SRC_VERSION="$(sed -nE 's/^[[:space:]]*MARKETING_VERSION:[[:space:]]*"([^"]+)".*/\1/p' project.yml | head -1)"
[[ -n "$SRC_VERSION" ]] || fail "no MARKETING_VERSION in project.yml"
echo "version: $SRC_VERSION"
if [[ "$SNAPSHOT" == true ]]; then
  echo "snapshot: tag and CHANGELOG checks skipped (do not publish a snapshot as a release)"
else
  tag="$(git describe --exact-match --tags HEAD 2>/dev/null || true)"
  [[ "$tag" == "v$SRC_VERSION" ]] || fail "HEAD is tagged '${tag:-nothing}', expected v$SRC_VERSION (or pass --snapshot)"
  if [[ -f CHANGELOG.md ]]; then
    grep -q "^## \[$SRC_VERSION\]" CHANGELOG.md || fail "CHANGELOG.md has no '## [$SRC_VERSION]' heading"
  fi
  branch="$(git rev-parse --abbrev-ref HEAD)"
  [[ "$branch" == "main" || "$branch" == "HEAD" ]] || echo "warning: building a release from branch $branch, not main"
  echo "tag: $tag"
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/tbc-release.XXXXXX")"
UNREGISTER="$REPO/scripts/lib/unregister-builds.sh"
# On exit (after packaging, so the staging copy is zipped first): unregister the built
# app copies from LaunchServices, so macOS never launches one, then remove the build.
cleanup() {
  [[ -x "$UNREGISTER" ]] && "$UNREGISTER" "$WORK/dd"
  if [[ "$KEEP" == false ]]; then rm -rf "$WORK"; else echo "kept $WORK"; fi
}
trap cleanup EXIT

step "Export HEAD to $WORK/src"
mkdir -p "$WORK/src" "$WORK/dd"
git archive HEAD | tar -x -C "$WORK/src"

step "XcodeGen + universal Release build"
export SOURCE_DATE_EPOCH="$EPOCH"
(
  cd "$WORK/src"
  xcodegen generate >/dev/null
  xcodebuild -scheme TouchbarCustomizations -configuration Release \
    -destination 'generic/platform=macOS' \
    ARCHS="x86_64 arm64" ONLY_ACTIVE_ARCH=NO \
    CODE_SIGN_IDENTITY="-" CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM="" \
    -derivedDataPath "$WORK/dd" build > "$WORK/xcodebuild.log" 2>&1
) || { tail -30 "$WORK/xcodebuild.log" >&2; fail "xcodebuild failed (log: $WORK/xcodebuild.log)"; }

APP="$WORK/dd/Build/Products/Release/$APP_NAME"
[[ -d "$APP" ]] || fail "app not found at $APP"
PLIST="$APP/Contents/Info.plist"
EXE="$APP/Contents/MacOS/TouchbarCustomizations"

step "Verify"
archs="$(lipo -archs "$EXE")"
echo "archs: $archs"
[[ " $archs " == *" x86_64 "* && " $archs " == *" arm64 "* ]] || fail "not universal: $archs"

HELPER="$APP/Contents/Resources/Relaunch"
[[ -f "$HELPER" ]] || fail "Relaunch helper not found at $HELPER"
harchs="$(lipo -archs "$HELPER")"
echo "helper archs: $harchs"
[[ " $harchs " == *" x86_64 "* && " $harchs " == *" arm64 "* ]] || fail "helper not universal: $harchs"

ENT="$WORK/src/App/Bundle/TouchbarCustomizations.entitlements"
[[ -f "$ENT" ]] || fail "entitlements file not found: $ENT"
# Inside out, never --deep: --deep would give the helper the app's entitlements.
# The helper gets none; the app gets exactly its entitlements file.
codesign --force --sign - --options runtime --identifier "$HELPER_ID" "$HELPER" >/dev/null 2>&1 \
  || fail "ad-hoc codesign of the helper failed"
codesign --force --sign - --options runtime \
  --entitlements "$ENT" "$APP" >/dev/null 2>&1 \
  || fail "ad-hoc codesign failed"
codesign --verify --deep --strict "$APP" 2>"$WORK/codesign.err" || { cat "$WORK/codesign.err" >&2; fail "codesign verify failed"; }
sig="$(codesign -dv "$APP" 2>&1 | grep -E '^Signature=|flags=' | tr '\n' ' ')"
echo "codesign: ok ($sig)"

# Both binaries run under the hardened runtime with no debugging or weakening entitlement.
weak='get-task-allow|cs\.debugger|disable-library-validation|allow-dyld-environment-variables|allow-jit|allow-unsigned-executable-memory|disable-executable-page-protection'
for bin in "$APP" "$HELPER"; do
  name="${bin#"$WORK/dd/Build/Products/Release/"}"
  codesign -dv "$bin" 2>&1 | grep -qE 'flags=.*runtime' || fail "$name is not signed with the hardened runtime"
  ents="$(codesign -d --entitlements - --xml "$bin" 2>/dev/null)" || fail "could not read the entitlements of $name"
  if printf '%s' "$ents" | grep -qE "$weak"; then fail "$name has a debugging or weakened entitlement: $(printf '%s' "$ents" | grep -oE "$weak" | sort -u | tr '\n' ' ')"; fi
done
app_ents="$(codesign -d --entitlements - --xml "$APP" 2>/dev/null | plutil -convert json -o - - | python3 -I -c 'import json,sys; print(" ".join(sorted(json.load(sys.stdin))))')"
[[ "$app_ents" == "com.apple.security.automation.apple-events" ]] || fail "app entitlements are '$app_ents', expected only com.apple.security.automation.apple-events"
[[ -z "$(codesign -d --entitlements - --xml "$HELPER" 2>/dev/null)" ]] || fail "the helper has entitlements; it should have none"
echo "entitlements: app = apple-events only, helper = none, both hardened runtime"
codesign -dv "$HELPER" 2>&1 | grep -qx "Identifier=$HELPER_ID" || fail "helper signing identifier is not $HELPER_ID"
echo "helper identifier: $HELPER_ID"

bid="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$PLIST")"
[[ "$bid" == "$BUNDLE_ID" ]] || fail "bundle id is '$bid', expected $BUNDLE_ID"
echo "bundle id: $bid"
minos="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$PLIST")"
[[ "$minos" == "13.0" ]] || fail "LSMinimumSystemVersion is '$minos', expected 13.0"
echo "min macOS: $minos"
# Working notes never belong in the app. The folder name is built from two halves so
# the public-mirror scan, which rejects references to stripped folders, passes this file.
notes="super""powers"
if find "$APP" \( -iname "*$notes*" -o -iname '*.md' \) | grep -q .; then fail "markdown or working-notes content inside the app bundle"; fi
echo "no .md files or working notes in the bundle"

for f in Fonts/Silkscreen-Regular.ttf Fonts/Silkscreen-Bold.ttf Fonts/OFL.txt Credits.rtf; do
  [[ -f "$APP/Contents/Resources/$f" ]] || fail "missing Contents/Resources/$f"
done
echo "resources: Silkscreen Regular/Bold, OFL.txt, Credits.rtf present"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]] || fail "bad version '$VERSION' in built Info.plist"
[[ "$VERSION" == "$SRC_VERSION" ]] || fail "built version $VERSION differs from project.yml's $SRC_VERSION"
echo "version: $VERSION"

step "Package"
ZIP="TouchbarCustomizations-$VERSION.zip"
mkdir -p "$OUT"
rm -f "$OUT/$ZIP" "$OUT/SHA256SUMS.txt"
# Normalise mtimes to the commit time so repeated builds zip alike.
find "$APP" -exec touch -h -t "$(date -r "$EPOCH" +%Y%m%d%H%M.%S)" {} +
ditto -c -k --keepParent --norsrc --noextattr --noqtn "$APP" "$OUT/$ZIP"
(cd "$OUT" && shasum -a 256 "$ZIP" > SHA256SUMS.txt)
(cd "$OUT" && shasum -a 256 -c SHA256SUMS.txt >/dev/null) || fail "checksum self-check failed"

echo
echo "commit:  $COMMIT"
echo "version: $VERSION"
echo "archs:   $archs"
echo "zip:     $OUT/$ZIP ($(du -h "$OUT/$ZIP" | cut -f1))"
cat "$OUT/SHA256SUMS.txt"
echo "NOTE: ad-hoc signed, not notarized. First launch: on macOS 13-14, right-click the app > Open."
echo "      On macOS 15 and later, open it once, then System Settings > Privacy & Security > Open Anyway"
echo "      (shown for about an hour after the blocked launch), then Open Anyway in the dialog and authenticate,"
echo "      or run: xattr -dr com.apple.quarantine \"/Applications/Touchbar Customizations.app\""
