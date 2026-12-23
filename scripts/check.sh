#!/usr/bin/env bash
# Runs CI's quality gates locally. Usage: scripts/check.sh [--fast]
#   --fast  skips the Xcode unit tests and the universal Release build (used
#           by the pre-push hook; CI runs the full set on every PR).
# Env: DERIVED_DATA=<path> overrides xcodebuild's derived-data location.
#      CHECK_BASE=<commit> limits the commit-message scan to CHECK_BASE..HEAD.
set -euo pipefail
cd "$(dirname "$0")/.."

FAST=false
ONLY=""
case "${1:-}" in
  "") ;;
  --fast) FAST=true ;;
  --network-only) ONLY=network ;;
  --provenance-only) ONLY=provenance ;;
  --attribution-only) ONLY=attribution ;;
  *) echo "usage: scripts/check.sh [--fast | --network-only | --provenance-only | --attribution-only]" >&2; exit 2 ;;
esac

step() { printf '\n\033[1;34m▶ %s\033[0m\n' "$1"; }
fail() { printf '\033[1;31m✖ %s\033[0m\n' "$1"; exit 1; }
warn() { printf '\033[1;33m⚠ %s\033[0m\n' "$1"; }

dd_args=()
if [[ -n "${DERIVED_DATA:-}" ]]; then dd_args=(-derivedDataPath "$DERIVED_DATA"); fi

# On exit: remove the temp results and unregister the app copies this run built, so
# LaunchServices (and the login item) never launches a build-folder copy.
results_dir=""
xcode_built=false
cleanup() {
  [[ -n "$results_dir" ]] && rm -rf "$results_dir"
  if [[ "$xcode_built" == true ]]; then
    local root="${DERIVED_DATA:-}"
    if [[ -z "$root" ]]; then
      root=$(xcodebuild -scheme TouchbarCustomizations -showBuildSettings 2>/dev/null \
        | awk '/^[[:space:]]*BUILD_ROOT = /{print substr($0, index($0, "= ") + 2); exit}')
    fi
    [[ -n "$root" ]] && scripts/lib/unregister-builds.sh "$root"
  fi
  return 0
}
trap cleanup EXIT

# Files allowed to use network APIs, each with the one host it may name.
# Renaming a file or adding a row needs the maintainer's approval and the
# matching change in the project rules, SECURITY.md and the design.
NETWORK_EXCEPTIONS=(
  "App/Widgets/BuiltIn/NowPlaying/SpotifyArtworkFetcher.swift|i.scdn.co"
  "App/Widgets/BuiltIn/Discord/DiscordTokenExchange.swift|discord.com"
  "App/Widgets/BuiltIn/NowPlaying/LyricsFetcher.swift|lrclib.net"
)
# The one path the lyrics file may request.
LYRICS_PATH=/api/get
# The one path the Discord token file may request.
DISCORD_TOKEN_PATH=/api/oauth2/token
# The one file allowed to open a socket, Unix-domain only.
LOCAL_IPC_FILE=App/Widgets/BuiltIn/Discord/DiscordIPCClient.swift

is_network_exception() {
  local entry
  for entry in "${NETWORK_EXCEPTIONS[@]}"; do
    [[ "$1" == "${entry%%|*}" ]] && return 0
  done
  return 1
}

check_exception_file() {
  local file=$1 host=$2 hits rc=0 count
  [[ -f "$file" ]] || fail "$file not found."
  hits=$(grep -nE 'https?://' "$file") || rc=$?
  [[ $rc -le 1 ]] || fail "Could not read $file (grep exit $rc)."
  [[ -z "$hits" ]] || fail "URL literal in $file (build URLs from the host constant):
$hits"
  count=$(grep -oF "\"$host\"" "$file" | wc -l | tr -d ' ')
  [[ "$count" == 1 ]] || fail "$file must name \"$host\" exactly once (found $count)."
  hits=$(grep -noE '"[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+"' "$file" | grep -vF ":\"$host\"" || true)
  [[ -z "$hits" ]] || fail "Host-like string literal other than \"$host\" in $file:
$hits"
}

# Floors for the test counts: a run that ends early, or silently skips suites, fails
# instead of passing green. Set a little below today's counts (856 AppTests, 21 PockKit
# tests); raise them as tests are added, and lower them only when tests are removed on purpose.
MIN_APP_TESTS=780
MIN_POCKKIT_TESTS=15

