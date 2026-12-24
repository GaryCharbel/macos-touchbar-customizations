#!/usr/bin/env bash
# Shell gates that are not XCTests (app tests never read repo files). Run by scripts/check.sh;
# later tasks add their own steps here.
# Usage: scripts/tests/gates.sh [--app <path to the built Debug .app>]
#   --app  also checks the built app's entitlements with codesign. Without it that step is
#          skipped, because check.sh --fast has no build. No separate build is made here.
set -euo pipefail
cd "$(dirname "$0")/../.."

app=""
case "${1:-}" in
  "") ;;
  --app) app="${2:-}"; [[ -n "$app" ]] || { echo "usage: gates.sh [--app <App.app>]" >&2; exit 2; } ;;
  *) echo "usage: gates.sh [--app <App.app>]" >&2; exit 2 ;;
esac

step() { printf '\n\033[1;34m▶ %s\033[0m\n' "$1"; }
fail() { printf '\033[1;31m✖ %s\033[0m\n' "$1"; exit 1; }
warn() { printf '\033[1;33m⚠ %s\033[0m\n' "$1"; }

step "Empty-row art matches its generator"
# Regenerate into a temp dir and compare bytes with the asset catalog.
asset=App/Bundle/Assets.xcassets/Icons/empty-row-buddy.imageset
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
swift Tools/Art/render-icons.swift "$tmp" >/dev/null || fail "Tools/Art/render-icons.swift failed."
for name in emptyrow-A.png emptyrow-A@2x.png; do
  [[ -f "$asset/$name" ]] || fail "$asset/$name is missing."
  cmp -s "$tmp/$name" "$asset/$name" || fail "$asset/$name differs from what Tools/Art/render-icons.swift draws. Run: swift Tools/Art/render-icons.swift"
done

step "Layout thumbnails are generated, not Pock's art"
# The catalog's layout pictures must be byte for byte what Tools/Art draws, and each
# imageset says so in Contents.json info.author.
layouts="App/Bundle/Assets.xcassets/Layout Styles"
swift Tools/Art/render-icons.swift "$tmp" --layouts "$tmp/layouts" >/dev/null || fail "Tools/Art/render-icons.swift --layouts failed."
for name in layout-style-control-strip layout-style-full-width; do
  for file in "$name.png" "$name@2x.png" Contents.json; do
    [[ -f "$layouts/$name.imageset/$file" ]] || fail "$layouts/$name.imageset/$file is missing."
    cmp -s "$tmp/layouts/$name.imageset/$file" "$layouts/$name.imageset/$file" \
      || fail "$layouts/$name.imageset/$file differs from what Tools/Art draws. Run: swift Tools/Art/render-icons.swift --layouts \"$layouts\""
  done
  grep -qF '"author" : "generated-by Tools/Art/render-icons.swift"' "$layouts/$name.imageset/Contents.json" \
    || fail "$layouts/$name.imageset/Contents.json lacks the generated-by marker."
done

step "Menu-bar and app icons match their generator"
# --task17 writes the template menu-bar icon, the four colour variants and the app icon.
# Every file it draws must be byte for byte what the catalog holds, and the app icon
# folder holds nothing else (no stale Pock PNGs).
assets=App/Bundle/Assets.xcassets
swift Tools/Art/render-icons.swift --task17 "$tmp/task17" >/dev/null || fail "Tools/Art/render-icons.swift --task17 failed."
generated=$(cd "$tmp/task17" && find . -type f | sort)
[[ $(printf '%s\n' "$generated" | grep -c .) -eq 26 ]] || fail "--task17 should write 26 files, wrote: $generated"
while IFS= read -r file; do
  [[ -f "$assets/$file" ]] || fail "$assets/$file is missing."
  cmp -s "$tmp/task17/$file" "$assets/$file" \
    || fail "$assets/$file differs from what Tools/Art draws. Run: swift Tools/Art/render-icons.swift --task17"
done <<< "$generated"
for dir in AppIcon.appiconset Icons/menubar-icon.imageset Icons/menubar-icon-dark.imageset Icons/menubar-icon-light.imageset \
  Icons/menubar-icon-dark-pressed.imageset Icons/menubar-icon-light-pressed.imageset; do
  extra=$(comm -13 <(cd "$tmp/task17/$dir" && ls | sort) <(cd "$assets/$dir" && ls | sort))
  [[ -z "$extra" ]] || fail "$assets/$dir has files the generator does not write: $extra"
