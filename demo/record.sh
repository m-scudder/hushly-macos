#!/bin/bash
# Films the real Hushly hiding a pretend chat. Runs on a throwaway GitHub Mac, never on a personal one:
# it changes the wallpaper and desktop settings. Output goes to demo/out.
set -x
[ "$GITHUB_ACTIONS" = true ] || { echo "Run this only on GitHub Actions."; exit 1; }
cd "$(dirname "$0")/.."; OUT=$PWD/demo/out; W=/tmp/hushly-demo; mkdir -p "$OUT" "$W"; rm -f /tmp/hushly-demo-step /tmp/hushly-demo-next
sw_vers; system_profiler SPDisplaysDataType | grep -i resolution
[ -d "$W/Hushly.app" ] || cp -R build/Build/Products/Release/Hushly.app "$W/" || exit 1
app() { # name, bundle id
  mkdir -p "$W/$1.app/Contents/MacOS"
  swiftc -parse-as-library -O "demo/$1.swift" -o "$W/$1.app/Contents/MacOS/$1" || exit 1
  cat > "$W/$1.app/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>$2</string><key>CFBundleName</key><string>$1</string><key>CFBundleExecutable</key><string>$1</string><key>CFBundleIconFile</key><string>icon</string><key>CFBundlePackageType</key><string>APPL</string><key>NSHighResolutionCapable</key><true/></dict></plist>
P
  mkdir -p "$W/$1.app/Contents/Resources"; sips -s format icns "demo/$1.png" --out "$W/$1.app/Contents/Resources/icon.icns"
  codesign -s - -f "$W/$1.app"
}
app Chats com.hushly.demo.chats; app Slides com.hushly.demo.slides
# a calm, empty desktop
defaults write com.apple.finder CreateDesktop -bool false; killall Finder
defaults write com.apple.dock autohide -bool true; killall Dock
defaults write com.apple.menuextra.clock ShowDate -int 2
swiftc demo/desk.swift -o "$W/desk" && "$W/desk" "$PWD/demo/wallpaper.png"; sleep 3
# the chat is on Hushly's list before it starts
defaults write com.hushly.app protectedBundleIdentifiers -array com.hushly.demo.chats
open "$W/Slides.app"; sleep 2; open "$W/Chats.app"; sleep 2; open "$W/Hushly.app"; sleep 4
screencapture -x "$OUT/before.png"
osascript -e 'tell application "System Events" to get name of every process whose background only is false'
osascript -e 'tell application "System Events" to tell process "Hushly" to get {name, description, position, size} of every menu bar item of every menu bar'
menu() { osascript -e 'tell application "System Events" to tell process "Hushly" to click menu bar item 1 of menu bar 2' || osascript -e 'tell application "System Events" to tell process "Hushly" to click menu bar item 1 of menu bar 1'; }
( screencapture -v -V 17 -x "$W/raw.mov"; echo "recorder ended: $?" ) & R=$!
sleep 3.5; date +%T.%N
echo 1 > /tmp/hushly-demo-step; sleep 1.6; echo 2 > /tmp/hushly-demo-step; sleep 1.4
date +%T.%N; osascript -e 'tell application "System Events" to key code 4 using {control down, option down, command down}'
sleep 2; touch /tmp/hushly-demo-next; sleep 2; menu; sleep 1.5; screencapture -x "$OUT/menu.png"
osascript -e 'tell application "System Events" to get visible of process "Chats"'
wait $R; screencapture -x "$OUT/after.png"; ls -la "$W"
[ -s "$W/raw.mov" ] && cp "$W/raw.mov" "$OUT/hushly-raw.mov"
exit 0