network_gate() {
  step "No network access outside the exception files"
  # Network APIs, URL literals, and URL-based reads: `Data(contentsOf:` and its kin can
  # fetch remote URLs (`contentsOfFile:` reads a local path and is fine).
  # A lexical tripwire, not a proof: it catches the usual spellings, and review covers the rest.
  local pattern='URLSession|NSURLConnection|NSURLDownload|WKWebView|NWConnection|NWPathMonitor|CFStream|CFReadStream|CFWriteStream|getStreamsToHost|https?://|(Data|NSData|NSImage|String|NSString|NSDictionary|NSArray|NSAttributedString)\(contentsOf: *|\.init\(contentsOf: *'
  local dtd='http://www.apple.com/DTDs/PropertyList-1.0.dtd'
  [[ -d App ]] || fail "App/ not found: the network gate has nothing to scan."
  [[ -d Packages/PockKit ]] || fail "Packages/PockKit not found: the network gate has nothing to scan."
  # Every source path a target in project.yml compiles must be in a folder this gate
  # scans (or Tests/, or the bundled Silkscreen font and licence files), and the only
  # local package is Packages/PockKit. Anything the simple parser can't read fails.
  [[ -f project.yml ]] || fail "project.yml not found: can't check which folders the targets compile."
  local yml_rc=0 yml_bad
  yml_bad=$(python3 -I - project.yml <<'YAML'
import posixpath, re, sys
allowed_dirs = ("App", "Relaunch", "Packages/PockKit", "Tests")
allowed_files = re.compile(r"^ThirdParty/silkscreen/(Silkscreen-[A-Za-z]+\.ttf|OFL\.txt)$")
bad, section, in_sources, sources_indent, item_indent = [], None, False, 0, None

def clean(number, raw_path, text):
    """The normalised path, or None (and a finding) for '..', absolute or empty paths."""
    path = raw_path.strip("\"'")
    if not path or path.startswith("/") or ".." in path.split("/"):
        bad.append(f"line {number}: source path must stay inside the repo, without '..': {text}")
        return None
    return posixpath.normpath(path)

for number, raw in enumerate(open(sys.argv[1], encoding="utf-8"), 1):
    line = raw.rstrip("\n")
    if not line.strip() or line.lstrip().startswith("#"):
        continue
    indent = len(line) - len(line.lstrip())
    text = line.strip()
    if indent == 0:
        section, in_sources = text.split(":")[0], False
        value = text.split(":", 1)[1].strip() if ":" in text else ""
        if section == "include":
            bad.append(f"line {number}: project.yml may not include other files: {text}")
        elif section in ("targets", "packages") and value:
            bad.append(f"line {number}: {section} must be a block mapping, not an inline value: {text}")
        continue
    if section == "packages":
        m = re.match(r"path:\s*(\S+)", text)
        if m:
            path = clean(number, m.group(1), text)
            if path is not None and path != "Packages/PockKit":
                bad.append(f"line {number}: local package outside Packages/PockKit: {text}")
        continue
    if section != "targets":
        continue
    # The list ends at a shallower line, or at a non-item line at the key's indent; items
    # may sit at the key's own indent (valid YAML), so those are checked too.
    if in_sources and (indent < sources_indent or (indent == sources_indent and not text.startswith("-"))):
        in_sources = False
    m = re.match(r"sources:\s*(.*)$", text)
    if m:
        if m.group(1):
            bad.append(f"line {number}: sources must be a block list of '- path:' items: {text}")
        in_sources, sources_indent, item_indent = True, indent, None
        continue
    if not in_sources or not text.startswith("-"):
        continue
    # Only the list's own items; nested lists (excludes:, ...) sit deeper.
    if item_indent is None:
        item_indent = indent
    if indent != item_indent:
        continue
    m = re.match(r"-\s*path:\s*(\S+)\s*$", text) or re.match(r"-\s*([^\s:]+)\s*$", text)
    if not m:
        bad.append(f"line {number}: unreadable sources item: {text}")
        continue
    path = clean(number, m.group(1), text)
    if path is None:
        continue
    if not (any(path == d or path.startswith(d + "/") for d in allowed_dirs) or allowed_files.match(path)):
        bad.append(f"line {number}: source path outside the scanned folders: {path}")
print("\n".join(bad))
YAML
) || yml_rc=$?
  [[ $yml_rc -eq 0 ]] || fail "Could not check project.yml's source paths (exit $yml_rc)."
  [[ -z "$yml_bad" ]] || fail "project.yml compiles sources the network gate doesn't scan:
$yml_bad"
  # App/ and Relaunch/ are scanned whole. Exclusions apply only inside Packages/PockKit:
  # its Tests/, *.docc, the Package.swift manifest and its Package.resolved lock
  # (build-time package URLs), and SwiftPM's .build/ and .swiftpm/.
  local dirs=(App)
  [[ -d Relaunch ]] && dirs+=(Relaunch)
  # grep exits 1 when nothing matches; anything above 1 (an unreadable file, a bad
  # pattern) is an error and fails the gate.
  local hits app_hits kit_hits rc=0
  app_hits=$(grep -rnE "$pattern" "${dirs[@]}") || rc=$?
  [[ $rc -le 1 ]] || fail "The network scan of ${dirs[*]} failed (grep exit $rc)."
  rc=0
  kit_hits=$(grep -rnE "$pattern" Packages/PockKit \
    --exclude-dir=Tests --exclude-dir='*.docc' --exclude-dir=.build --exclude-dir=.swiftpm \
    --exclude=Package.swift --exclude=Package.resolved) || rc=$?
  [[ $rc -le 1 ]] || fail "The network scan of Packages/PockKit failed (grep exit $rc)."
  hits="$app_hits"$'\n'"$kit_hits"
  # The exception files are checked on their own below. The Apple plist DTD URL is allowed
  # only in *.plist and *.entitlements, and only if nothing else on the line matches.
  local bad="" line file rest
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    file=${line%%:*}
    is_network_exception "$file" && continue
    if [[ "$file" == *.plist || "$file" == *.entitlements ]]; then
      rest=${line#*:}; rest=${rest#*:}
      rest=${rest//"$dtd"/}
      printf '%s\n' "$rest" | grep -qE "$pattern" || continue
    fi
    bad="$bad$line"$'\n'
  done <<< "$hits"
  [[ -z "$bad" ]] || fail "Network API or URL outside the exception files:
$bad"
  local entry
  for entry in "${NETWORK_EXCEPTIONS[@]}"; do
    check_exception_file "${entry%%|*}" "${entry#*|}"
  done
  # The lyrics file: the one lookup path only.
  local lyrics=App/Widgets/BuiltIn/NowPlaying/LyricsFetcher.swift
  [[ "$(grep -oF "\"$LYRICS_PATH\"" "$lyrics" | wc -l | tr -d ' ')" == 1 ]] \
    || fail "$lyrics must name \"$LYRICS_PATH\" exactly once."
  hits=$(grep -noE '"/[A-Za-z0-9/_-]*"' "$lyrics" | grep -vF ":\"$LYRICS_PATH\"" || true)
  [[ -z "$hits" ]] || fail "Path literal other than \"$LYRICS_PATH\" in $lyrics:
$hits"
  # The Discord file: POST to the one token path only.
  local discord=App/Widgets/BuiltIn/Discord/DiscordTokenExchange.swift
  [[ "$(grep -oF "\"$DISCORD_TOKEN_PATH\"" "$discord" | wc -l | tr -d ' ')" == 1 ]] \
    || fail "$discord must name \"$DISCORD_TOKEN_PATH\" exactly once."
  hits=$(grep -noE '"/[A-Za-z0-9/_-]*"' "$discord" | grep -vF ":\"$DISCORD_TOKEN_PATH\"" || true)
  [[ -z "$hits" ]] || fail "Path literal other than \"$DISCORD_TOKEN_PATH\" in $discord:
$hits"
  hits=$(grep -nE 'httpMethod *= *"' "$discord" | grep -vF '"POST"' || true)
  [[ -z "$hits" ]] || fail "$discord may only send POST:
$hits"
}

socket_gate() {
  step "Sockets only in $LOCAL_IPC_FILE, Unix-domain only"
  local sock='(^|[^A-Za-z0-9_.]|Darwin\.|Glibc\.)socket\(|sockaddr_un|AF_UNIX|PF_UNIX|AF_LOCAL'
  local inet='AF_INET|PF_INET|sockaddr_in|getaddrinfo|gethostbyname|SOCK_DGRAM|NWEndpoint|NWListener'
  local hits rc=0 dirs=(App)
  [[ -d Relaunch ]] && dirs+=(Relaunch)
  hits=$(grep -rnE "$inet" "${dirs[@]}" Packages/PockKit \
    --exclude-dir=Tests --exclude-dir='*.docc' --exclude-dir=.build --exclude-dir=.swiftpm) || rc=$?
  [[ $rc -le 1 ]] || fail "The socket scan failed (grep exit $rc)."
  [[ -z "$hits" ]] || fail "Internet sockets are not allowed anywhere:
$hits"
  rc=0
  hits=$(grep -rnE "$sock" "${dirs[@]}" Packages/PockKit \
    --exclude-dir=Tests --exclude-dir='*.docc' --exclude-dir=.build --exclude-dir=.swiftpm \
    | grep -vF "$LOCAL_IPC_FILE:") || rc=$?
  [[ $rc -le 1 ]] || fail "The socket scan failed (exit $rc)."
  [[ -z "$hits" ]] || fail "Socket code outside $LOCAL_IPC_FILE:
$hits"
  [[ -f "$LOCAL_IPC_FILE" ]] || fail "$LOCAL_IPC_FILE not found."
}

provenance_gate() {
  step "No forbidden code or identifiers"
  # Unlicensed upstream widgets and Pock's bundle id prefix. Scope: App/, Relaunch/,
  # Tools/ and the PockKit sources. ThirdParty/, LICENSE and Credits.rtf are exempt.
  local hits
  hits=$(grep -rnE 'dock-widget|control-center-widget|status-widget|weather-widget|com\.pigigaldi' \
    App Relaunch Tools Packages/PockKit/PockKit --exclude=Credits.rtf --exclude-dir=.build 2>/dev/null || true)
  [[ -z "$hits" ]] || fail "Forbidden provenance or Pock identifier found:
$hits"
}

attribution_gate() {
  step "No AI attribution in commit messages"
  # CI sets CHECK_BASE (the PR's base commit, or the commit before a push) to scan exactly
  # the new commits; without it the scan covers develop..HEAD. Where there is no develop
  # (a fresh clone of a repo without one, or a branch's first push), it scans the whole
  # history instead of skipping.
  local base range rc bad ref
  base="${CHECK_BASE:-}"
  if [[ -n "$base" ]]; then
    git rev-parse --verify --quiet "$base^{commit}" >/dev/null || fail "CHECK_BASE=$base is not a commit."
  else
    for ref in develop origin/develop; do
      if git rev-parse --verify --quiet "$ref^{commit}" >/dev/null; then base="$ref"; break; fi
    done
  fi
  if [[ -n "$base" ]]; then
    range="$base..HEAD"
  else
    range="HEAD"
    echo "No develop or origin/develop ref; scanning every commit reachable from HEAD."
  fi
  rc=0
  bad=$(scripts/attribution-scan.sh "$range") || rc=$?
  case $rc in
    0) ;;
    1) fail "AI attribution in commits ($range):
$bad" ;;
    *) fail "The attribution scan could not run for $range (exit $rc)." ;;
  esac
}

case "$ONLY" in
  network) network_gate; socket_gate; printf '\n\033[1;32m✔ Network and socket gates passed\033[0m\n'; exit 0 ;;
  provenance) provenance_gate; printf '\n\033[1;32m✔ Provenance gate passed\033[0m\n'; exit 0 ;;
  attribution) attribution_gate; printf '\n\033[1;32m✔ Attribution gate passed\033[0m\n'; exit 0 ;;
