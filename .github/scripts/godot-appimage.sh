#!/bin/sh
# Wraps the Godot Linux build in an AppImage: the game itself plus a menu entry and icon, so it
# looks like any other AppImage (and AppImageLauncher, Gear Lever and the like can add it to the
# app menu). The game reads its data from inside its own file, so it needs nothing else.
#   godot-appimage.sh <linux build> <version> <out.AppImage>
# Needs appimagetool on PATH, or APPIMAGETOOL set to it.
set -eu
BIN=$1 VERSION=$2 OUT=$3
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
TOOL=${APPIMAGETOOL:-appimagetool}
APPDIR=$(mktemp -d)/ReadTheRoom.AppDir
mkdir -p "$APPDIR/usr/bin" "$APPDIR/usr/share/applications" "$APPDIR/usr/share/icons/hicolor/256x256/apps"

install -m 755 "$BIN" "$APPDIR/usr/bin/read-the-room"
cat > "$APPDIR/AppRun" <<'RUN'
#!/bin/sh
HERE=$(dirname "$(readlink -f "$0")")
exec "$HERE/usr/bin/read-the-room" "$@"
RUN
chmod 755 "$APPDIR/AppRun"

cat > "$APPDIR/usr/share/applications/read-the-room.desktop" <<DESK
[Desktop Entry]
Type=Application
Name=Read The Room
Comment=A party card game for terrible people
Exec=read-the-room
Icon=read-the-room
Categories=Game;CardGame;
Terminal=false
X-AppImage-Version=$VERSION
DESK
ln -s usr/share/applications/read-the-room.desktop "$APPDIR/read-the-room.desktop"
install -m 644 "$ROOT/godot/icon.png" "$APPDIR/usr/share/icons/hicolor/256x256/apps/read-the-room.png"
ln -s usr/share/icons/hicolor/256x256/apps/read-the-room.png "$APPDIR/read-the-room.png"
ln -s read-the-room.png "$APPDIR/.DirIcon"

ARCH=x86_64 "$TOOL" --no-appstream "$APPDIR" "$OUT"
chmod 755 "$OUT"
rm -rf "$(dirname "$APPDIR")"