done
# The app icon lists 16, 32, 128, 256 and 512 pt at 1x and 2x, and every file exists.
python3 -I - "$assets/AppIcon.appiconset" <<'PY' || fail "AppIcon.appiconset/Contents.json is incomplete."
import json, os, sys
d = sys.argv[1]
images = json.load(open(os.path.join(d, "Contents.json")))["images"]
have = {(i.get("size"), i.get("scale")) for i in images if i.get("idiom") == "mac" and i.get("filename")}
want = {(f"{s}x{s}", f"{k}x") for s in (16, 32, 128, 256, 512) for k in (1, 2)}
missing = want - have
files = [i["filename"] for i in images if i.get("filename") and not os.path.isfile(os.path.join(d, i["filename"]))]
if missing or files:
    print("missing sizes:", sorted(missing), "missing files:", files); sys.exit(1)
PY

step "No Pock asset names or labels"
hits=$(find "$assets" -iname '*pock*' -o -iname 'widget-icon*' | sort)
[[ -z "$hits" ]] || fail "Pock assets still in the catalog:
$hits"
hits=$(grep -rnioE --include='*.xib' '(title|stringValue|placeholderString|label)="[^"]*pock[^"]*"' App 2>/dev/null || true)
[[ -z "$hits" ]] || fail "xibs show \"pock\" to the user:
$hits"

step "Attribution gate (scripts/attribution-scan.sh)"
# Throwaway repo under $TMPDIR: the real history is never touched. The test strings below
# are what the gate must catch (or must let through).
scan="$PWD/scripts/attribution-scan.sh"
[[ -x "$scan" ]] || fail "$scan is missing or not executable."
repo="$tmp/attribution-repo"
git init -q "$repo"
git -C "$repo" config user.name gate-test
git -C "$repo" config user.email gate-test@example.invalid
git -C "$repo" config commit.gpgsign false
commit_msg() { # <message>: empty commit with exactly this message
  git -C "$repo" commit -q --allow-empty --cleanup=verbatim -m "$1"
}
scan_repo() { (cd "$repo" && "$scan" "$1"); }
# Detected words are assembled from pieces so this file does not contain them literally.
TRAILER="Co-Auth""ored-By"
AI_NAME="Clau""de"
commit_msg "chore: base"
base=$(git -C "$repo" rev-parse HEAD)
commit_msg "build: generated with xcodegen"
commit_msg "feat(x): thing"$'\n\n'"Regenerated with Xcode and generated with a script."
scan_repo "$base..HEAD" >/dev/null || fail "Attribution gate flagged ordinary messages (generated with xcodegen)."
commit_msg "feat(x): trailer"$'\n\n'"${TRAILER}: Someone <someone@example.invalid>"
if scan_repo "$base..HEAD" >/dev/null; then fail "Attribution gate missed a ${TRAILER} trailer."; fi
# A scan that starts after the bad commit sees nothing wrong (CHECK_BASE behaviour).
bad=$(git -C "$repo" rev-parse HEAD)
commit_msg "fix: later"
scan_repo "$bad..HEAD" >/dev/null || fail "Attribution gate scanned commits before its base."
for tool in "$AI_NAME" ChatGPT Copilot; do
  base2=$(git -C "$repo" rev-parse HEAD)
  commit_msg "docs: note"$'\n\n'"Generated with $tool"
  if scan_repo "$base2..HEAD" >/dev/null; then fail "Attribution gate missed a 'Generated with $tool' body line."; fi
done

# Wider patterns, word boundaries, and failing closed.
expect_hit() { # <message> <label>
  local b; b=$(git -C "$repo" rev-parse HEAD)
  commit_msg "$1"
  if scan_repo "$b..HEAD" >/dev/null; then fail "Attribution gate missed: $2"; fi
}
expect_clean() { # <message> <label>
  local b; b=$(git -C "$repo" rev-parse HEAD)
  commit_msg "$1"
  scan_repo "$b..HEAD" >/dev/null || fail "Attribution gate flagged: $2"
}
expect_hit "docs: note"$'\n\n'"Generated by ${AI_NAME}" "'Generated by ${AI_NAME}'"
expect_hit "docs: note"$'\n\n'"Generated using ChatGPT" "'Generated using ChatGPT'"
expect_hit "docs: note"$'\n\n'"Generated  with  ${AI_NAME}" "a double space"
expect_hit "docs: note"$'\n\n'"co-authored-by: Someone <someone@example.invalid>" "a lower-case trailer"
expect_hit "docs: note"$'\n\n'"> ${TRAILER}: Someone <someone@example.invalid>" "a quoted trailer"
expect_clean "docs: note"$'\n\n'"Generated with codyfoo and Cursorless" "tool names inside longer words"
scan_repo "deadbeef..HEAD" >/dev/null 2>&1 && rc=0 || rc=$?
[[ $rc -eq 2 ]] || fail "Attribution gate should exit 2 on a bad range, exited $rc."

