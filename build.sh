#!/bin/sh
# Builds BlorpPad.app for Apple silicon and Intel Macs, and zips it for sharing.
# Needs the Xcode command line tools: xcode-select --install
set -e
cd "$(dirname "$0")"
rm -rf dist
app=dist/BlorpPad/BlorpPad.app
mkdir -p "$app/Contents/MacOS"
for arch in arm64 x86_64; do
  swiftc -O -target $arch-apple-macos14.0 Sources/*.swift -o dist/BlorpPad-$arch &
  eval "pid_$arch=\$!"
done
wait $pid_arm64
wait $pid_x86_64
lipo -create dist/BlorpPad-arm64 dist/BlorpPad-x86_64 -output "$app/Contents/MacOS/BlorpPad"
rm dist/BlorpPad-arm64 dist/BlorpPad-x86_64
cp Info.plist "$app/Contents/"
codesign --force -s - "$app"
cp "How to open.txt" dist/BlorpPad/
ditto -c -k --keepParent dist/BlorpPad dist/BlorpPad.zip
echo "Built $app and dist/BlorpPad.zip"
