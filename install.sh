#!/bin/sh
# Build streamdeck-reconnect and run it as a login agent. Run again to update.
set -eu
cd "$(dirname "$0")"

label=local.streamdeck-reconnect
dest="$HOME/Library/Application Support/streamdeck-reconnect"
plist="$HOME/Library/LaunchAgents/$label.plist"
logfile="$HOME/Library/Logs/streamdeck-reconnect.log"

mkdir -p "$dest" "$HOME/Library/LaunchAgents"
swiftc -O -swift-version 5 Sources/main.swift -o "$dest/streamdeck-reconnect"

cat > "$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key>
  <array><string>$dest/streamdeck-reconnect</string><string>run</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ProcessType</key><string>Background</string>
  <key>LowPriorityIO</key><true/>
  <key>StandardOutPath</key><string>$logfile</string>
  <key>StandardErrorPath</key><string>$logfile</string>
</dict>
</plist>
EOF

launchctl bootout "gui/$(id -u)/$label" 2>/dev/null && sleep 1 || true
launchctl bootstrap "gui/$(id -u)" "$plist"
echo "installed; log: $logfile"