step "Test-count guard (scripts/test-count-guard.sh)"
# check.sh must fail when a test run is cut short, has failures or reports no summary.
guard=scripts/test-count-guard.sh
[[ -x "$guard" ]] || fail "$guard is missing or not executable."
summary() { # <file> <passed> <failed> <result>
  printf '{"result":"%s","passedTests":%s,"failedTests":%s,"skippedTests":0}\n' "$4" "$2" "$3" > "$1"
}
expect_guard_fail() { # <label> <guard args...>
  local label="$1"; shift
  if "$guard" "$@" >/dev/null 2>&1; then fail "Test-count guard missed: $label"; fi
}
g="$tmp/guard"; mkdir -p "$g"
summary "$g/ok.json" 460 0 Passed
"$guard" xcresult "$g/ok.json" 450 >/dev/null || fail "Test-count guard rejects a full, passing run."
summary "$g/short.json" 95 0 Passed
expect_guard_fail "an xcresult with a cut-short run (95 of 450)" xcresult "$g/short.json" 450
summary "$g/failed.json" 459 1 Failed
expect_guard_fail "an xcresult with a failure" xcresult "$g/failed.json" 450
summary "$g/odd.json" 460 0 Failed
expect_guard_fail "an xcresult whose result is not Passed" xcresult "$g/odd.json" 450
printf '{"result":"Passed"}\n' > "$g/nocount.json"
expect_guard_fail "an xcresult without test counts" xcresult "$g/nocount.json" 450
: > "$g/empty.json"
expect_guard_fail "an empty xcresult summary" xcresult "$g/empty.json" 450
expect_guard_fail "a missing xcresult summary" xcresult "$g/missing.json" 450
printf "Test Suite 'All tests' passed.\n\t Executed 18 tests, with 0 failures (0 unexpected) in 0.4 (0.4) seconds\n" > "$g/ok.log"
"$guard" xctest-log "$g/ok.log" 15 >/dev/null || fail "Test-count guard rejects a full XCTest log."
printf "Test Case '-[A.B testOne]' passed (0.1 seconds).\n" > "$g/nosummary.log"
expect_guard_fail "an XCTest log with no Executed summary" xctest-log "$g/nosummary.log" 15
printf "\t Executed 3 tests, with 0 failures (0 unexpected) in 0.1 (0.1) seconds\n" > "$g/short.log"
expect_guard_fail "an XCTest log with a cut-short run (3 of 15)" xctest-log "$g/short.log" 15
printf "\t Executed 18 tests, with 1 failure (0 unexpected) in 0.4 (0.4) seconds\n" > "$g/failed.log"
expect_guard_fail "an XCTest log with a failure" xctest-log "$g/failed.log" 15
expect_guard_fail "a bad mode" nonsense "$g/ok.log" 15
expect_guard_fail "a non-numeric floor" xctest-log "$g/ok.log" many

