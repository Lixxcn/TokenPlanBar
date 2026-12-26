#!/bin/bash
# Build, install to ~/Applications, and start via a LaunchAgent (auto-start at login).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LABEL="com.lixx.TokenPlanBar"
APP_SRC="$ROOT/dist/TokenPlanBar.app"
APP_DEST="${HOME:?}/Applications/TokenPlanBar.app"
AGENT_DIR="${HOME:?}/Library/LaunchAgents"
AGENT_PLIST="$AGENT_DIR/$LABEL.plist"
EXECUTABLE="$APP_DEST/Contents/MacOS/TokenPlanBar"
UID_NUM="$(id -u)"

"$ROOT/scripts/build.sh"

mkdir -p "${HOME:?}/Applications" "$AGENT_DIR"

# Stop an older copy / unload an older agent, if present.
launchctl bootout "gui/$UID_NUM/$LABEL" 2>/dev/null || true
pkill -f -- "$EXECUTABLE" 2>/dev/null || true
sleep 0.3

rm -rf "$APP_DEST"
ditto "$APP_SRC" "$APP_DEST"

cat > "$AGENT_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>$EXECUTABLE</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>ProcessType</key>
    <string>Interactive</string>
    <key>LimitLoadToSessionType</key>
    <string>Aqua</string>
</dict>
</plist>
EOF

plutil -lint "$AGENT_PLIST" >/dev/null

LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
if [ -x "$LSREGISTER" ]; then
    "$LSREGISTER" -f "$APP_DEST" >/dev/null 2>&1 || true
fi

launchctl enable "gui/$UID_NUM/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$UID_NUM" "$AGENT_PLIST"

echo "==> Installed $APP_DEST"
echo "==> LaunchAgent $AGENT_PLIST"
echo "==> TokenPlanBar is starting now. Look for 'TP …' in the menu bar."