esac

step "XcodeGen project"
command -v xcodegen >/dev/null || fail "xcodegen is not installed. Run: brew install xcodegen"
xcodegen generate >/dev/null || fail "xcodegen generate failed."

network_gate
socket_gate

provenance_gate

step "No unlicensed snippets"
# The login-item and scrolling-text gists had no licence; the replacements are original.
# The pattern is built in two halves so this script does not match itself.
pat='LoginService''Kit|ScrollingText''View'
hits=$(grep -rnE "$pat" App Packages/PockKit --exclude-dir=.build --exclude-dir=.swiftpm 2>/dev/null || true)
[[ -z "$hits" ]] || fail "Unlicensed snippet referenced:
$hits"

step "No Pock leftovers in sources"
# Pock's module name in xibs, its log prefix, helpers that were deleted, and
# localisation keys nothing uses. Scope: App/ and Relaunch/ (scripts/ is not scanned,
# so these patterns cannot match this file).
hits=$(grep -rn --include='*.xib' 'customModule="Pock"' App 2>/dev/null || true)
[[ -z "$hits" ]] || fail "xibs still use customModule=\"Pock\":
$hits"
hits=$(grep -rnF --include='*.swift' '[Pock]' App Relaunch 2>/dev/null || true)
[[ -z "$hits" ]] || fail "[Pock] log prefix still in:
$hits"
hits=$(grep -nE 'createFolderIfNeeded|filesInFolder' App/Extensions/FileManager+Extensions.swift 2>/dev/null || true)
[[ -z "$hits" ]] || fail "Dead FileManager helpers are back:
$hits"
strings_file=App/UI/Languages/en.lproj/Localisations.strings
[[ -f "$strings_file" ]] || fail "$strings_file not found."
keys=$(plutil -convert json -o - "$strings_file" | python3 -I -c 'import json,sys; print("\n".join(sorted(json.load(sys.stdin))))') \
  || fail "Could not read the keys of $strings_file."
