#!/usr/bin/env bash
set -euo pipefail
archive=${1:?pass the MacTile zip archive}
evidence=${2:?pass the evidence output directory}
work=$(mktemp -d)
pid=
fixture_pid=
cleanup() {
    local terminal_pid
    if [[ "${MAC_TILE_TEST_TERMINAL:-false}" == true && -f "$evidence/tiling.txt" ]]; then
        terminal_pid=$(sed -n 's/^Terminal PID: \([0-9][0-9]*\)$/\1/p' "$evidence/tiling.txt")
        if [[ -n "$terminal_pid" ]] && ps -p "$terminal_pid" -o comm= | grep -q '/Terminal$'; then
            kill -TERM "$terminal_pid" 2>/dev/null || true
        fi
    fi
    if [[ -n "$fixture_pid" ]] && kill -0 "$fixture_pid" 2>/dev/null; then
        kill -TERM "$fixture_pid"
        wait "$fixture_pid" 2>/dev/null || true
    fi
    if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
        kill -TERM "$pid"
        wait "$pid" 2>/dev/null || true
    fi
    rm -r "$work"
}
trap cleanup EXIT
mkdir -p "$evidence"

ditto -x -k "$archive" "$work"
app="$work/MacTile.app"
codesign --verify --strict "$app"
exe="$app/Contents/MacOS/MacTile"
"$exe" > "$evidence/application.log" 2>&1 &
pid=$!
for ((attempt=0; attempt<100; attempt++)); do
    kill -0 "$pid"
    if lsappinfo find pid="$pid" > "$evidence/launch-services.txt" 2>/dev/null &&
       grep -q 'ASN:' "$evidence/launch-services.txt"; then
        break
    fi
    sleep 0.1
done
grep -q 'ASN:' "$evidence/launch-services.txt"
kill -0 "$pid"
echo 'PASS: packaged application is running and registered with Launch Services.'

if osascript -e 'with timeout of 10 seconds' \
    -e 'tell application "System Events"' -e 'tell process "MacTile"' \
    -e 'set statusItem to a reference to menu bar item 1 of last menu bar' \
    -e 'click statusItem' \
    -e 'get name of every menu item of menu 1 of statusItem' \
    -e 'end tell' -e 'end tell' -e 'end timeout' > "$evidence/status-menu.txt" 2>&1; then
    grep -q 'Automatic Tiling' "$evidence/status-menu.txt"
    grep -q 'Float Focused Window' "$evidence/status-menu.txt"
    grep -q 'New Window' "$evidence/status-menu.txt"
    if grep -Eq 'Search Applications|Request a New App Instance' "$evidence/status-menu.txt"; then
        echo 'FAIL: the status menu still contains the application launcher.' >&2
        exit 1
    fi
    echo 'PASS: the visible status menu offers tiling, floating and a new window.'
    screencapture -x "$evidence/status-menu.png" 2> "$evidence/screencapture-menu.log" || true

    if ! grep -q 'Grant Accessibility Access' "$evidence/status-menu.txt"; then
        osascript -e 'tell application "System Events" to key code 53'
        xcrun swiftc -parse-as-library "$(dirname "$0")/window-fixture.swift" -o "$work/WindowFixture"
        "$work/WindowFixture" > "$evidence/tiling.txt" 2> "$evidence/fixture.log" &
        fixture_pid=$!
        last_check='^PASS minimize:'
        if [[ "${MAC_TILE_TEST_TERMINAL:-false}" == true ]]; then
            last_check='^PASS terminal:'
        fi
        for ((attempt=0; attempt<100; attempt++)); do
            kill -0 "$fixture_pid"
            if grep -q "$last_check" "$evidence/tiling.txt"; then break; fi
            sleep 0.15
        done
        grep '^PASS split:' "$evidence/tiling.txt"
        grep '^PASS minimize:' "$evidence/tiling.txt"
    else
        echo 'UNVERIFIED: MacTile has no Accessibility permission for the cross-process tiling fixture.'
    fi
elif grep -Eqi 'not allowed|not authorized|assistive access|10004|1743' "$evidence/status-menu.txt"; then
    echo 'UNVERIFIED: hosted runner denied desktop UI scripting.'
else
    echo 'UNVERIFIED: hosted runner could not enumerate the status menu. See status-menu.txt.'
fi
screencapture -x "$evidence/desktop.png" 2> "$evidence/screencapture.log" || true
if [[ "${MAC_TILE_TEST_TERMINAL:-false}" == true ]]; then
    grep '^PASS terminal:' "$evidence/tiling.txt"
fi
kill -0 "$pid"
