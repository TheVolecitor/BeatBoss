#!/usr/bin/env bash
set -euo pipefail

export PATH="$HOME/flutter/bin:/usr/local/flutter/bin:/opt/flutter/bin:$PATH"

ICON_SRC="assets/icon.png"
BUNDLE_DIR="build/linux/x64/release/bundle"

[ -f "$ICON_SRC" ] || { echo "Error: $ICON_SRC not found."; exit 1; }

# Ensure libmpv is installed in the build environment
if ! ldconfig -p 2>/dev/null | grep -q "libmpv"; then
  sudo apt-get update && sudo apt-get install -y libmpv-dev
fi

# 1. Build Flutter Linux release
flutter config --enable-linux-desktop
flutter build linux --release

BIN_PATH=$(find "$BUNDLE_DIR" -maxdepth 1 -type f -executable | head -n 1)
[ -n "$BIN_PATH" ] || { echo "Error: No executable found in $BUNDLE_DIR"; exit 1; }
APP_NAME=$(basename "$BIN_PATH")

# 2. Prepare clean AppDir
rm -rf AppDir
mkdir -p AppDir/usr/bin/lib \
         AppDir/usr/share/applications \
         AppDir/usr/share/icons/hicolor/256x256/apps \
         AppDir/usr/share/icons/hicolor/512x512/apps

cp -r "$BUNDLE_DIR"/* AppDir/usr/bin/
mkdir -p AppDir/usr/bin/lib
cp "$ICON_SRC" AppDir/usr/bin/icon.png
cp "$ICON_SRC" "AppDir/${APP_NAME}.png"
cp "$ICON_SRC" "AppDir/usr/share/icons/hicolor/256x256/apps/${APP_NAME}.png"
cp "$ICON_SRC" "AppDir/usr/share/icons/hicolor/512x512/apps/${APP_NAME}.png"

# 3. Bundle libmpv shared libraries and non-system dependencies
find /usr/lib -name "libmpv.so*" -exec cp -L {} AppDir/usr/bin/lib/ \; 2>/dev/null || true
MPV_SO=$(find AppDir/usr/bin/lib -name "libmpv.so*" -type f | head -n 1)
[ -n "$MPV_SO" ] || { echo "Error: libmpv.so* not found after installing libmpv-dev."; exit 1; }

ldd "$MPV_SO" | awk '/=> \// {print $3}' | while read -r dep; do
  case "$dep" in
    /lib/x86_64-linux-gnu/libc.so*|/lib/x86_64-linux-gnu/libm.so*|/lib/x86_64-linux-gnu/libpthread.so*|/lib/x86_64-linux-gnu/libdl.so*|/lib/x86_64-linux-gnu/librt.so*|/lib64/ld-linux-x86_64.so*)
      ;;
    *)
      cp -L "$dep" AppDir/usr/bin/lib/ 2>/dev/null || true
      ;;
  esac
done

# 4. Create .desktop file
cat << EOD > "AppDir/${APP_NAME}.desktop"
[Desktop Entry]
Type=Application
Name=${APP_NAME}
Exec=${APP_NAME}
Icon=${APP_NAME}
Categories=Utility;
Terminal=false
EOD
cp "AppDir/${APP_NAME}.desktop" "AppDir/usr/share/applications/${APP_NAME}.desktop"

# 5. Create AppRun entrypoint with bundled lib priority
cat << EOR > AppDir/AppRun
#!/usr/bin/env bash
SELF_DIR="\$(dirname "\$(readlink -f "\$0")")"
export LD_LIBRARY_PATH="\$SELF_DIR/usr/bin/lib:\$SELF_DIR/usr/bin:\${LD_LIBRARY_PATH:-}"
exec "\$SELF_DIR/usr/bin/${APP_NAME}" "\$@"
EOR
chmod +x AppDir/AppRun

# 6. Fetch appimagetool & pack AppImage
if [ ! -f appimagetool-x86_64.AppImage ]; then
  if command -v wget >/dev/null 2>&1; then
    wget -q "https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage"
  else
    curl -fsSL -o appimagetool-x86_64.AppImage "https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage"
  fi
  chmod +x appimagetool-x86_64.AppImage
fi

rm -rf squashfs-root
./appimagetool-x86_64.AppImage --appimage-extract >/dev/null
ARCH=x86_64 ./squashfs-root/AppRun AppDir "${APP_NAME}-x86_64.AppImage"

echo "Done! Built ${APP_NAME}-x86_64.AppImage with bundled libmpv"

