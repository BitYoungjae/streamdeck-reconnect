#!/bin/sh
# Stop the login agent and remove what install.sh put in place (the log stays).
set -eu
label=local.streamdeck-reconnect
launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/$label.plist"
rm -f "$HOME/Library/Application Support/streamdeck-reconnect/streamdeck-reconnect"
rmdir "$HOME/Library/Application Support/streamdeck-reconnect" 2>/dev/null || true
echo "uninstalled"