[[ -n "$keys" ]] || fail "$strings_file has no keys."
unused=""
while IFS= read -r key; do
  grep -rqF --include='*.swift' --include='*.xib' "\"$key\"" App || unused="$unused $key"
done <<< "$keys"
[[ -z "$unused" ]] || fail "Unused localisation keys:$unused"

attribution_gate

step "No secrets or crash reports tracked"
bad=$(git ls-files | grep -E -i '(^|/)\.env(\.|$)|\.(p12|pem|key|cer|p8|mobileprovision|provisionprofile|ips)$' \
  | grep -v -E '(^|/)\.env\.example$' || true)
[[ -z "$bad" ]] || fail "Untrack these files: $bad"

step "PockKit package"
# PockKit has no test target yet, so `swift test` would report nothing: build
# the package when there are no tests, run them otherwise.
if [[ -d Packages/PockKit/Tests ]]; then
  results_dir=$(mktemp -d "${TMPDIR:-/tmp}/tbc-check.XXXXXX")
  # swift test's own exit code, not tee's (PIPESTATUS), then the count from its log.
  set +e
  swift test --package-path Packages/PockKit 2>&1 | tee "$results_dir/pockkit.log"
  pockkit_rc=${PIPESTATUS[0]}
  set -e
  [[ $pockkit_rc -eq 0 ]] || fail "PockKit tests failed (swift test exit $pockkit_rc)."
  scripts/test-count-guard.sh xctest-log "$results_dir/pockkit.log" "$MIN_POCKKIT_TESTS" \
    || fail "PockKit's test run was incomplete or failing."
