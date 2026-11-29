#!/bin/zsh
# Builds Platz (Release), signs it with the Apple Development identity and installs it to /Applications.
set -e
cd "$(dirname "$0")"
xcodegen generate -q
xcodebuild -project Platz.xcodeproj -scheme Platz -configuration Release -derivedDataPath build -quiet \
  CODE_SIGN_IDENTITY="-" build
APP=build/Build/Products/Release/Platz.app
ID=$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/{print $2; exit}')
if [ -n "$ID" ]; then
  # Erst das Widget (behält seine Sandbox-Berechtigung), dann die App
  for EXT in "$APP"/Contents/PlugIns/*.appex; do
    [ -d "$EXT" ] && codesign --force --sign "$ID" --preserve-metadata=identifier,entitlements,flags "$EXT"
  done
  codesign --force --sign "$ID" --preserve-metadata=identifier,entitlements,flags "$APP"
fi
mkdir -p dist
rm -rf dist/Platz.app && cp -R "$APP" dist/
(cd dist && rm -f Platz.zip && ditto -c -k --keepParent Platz.app Platz.zip)
# Paket für andere Macs: App + Anleitung
rm -rf dist/share && mkdir -p "dist/share/Platz" && cp -R "$APP" dist/share/Platz/ && cp INSTALL.txt "dist/share/Platz/So installierst du Platz.txt"
(cd dist/share && rm -f ../Platz-fuer-Kollegen.zip && ditto -c -k --keepParent Platz ../Platz-fuer-Kollegen.zip) && rm -rf dist/share
if [ "$1" = "install" ]; then
  pkill -x Platz 2>/dev/null || true
  rm -rf /Applications/Platz.app && cp -R "$APP" /Applications/
  echo "Installiert: /Applications/Platz.app"
fi
echo "Fertig: dist/Platz.app"