step "Network gate (scripts/check.sh --network-only)"
# Copies of the scanned folders under $TMPDIR, broken one way at a time: the real tree is
# never edited. The gate must pass on the real tree and fail on each broken copy.
fetcher=App/Widgets/BuiltIn/NowPlaying/SpotifyArtworkFetcher.swift
[[ -f "$fetcher" ]] || fail "$fetcher is missing."
scripts/check.sh --network-only >/dev/null || fail "The network gate fails on the real tree."
net_copy() { # <dir>: a fresh copy of what the network gate scans, plus check.sh
  [[ -d "$1" ]] && chmod -R u+rwX "$1"
  rm -rf "$1"
  mkdir -p "$1/scripts" "$1/Packages"
  cp scripts/check.sh project.yml "$1/scripts/"
  mv "$1/scripts/project.yml" "$1/"
  cp -R App Relaunch "$1/"
  rsync -a --exclude .build --exclude .swiftpm Packages/PockKit "$1/Packages/"
}
add_target() { # <dir> <sources block>: a tool target placed first under targets:
  BLOCK="$2" awk '{ print } /^targets:/ { print "  Extra:"; print "    type: tool"; print "    platform: macOS"; print ENVIRON["BLOCK"] }' "$1/project.yml" > "$1/project.yml.new"
  mv "$1/project.yml.new" "$1/project.yml"
}
expect_net_fail() { # <dir> <label>
  if "$1/scripts/check.sh" --network-only >/dev/null 2>&1; then fail "Network gate missed: $2"; fi
}
net="$tmp/network"
net_copy "$net"
"$net/scripts/check.sh" --network-only >/dev/null || fail "The network gate fails on an unchanged copy."
printf '\nlet stray = URLSession.shared\n' >> "$net/App/AppDelegate.swift"
expect_net_fail "$net" "URLSession in another App file"
net_copy "$net"
printf '\nprivate let other = "api.spotify.com"\n' >> "$net/$fetcher"
expect_net_fail "$net" "\"api.spotify.com\" in the fetcher"
net_copy "$net"
printf '\n// https://i.scdn.co/image\n' >> "$net/$fetcher"
expect_net_fail "$net" "an https:// literal in the fetcher"
net_copy "$net"
printf '\nimport Network\nlet c: NWConnection? = nil\n' >> "$net/Relaunch/main.swift"
expect_net_fail "$net" "NWConnection in Relaunch/"
net_copy "$net"
printf '\nlet m = NWPathMonitor()\n' >> "$net/App/AppDelegate.swift"
expect_net_fail "$net" "NWPathMonitor in App/"
net_copy "$net"
printf '\nlet s: CFStream? = nil\n' >> "$net/Packages/PockKit/PockKit/Sources/Protocols/PKWidgetPreference.swift"
expect_net_fail "$net" "CFStream in PockKit sources"
net_copy "$net"
mkdir -p "$net/App/Tests" && printf 'let u = URLSession.shared\n' > "$net/App/Tests/Sneaky.swift"
expect_net_fail "$net" "a Tests/ folder inside App/ (exclusions apply only in PockKit)"
net_copy "$net"
sed -i '' 's/"i\.scdn\.co"/"i.scdn.co.evil.com"/' "$net/$fetcher"
expect_net_fail "$net" "the fetcher without the \"i.scdn.co\" literal"
net_copy "$net"
printf '\nprivate let again = "i.scdn.co"\n' >> "$net/$fetcher"
expect_net_fail "$net" "\"i.scdn.co\" twice in the fetcher"
net_copy "$net"
printf '<!-- http://www.apple.com/DTDs/PropertyList-1.0.dtd -->\n' > "$net/App/Notes.xib"
expect_net_fail "$net" "the plist DTD URL outside a .plist or .entitlements"
net_copy "$net"
printf '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n' > "$net/App/Extra.plist"
"$net/scripts/check.sh" --network-only >/dev/null || fail "The network gate rejects the plist DTD URL in a .plist."
printf '<string>https://example.invalid</string>\n' >> "$net/App/Extra.plist"
expect_net_fail "$net" "another URL in a .plist"
for api in CFReadStream CFWriteStream getStreamsToHost NSURLDownload; do
  net_copy "$net"
  printf '\nlet x = "%s"\n' "$api" >> "$net/App/AppDelegate.swift"
  expect_net_fail "$net" "$api in App/"
done
net_copy "$net"
printf '\nlet d = try? Data(contentsOf: URL(string: "x-y:z")!)\n' >> "$net/App/AppDelegate.swift"
expect_net_fail "$net" "Data(contentsOf: URL(...)) in App/"
net_copy "$net"
printf '\nfunc f(url: URL) { _ = NSImage(contentsOf: url) }\n' >> "$net/Relaunch/main.swift"
expect_net_fail "$net" "NSImage(contentsOf: url) in Relaunch/"
net_copy "$net"
printf '\nfunc g(u: URL) { _ = try? String(contentsOf:u) }\n' >> "$net/App/AppDelegate.swift"
expect_net_fail "$net" "String(contentsOf:u) in App/"
net_copy "$net"
printf '\nfunc h(p: String) { _ = try? String(contentsOfFile: p); _ = NSImage(contentsOfFile: p) }\n' >> "$net/App/AppDelegate.swift"
"$net/scripts/check.sh" --network-only >/dev/null || fail "The network gate rejects a contentsOfFile: read."
net_copy "$net"
add_target "$net" $'    sources:\n      - path: Elsewhere'
expect_net_fail "$net" "project.yml listing a source path outside the scanned folders"
net_copy "$net"
add_target "$net" '    sources: [Elsewhere]'
expect_net_fail "$net" "project.yml with an inline sources list"
net_copy "$net"
add_target "$net" $'    sources:\n    - path: Elsewhere'
expect_net_fail "$net" "project.yml with sources items at the key's own indent"
net_copy "$net"
add_target "$net" $'    sources:\n      - path: App/../Elsewhere'
expect_net_fail "$net" "project.yml with a .. in a source path"
net_copy "$net"
add_target "$net" $'    sources:\n      - path: ./App/../../outside'
expect_net_fail "$net" "project.yml with a source path that normalises outside the repo"
net_copy "$net"
printf 'include:\n  - extra.yml\n' >> "$net/project.yml"
expect_net_fail "$net" "project.yml with a top-level include:"
net_copy "$net"
printf 'targets: {Extra: {type: tool, platform: macOS, sources: [Elsewhere]}}\n' >> "$net/project.yml"
expect_net_fail "$net" "project.yml with a flow-style targets: value"
net_copy "$net"
printf 'packages: {Evil: {path: Elsewhere}}\n' >> "$net/project.yml"
expect_net_fail "$net" "project.yml with a flow-style packages: value"
for reader in NSDictionary NSArray NSAttributedString; do
  net_copy "$net"
  printf '\nfunc r(u: URL) { _ = %s(contentsOf: u) }\n' "$reader" >> "$net/App/AppDelegate.swift"
  expect_net_fail "$net" "$reader(contentsOf:) in App/"
