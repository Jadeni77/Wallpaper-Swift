#!/bin/bash
# Installs LiveDesk: app -> ~/Applications, video -> Application Support,
# and a LaunchAgent so it starts at login.
#
# Usage: ./install.sh /path/to/video.mov
set -euo pipefail

cd "$(dirname "$0")"

VIDEO="${1:-}"
if [[ -z "$VIDEO" ]]; then
	echo "usage: ./install.sh /path/to/video.mov" >&2
	exit 1
fi
if [[ ! -f "$VIDEO" ]]; then
	echo "no such video: $VIDEO" >&2
	exit 1
fi

APP_DIR="$HOME/Applications"
SUPPORT_DIR="$HOME/Library/Application Support/LiveDesk"
AGENT="$HOME/Library/LaunchAgents/com.xiaobin.livedesk.plist"
LABEL="com.xiaobin.livedesk"

./build.sh

mkdir -p "$APP_DIR" "$SUPPORT_DIR" "$HOME/Library/LaunchAgents"

# Stop any running copy before replacing it. bootout only reaches the
# launchd-managed job, so also sweep up any manually started strays --
# two copies would both decode, doubling the battery cost.
launchctl bootout "gui/$UID/$LABEL" 2>/dev/null || true
pkill -x LiveDesk 2>/dev/null || true
sleep 1

rm -rf "$APP_DIR/LiveDesk.app"
cp -R dist/LiveDesk.app "$APP_DIR/LiveDesk.app"

# Copy the video somewhere permanent so clearing ~/Downloads can't break it.
cp "$VIDEO" "$SUPPORT_DIR/wallpaper.mov"

cat > "$AGENT" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>$LABEL</string>
	<key>ProgramArguments</key>
	<array>
		<string>$APP_DIR/LiveDesk.app/Contents/MacOS/LiveDesk</string>
	</array>
	<key>RunAtLoad</key>
	<true/>
	<key>KeepAlive</key>
	<dict>
		<key>SuccessfulExit</key>
		<false/>
	</dict>
	<key>StandardErrorPath</key>
	<string>$HOME/Library/Logs/LiveDesk.log</string>
</dict>
</plist>
PLIST

launchctl bootstrap "gui/$UID" "$AGENT"

echo "Installed. App: $APP_DIR/LiveDesk.app"
echo "Video:         $SUPPORT_DIR/wallpaper.mov"
echo "Log:           $HOME/Library/Logs/LiveDesk.log"