else
  swift build --package-path Packages/PockKit || fail "PockKit does not build."
fi

if [[ "$FAST" == true ]]; then
  warn "--fast: skipping Xcode unit tests and the universal Release build."
  step "Gates (scripts/tests/gates.sh)"
  scripts/tests/gates.sh || fail "Gates failed."
else
  step "Unit tests (AppTests)"
  # The counts come from the result bundle, not the console: a test that captures the
  # host's stdout hides the rest of the log, and a log can end early without an error.
  results_dir=${results_dir:-$(mktemp -d "${TMPDIR:-/tmp}/tbc-check.XXXXXX")}
  xcode_built=true
  xcodebuild -scheme AppTests test -destination 'platform=macOS' ${dd_args[@]+"${dd_args[@]}"} \
    -resultBundlePath "$results_dir/AppTests.xcresult" \
    || fail "AppTests failed."
  xcrun xcresulttool get test-results summary --path "$results_dir/AppTests.xcresult" > "$results_dir/apptests.json" \
    || fail "Could not read the AppTests result bundle."
  scripts/test-count-guard.sh xcresult "$results_dir/apptests.json" "$MIN_APP_TESTS" \
    || fail "The AppTests run was incomplete or failing."

  # The unit tests built the Debug app; the gates reuse it (no separate build).
  step "Gates (scripts/tests/gates.sh)"
  settings=$(xcodebuild -scheme TouchbarCustomizations -configuration Debug -showBuildSettings ${dd_args[@]+"${dd_args[@]}"} 2>/dev/null) \
    || fail "Could not read the Debug build settings."
  products=$(printf '%s\n' "$settings" | awk '/^[[:space:]]*BUILT_PRODUCTS_DIR = /{print substr($0, index($0, "= ") + 2); exit}')
  [[ -n "$products" ]] || fail "Could not find the Debug build products directory."
  scripts/tests/gates.sh --app "$products/Touchbar Customizations.app" || fail "Gates failed."

  step "Universal Release build (x86_64 + arm64)"
  xcodebuild -scheme TouchbarCustomizations -configuration Release \
    -destination 'generic/platform=macOS' ARCHS="x86_64 arm64" ONLY_ACTIVE_ARCH=NO \
    ${dd_args[@]+"${dd_args[@]}"} build \
    || fail "Release build failed."
fi

printf '\n\033[1;32m✔ All checks passed\033[0m\n'
