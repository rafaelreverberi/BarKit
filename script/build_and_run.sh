#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
root="$PWD"
app="$root/build/BarKit.app"
mode="${1:-run}"
case "$mode" in run|--verify|--debug|--logs|--telemetry) ;; *) exit 2 ;; esac

running_app_pids() {
  ps -axo pid=,comm= | awk -v binary="$app/Contents/MacOS/BarKit" '
    { pid = $1; sub(/^[[:space:]]*[0-9]+[[:space:]]+/, ""); if ($0 == binary) print pid }
  '
}

# Build into a staging directory so a failed build leaves the working app intact.
xcodebuild -project BarKit.xcodeproj -scheme BarKit -configuration Release \
  -derivedDataPath build/DerivedData -destination 'platform=macOS' build
# Reuse the live bundle until its normal quit path has restored any managed switches.
if [[ -n "$(running_app_pids)" ]]; then
  swift -e 'import AppKit
let path = CommandLine.arguments[1]
for app in NSRunningApplication.runningApplications(withBundleIdentifier: "dev.privora.BarKit")
where app.bundleURL?.resolvingSymlinksInPath().path == path {
    if !app.terminate() { exit(1) }
}' "$app" || exit 1
  for attempt in {1..30}; do
    [[ -n "$(running_app_pids)" ]] || break
    sleep 0.2
  done
  if [[ -n "$(running_app_pids)" ]]; then
    echo "BarKit is still running. Resolve the recovery prompt in BarKit and retry." >&2
    exit 1
  fi
fi
staging="$(mktemp -d "$root/build/.stage.XXXXXX")"
trap 'rm -rf "$staging"' EXIT
ditto build/DerivedData/Build/Products/Release/BarKit.app "$staging/BarKit.app"
/usr/bin/codesign --verify --strict "$staging/BarKit.app"
rm -rf "$app"
mv "$staging/BarKit.app" "$app"
if [[ "$mode" == --debug ]]; then exec lldb -- "$app/Contents/MacOS/BarKit"; fi
open -n "$app"
case "$mode" in
  --verify) sleep 1; pids="$(running_app_pids)"; [[ -n "$pids" ]]; printf '%s\n' "$pids" ;;
  --logs) exec /usr/bin/log stream --style compact --predicate 'process == "BarKit"' ;;
  --telemetry) exec /usr/bin/log stream --style compact --predicate 'subsystem == "dev.privora.BarKit"' ;;
esac
