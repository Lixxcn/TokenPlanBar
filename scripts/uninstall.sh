#!/bin/bash
# Stop TokenPlanBar and remove its app, LaunchAgent and preferences.
set -euo pipefail

LABEL="com.lixx.TokenPlanBar"
APP_DEST="${HOME:?}/Applications/TokenPlanBar.app"
AGENT_PLIST="${HOME:?}/Library/LaunchAgents/$LABEL.plist"
UID_NUM="$(id -u)"

launchctl bootout "gui/$UID_NUM/$LABEL" 2>/dev/null || true
pkill -f -- "$APP_DEST/Contents/MacOS/TokenPlanBar" 2>/dev/null || true
rm -f "$AGENT_PLIST"
rm -rf "$APP_DEST"
defaults delete "$LABEL" 2>/dev/null || true
echo "==> Uninstalled TokenPlanBar"
