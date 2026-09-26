#!/bin/zsh
# Kullanım: ./build.sh          -> "dist/Not Defteri.app"
#           ./build.sh install  -> ayrıca /Applications içine kopyalar
set -e
cd "$(dirname "$0")"
APP="dist/Not Defteri.app"
rm -rf dist build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/NotDefteri.iconset
cp NotDefteri.swift IconGenerator.swift build/
swiftc -O build/NotDefteri.swift -o "$APP/Contents/MacOS/NotDefteri" -framework Cocoa
swiftc build/IconGenerator.swift -o build/IconGenerator -framework Cocoa
build/IconGenerator build/icon-1024.png
for size in 16 32 128 256 512; do
	sips -z "$size" "$size" build/icon-1024.png --out "build/NotDefteri.iconset/icon_${size}x${size}.png" >/dev/null
	double=$((size * 2))
	sips -z "$double" "$double" build/icon-1024.png --out "build/NotDefteri.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns build/NotDefteri.iconset -o "$APP/Contents/Resources/NotDefteri.icns"
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP" >/dev/null
if [[ "$1" == "install" ]]; then
	osascript -e 'tell application id "com.gurayyilmaz.notdefteri" to quit' 2>/dev/null || true
	while pgrep -xq NotDefteri; do sleep 0.2; done
	rm -rf "/Applications/Not Defteri.app"
	cp -R "$APP" /Applications/
	open "/Applications/Not Defteri.app"
	echo "Yüklendi: /Applications/Not Defteri.app"
fi
echo "Hazır: $APP"