done
net_copy "$net"
printf '\nfunc i(u: URL) { let d: Data? = try? .init(contentsOf: u); _ = d }\n' >> "$net/App/AppDelegate.swift"
expect_net_fail "$net" ".init(contentsOf:) in App/"
net_copy "$net"
rm "$net/project.yml"
expect_net_fail "$net" "project.yml missing"
net_copy "$net"
chmod 000 "$net/App/AppDelegate.swift"
expect_net_fail "$net" "an unreadable file (grep error must be fatal)"
chmod 644 "$net/App/AppDelegate.swift"
net_copy "$net"
mv "$net/$fetcher" "$net/App/Widgets/BuiltIn/NowPlaying/CoverDownloader.swift"
expect_net_fail "$net" "the fetcher renamed"
# The lyrics file (spec 9.13): lrclib.net only.
lyrics=App/Widgets/BuiltIn/NowPlaying/LyricsFetcher.swift
[[ -f "$lyrics" ]] || fail "$lyrics is missing."
net_copy "$net"
"$net/scripts/check.sh" --network-only >/dev/null || fail "The network gate rejects the lyrics file on an unchanged copy."
printf '\nlet stray = URLSession.shared\n' >> "$net/App/Widgets/BuiltIn/NowPlaying/NowPlayingWidget.swift"
expect_net_fail "$net" "URLSession in another Now Playing file"
for other in api.spotify.com i.scdn.co discord.com example.org; do
  net_copy "$net"
  printf '\nprivate let other = "%s"\n' "$other" >> "$net/$lyrics"
  expect_net_fail "$net" "\"$other\" in the lyrics file"
done
net_copy "$net"
printf '\nprivate let again = "lrclib.net"\n' >> "$net/$lyrics"
expect_net_fail "$net" "\"lrclib.net\" twice in the lyrics file"
net_copy "$net"
printf '\n// https://lrclib.net/api/get\n' >> "$net/$lyrics"
expect_net_fail "$net" "an https:// literal in the lyrics file"
net_copy "$net"
sed -i '' 's/"lrclib\.net"/"lrclib.net.evil.com"/' "$net/$lyrics"
expect_net_fail "$net" "the lyrics file without the \"lrclib.net\" literal"
net_copy "$net"
printf '\nprivate let again = "lrclib.net"\n' >> "$net/$fetcher"
expect_net_fail "$net" "\"lrclib.net\" in the cover fetcher"
net_copy "$net"
printf '\nprivate let more = "/api/search"\n' >> "$net/$lyrics"
expect_net_fail "$net" "a second path literal in the lyrics file"
net_copy "$net"
printf '\nprivate let again = "/api/get"\n' >> "$net/$lyrics"
expect_net_fail "$net" "\"/api/get\" twice in the lyrics file"
net_copy "$net"
sed -i '' 's|"/api/get"|"/api/other"|' "$net/$lyrics"
expect_net_fail "$net" "the lyrics file without the \"/api/get\" literal"
net_copy "$net"
mv "$net/$lyrics" "$net/App/Widgets/BuiltIn/NowPlaying/LyricsLoader.swift"
expect_net_fail "$net" "the lyrics file renamed"
# The Discord sign-in file (spec 9.11): POST to discord.com/api/oauth2/token only.
token=App/Widgets/BuiltIn/Discord/DiscordTokenExchange.swift
ipc=App/Widgets/BuiltIn/Discord/DiscordIPCClient.swift
[[ -f "$token" ]] || fail "$token is missing."
[[ -f "$ipc" ]] || fail "$ipc is missing."
net_copy "$net"
printf '\nlet stray = URLSession.shared\n' >> "$net/App/Widgets/BuiltIn/Discord/DiscordRPCSession.swift"
expect_net_fail "$net" "URLSession in another Discord file"
net_copy "$net"
printf '\nlet c = URLSession.shared\n' >> "$net/$ipc"
expect_net_fail "$net" "URLSession in the IPC file"
for other in api.discord.gg cdn.discordapp.com discord.gg i.scdn.co; do
  net_copy "$net"
  printf '\nprivate let other = "%s"\n' "$other" >> "$net/$token"
  expect_net_fail "$net" "\"$other\" in the token file"
