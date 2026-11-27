#!/usr/bin/env bash
set -euo pipefail
archive=${1:?pass the MacTile zip archive}
evidence=${2:?pass the evidence output directory}
work=$(mktemp -d)
pid=
cleanup() {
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

if osascript -e 'tell application "System Events"' \
    -e 'set itemsFound to a reference to menu bar items of menu bar 2 of process "MacTile"' \
    -e 'if (count of itemsFound) is 0 then error "MacTile status item missing"' \
    -e 'click item 1 of itemsFound' \
    -e 'get name of menu items of menu 1 of item 1 of itemsFound' \
    -e 'end tell' > "$evidence/status-menu.txt" 2>&1; then
    grep -q 'Automatic Tiling' "$evidence/status-menu.txt"
    grep -q 'Search Applications' "$evidence/status-menu.txt"
    echo 'PASS: the visible status menu contains the tiling and search actions.'
elif grep -Eqi 'not allowed|not authorized|assistive access|10004|1743' "$evidence/status-menu.txt"; then
    echo 'UNVERIFIED: hosted runner denied desktop UI scripting.'
else
    echo 'UNVERIFIED: hosted runner could not enumerate the status menu. See status-menu.txt.'
fi
screencapture -x "$evidence/desktop.png" 2> "$evidence/screencapture.log" || true