done
net_copy "$net"
printf '\nprivate let again = "discord.com"\n' >> "$net/$token"
expect_net_fail "$net" "\"discord.com\" twice in the token file"
net_copy "$net"
sed -i '' 's/"discord\.com"/"discord.com.evil.com"/' "$net/$token"
expect_net_fail "$net" "the token file without the \"discord.com\" literal"
net_copy "$net"
printf '\nprivate let authorize = "/api/oauth2/authorize"\n' >> "$net/$token"
expect_net_fail "$net" "a second path literal in the token file"
net_copy "$net"
printf '\nprivate let again = "/api/oauth2/token"\n' >> "$net/$token"
expect_net_fail "$net" "the token path twice in the token file"
net_copy "$net"
printf '\nfunc g(r: inout URLRequest) { r.httpMethod = "GET" }\n' >> "$net/$token"
expect_net_fail "$net" "httpMethod = \"GET\" in the token file"
net_copy "$net"
printf '\n// https://discord.com/api/oauth2/token\n' >> "$net/$token"
expect_net_fail "$net" "an https:// literal in the token file"
net_copy "$net"
printf '\nlet redirect = "http://127.0.0.1"\n' >> "$net/App/Widgets/BuiltIn/Discord/DiscordPreferencesViewController.swift"
expect_net_fail "$net" "an http:// literal in the Discord pane"
net_copy "$net"
mv "$net/$token" "$net/App/Widgets/BuiltIn/Discord/DiscordSignIn.swift"
expect_net_fail "$net" "the token file renamed"

step "Socket gate (scripts/check.sh --network-only)"
# Sockets only in the Discord IPC file, and only Unix-domain ones (spec 9.11).
for where in "$ipc" App/AppDelegate.swift Relaunch/main.swift Packages/PockKit/PockKit/Sources/Protocols/PKWidgetPreference.swift; do
  net_copy "$net"
  printf '\nlet family = AF_INET\n' >> "$net/$where"
  expect_net_fail "$net" "AF_INET in $where"
done
for api in sockaddr_in getaddrinfo SOCK_DGRAM PF_INET NWListener; do
  net_copy "$net"
  printf '\nlet x = "%s"\n' "$api" >> "$net/$ipc"
  expect_net_fail "$net" "$api in the IPC file"
done
net_copy "$net"
printf '\nlet fd = socket(AF_UNIX, SOCK_STREAM, 0)\n' >> "$net/App/AppDelegate.swift"
expect_net_fail "$net" "socket( outside the IPC file"
net_copy "$net"
printf '\nlet fd = socket(1, 1, 0)\n' >> "$net/App/Widgets/BuiltIn/Discord/DiscordRPCSession.swift"
expect_net_fail "$net" "socket( in another Discord file"
net_copy "$net"
printf '\nlet fd = Darwin.socket(1, 1, 0)\n' >> "$net/App/AppDelegate.swift"
expect_net_fail "$net" "Darwin.socket( outside the IPC file"
net_copy "$net"
printf '\nvar a = sockaddr_un()\n' >> "$net/Relaunch/main.swift"
expect_net_fail "$net" "sockaddr_un outside the IPC file"
net_copy "$net"
printf '\nlet f = AF_UNIX\n' >> "$net/$token"
expect_net_fail "$net" "AF_UNIX in the token file"
net_copy "$net"
rm "$net/$ipc"
expect_net_fail "$net" "the IPC file missing"
net_copy "$net"
printf '\nfunc open(_ s: String) -> Int { return s.count }\nlet n = open("x")\n' >> "$net/App/AppDelegate.swift"
"$net/scripts/check.sh" --network-only >/dev/null || fail "The socket gate rejects ordinary code."

step "Network gate: missing folders"
net_copy "$net"
rm -rf "$net/App"
expect_net_fail "$net" "App/ missing"
net_copy "$net"
rm -rf "$net/Packages/PockKit"
expect_net_fail "$net" "Packages/PockKit missing"

step "Provenance gate (scripts/check.sh --provenance-only)"
# Throwaway copies under $TMPDIR. The forbidden widget name is assembled from pieces.
scripts/check.sh --provenance-only >/dev/null || fail "The provenance gate fails on the real tree."
FORBIDDEN="dock""-widget"
for dir in Relaunch Tools/Art; do
  pv="$tmp/provenance"; rm -rf "$pv"; mkdir -p "$pv/scripts" "$pv/$dir"
  cp scripts/check.sh "$pv/scripts/"
  "$pv/scripts/check.sh" --provenance-only >/dev/null || fail "The provenance gate fails on an empty copy."
  printf '// from %s\n' "$FORBIDDEN" > "$pv/$dir/Planted.swift"
  if "$pv/scripts/check.sh" --provenance-only >/dev/null 2>&1; then fail "Provenance gate missed a forbidden name in $dir/."; fi
done

step "Attribution fallback (scripts/check.sh --attribution-only)"
# A clone with no develop and no origin: the gate must scan the whole history, not skip.
ac="$tmp/attribution-clone"
git clone -q --single-branch --no-tags "$PWD" "$ac"
git -C "$ac" remote remove origin
git -C "$ac" checkout -q -b gate-test
git -C "$ac" branch -D develop >/dev/null 2>&1 || true
git -C "$ac" config user.name gate-test
git -C "$ac" config user.email gate-test@example.invalid
git -C "$ac" config commit.gpgsign false
cp scripts/check.sh scripts/attribution-scan.sh "$ac/scripts/"
git -C "$ac" commit -q --allow-empty --cleanup=verbatim -m "feat(x): planted"$'\n\n'"${TRAILER}: Someone <someone@example.invalid>"
rc=0; (cd "$ac" && CHECK_BASE= scripts/check.sh --attribution-only) > "$tmp/attribution-fallback.log" 2>&1 || rc=$?
[[ $rc -eq 1 ]] || { cat "$tmp/attribution-fallback.log"; fail "The attribution gate should fail on a planted trailer without develop, exited $rc."; }
grep -q 'scanning every commit' "$tmp/attribution-fallback.log" || fail "The attribution gate did not fall back to the whole history."

if [[ -f scripts/tests/mirror.sh ]]; then bash scripts/tests/mirror.sh "$tmp"; fi

step "Build copies are unregistered (scripts/lib/unregister-builds.sh)"
# A fake lsregister records its arguments: the real LaunchServices database is never touched.
unreg=scripts/lib/unregister-builds.sh
[[ -x "$unreg" ]] || fail "$unreg is missing or not executable."
u="$tmp/unregister"; mkdir -p "$u/bin" "$u/dd/Build/Products/Debug/Touchbar Customizations.app/Contents" \
  "$u/dd/Build/Products/Release/Touchbar Customizations.app/Contents"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s"\n' "$u/calls.log" > "$u/bin/lsregister"; chmod +x "$u/bin/lsregister"
ln -s /Applications "$u/apps-link"
for target in /Applications /Applications/ "/Applications/Touchbar Customizations.app" /Applications/../Applications "$u/apps-link"; do
  : > "$u/calls.log"
  TBC_LSREGISTER="$u/bin/lsregister" "$unreg" "$target" 2>/dev/null || fail "$unreg failed on $target."
  [[ ! -s "$u/calls.log" ]] || fail "$unreg called lsregister for $target: $(cat "$u/calls.log")"
done
: > "$u/calls.log"
TBC_LSREGISTER="$u/bin/lsregister" "$unreg" "$u/missing" || fail "$unreg fails on a missing directory."
TBC_LSREGISTER="$u/bin/lsregister" "$unreg" "$u" || fail "$unreg failed on a build directory."
[[ $(grep -c '^-u ' "$u/calls.log") -eq 2 ]] || fail "$unreg should unregister the 2 built copies: $(cat "$u/calls.log")"
if grep -q '/Applications' "$u/calls.log"; then fail "$unreg touched /Applications: $(cat "$u/calls.log")"; fi

step "Release workflow (.github/workflows/release-please.yml)"
# Least privilege and the asset upload: nothing granted by default, write access only
# on the two jobs that need it, both limited to the public repo, and the upload job
# runs only for a created release, builds with build-release.sh and attaches both files.
command -v ruby >/dev/null || fail "ruby is needed to read the release workflow (it ships with macOS)."
ruby -ryaml - .github/workflows/release-please.yml <<'RUBY' || fail "release-please.yml does not meet the release rules above."
w = YAML.load_file(ARGV[0])
errors = []
errors << "top-level permissions must be {}" unless w["permissions"] == {}
jobs = w["jobs"] || {}
rp, up = jobs["release-please"], jobs["upload-assets"]
errors << "missing job release-please" unless rp
errors << "missing job upload-assets" unless up
repo_guard = "github.repository == 'GaryCharbel/macos-touchbar-customizations'"
if rp
  errors << "release-please: permissions" unless rp["permissions"] == { "contents" => "write", "pull-requests" => "write" }
  errors << "release-please: repository guard" unless rp["if"].to_s.include?(repo_guard)
  errors << "release-please: outputs" unless (rp["outputs"] || {}).keys.sort == %w[release_created tag_name]
end
if up
  errors << "upload-assets: permissions must be contents: write only" unless up["permissions"] == { "contents" => "write" }
  errors << "upload-assets: repository guard" unless up["if"].to_s.include?(repo_guard)
  errors << "upload-assets: must run only when release_created" unless up["if"].to_s.include?("needs.release-please.outputs.release_created == 'true'")
  errors << "upload-assets: must need release-please" unless Array(up["needs"]).include?("release-please")
  errors << "upload-assets: must run on macOS" unless up["runs-on"].to_s.start_with?("macos")
  steps = up["steps"] || []
  co = steps.find { |st| st["uses"].to_s.start_with?("actions/checkout@") }
  errors << "upload-assets: must check out the tag" unless co && co.dig("with", "ref").to_s.include?("tag_name")
  runs = steps.map { |st| st["run"].to_s }.join("\n")
  errors << "upload-assets: must run scripts/build-release.sh" unless runs.include?("scripts/build-release.sh")
  errors << "upload-assets: must upload with gh release upload" unless runs.include?("gh release upload")
  errors << "upload-assets: must upload SHA256SUMS.txt" unless runs.include?("SHA256SUMS.txt")
  errors << "upload-assets: must not use --snapshot" if runs.include?("--snapshot")
end
errors << "upload-assets: must use the job's GITHUB_TOKEN, not a secret" if up && up.to_s.include?("secrets.")
unless errors.empty?
  puts errors
  exit 1
end
RUBY

step "Entitlements"
ent=App/Bundle/TouchbarCustomizations.entitlements
[[ -f "$ent" ]] || fail "$ent not found."
plutil -lint "$ent" >/dev/null || fail "$ent is not a valid plist."
grep -qE '^[[:space:]]*CODE_SIGN_ENTITLEMENTS:[[:space:]]*App/Bundle/TouchbarCustomizations\.entitlements[[:space:]]*$' project.yml \
  || fail "project.yml does not point CODE_SIGN_ENTITLEMENTS at $ent."
# The Relaunch helper needs no entitlements, so it has no entitlements file.
[[ ! -e Relaunch/Relaunch.entitlements ]] || fail "Relaunch/Relaunch.entitlements is back; the helper needs no entitlements."
if grep -qE 'CODE_SIGN_ENTITLEMENTS:[[:space:]]*Relaunch/' project.yml; then fail "project.yml gives the Relaunch helper an entitlements file."; fi
# Release builds must not get Xcode's injected get-task-allow (both targets).
[[ $(grep -cE '^[[:space:]]*CODE_SIGN_INJECT_BASE_ENTITLEMENTS:[[:space:]]*NO[[:space:]]*$' project.yml) -ge 2 ]] \
  || fail "project.yml must set CODE_SIGN_INJECT_BASE_ENTITLEMENTS: NO for Release in both the app and the helper."
if [[ -z "$app" ]]; then
  warn "No --app given: skipping the codesign entitlements check."
else
  [[ -d "$app" ]] || fail "$app is not a built app (run the Debug build first)."
  codesign -d --entitlements - "$app" >/dev/null 2>&1 || fail "codesign -d --entitlements - failed on $app."
  # Neither binary may weaken the hardened runtime. This is the Debug build, so Xcode's
  # injected get-task-allow is allowed here; scripts/build-release.sh rejects it too.
  weak='cs\.debugger|disable-library-validation|allow-dyld-environment-variables|allow-jit|allow-unsigned-executable-memory|disable-executable-page-protection'
  helper="$app/Contents/Resources/Relaunch"
  [[ -f "$helper" ]] || fail "$helper is missing."
  for bin in "$app" "$helper"; do
    ents=$(codesign -d --entitlements - --xml "$bin" 2>/dev/null) || fail "codesign -d --entitlements - failed on $bin."
    if printf '%s' "$ents" | grep -qE "$weak"; then
      fail "$bin has a weakening entitlement: $(printf '%s' "$ents" | grep -oE "$weak" | sort -u | tr '\n' ' ')"
    fi
  done
fi

printf '\n\033[1;32m✔ Gates passed\033[0m\n'
