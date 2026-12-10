#!/usr/bin/env bash
set -euo pipefail

export PATH="$HOME/flutter/bin:/usr/local/flutter/bin:/opt/flutter/bin:$PATH"

ICON_SRC="assets/icon.png"
BUNDLE_DIR="build/linux/x64/release/bundle"

[ -f "$ICON_SRC" ] || { echo "Error: $ICON_SRC not found."; exit 1; }

# Ensure libmpv and tray indicator dev libs are installed in the build environment
if ! ldconfig -p 2>/dev/null | grep -q "libmpv"; then
  sudo apt-get update && sudo apt-get install -y libmpv-dev
fi
if ! pkg-config --exists ayatana-appindicator3-0.1 2>/dev/null && ! pkg-config --exists appindicator3-0.1 2>/dev/null; then
  sudo apt-get update && sudo apt-get install -y libayatana-appindicator3-dev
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

# Helper to copy non-system shared library dependencies of a given .so
copy_non_system_deps() {
  local so_path="$1"
  [ -e "$so_path" ] || return 0
  ldd "$so_path" | awk '/=> \// {print $3}' | while read -r dep; do
    base=$(basename "$dep")
    case "$base" in
      # Never bundle libc, libstdc++, GL/EGL/Mesa, DRM, Wayland, X11, or GLib:
      # bundling build-host graphics/system libs causes EGL_BAD_DISPLAY / driver
      # mismatches on users' distros.
      libc.so*|libm.so*|libpthread.so*|libdl.so*|librt.so*|ld-linux*|libresolv.so*|\
      libstdc++.so*|libgcc_s.so*|\
      libGL.so*|libGLX.so*|libGLdispatch.so*|libOpenGL.so*|libEGL.so*|libEGL_mesa.so*|libGLESv2.so*|\
      libgbm.so*|libdrm*.so*|libvulkan.so*|\
      libwayland-*.so*|libX11*.so*|libXext.so*|libXfixes.so*|libXrender.so*|libXrandr.so*|libXi.so*|libXcursor.so*|libXdamage.so*|libXcomposite.so*|libxcb*.so*|libxkbcommon*.so*|libxshmfence.so*|\
      libglib-2.0.so*|libgobject-2.0.so*|libgio-2.0.so*|libgmodule-2.0.so*|libgthread-2.0.so*|\
      libmount.so*|libblkid.so*|libselinux.so*|libpcre2-*.so*|libpcre.so*|libffi.so*|libuuid.so*|libcap.so*|libsystemd.so*|libdbus-1.so*|\
      libfontconfig.so*|libfreetype.so*|libexpat.so*|libz.so*|libharfbuzz.so*|libpango*.so*|libcairo*.so*|libgdk*.so*|libgtk*.so*)
        ;;
      *)
        cp -L "$dep" AppDir/usr/bin/lib/ 2>/dev/null || true
        ;;
    esac
  done
}

# 3. Bundle libmpv and libayatana-appindicator3 shared libraries + non-system deps
find /usr/lib -name "libmpv.so*" -exec cp -L {} AppDir/usr/bin/lib/ \; 2>/dev/null || true
MPV_SO=$(find AppDir/usr/bin/lib -name "libmpv.so*" -type f | head -n 1 || true)
[ -n "$MPV_SO" ] || { echo "Error: libmpv.so* not found after installing libmpv-dev."; exit 1; }
copy_non_system_deps "$MPV_SO"

find /usr/lib -name "libayatana-appindicator3.so*" -exec cp -L {} AppDir/usr/bin/lib/ \; 2>/dev/null || true
for ind_so in AppDir/usr/bin/lib/libayatana-appindicator3.so*; do
  copy_non_system_deps "$ind_so"
done

# 4. Create .desktop file
cat << EOD > "AppDir/${APP_NAME}.desktop"
[Desktop Entry]
Type=Application
Name=BeatBoss
Exec=${APP_NAME}
Icon=${APP_NAME}
StartupWMClass=${APP_NAME}
Categories=AudioVideo;Audio;Music;Player;
Terminal=false
EOD
cp "AppDir/${APP_NAME}.desktop" "AppDir/usr/share/applications/${APP_NAME}.desktop"

# 5. Create AppRun entrypoint with bundled lib priority
cat << EOR > AppDir/AppRun
#!/usr/bin/env bash
SELF_DIR="\$(dirname "\$(readlink -f "\$0")")"
export APPIMAGE_ORIG_LD_LIBRARY_PATH="\${LD_LIBRARY_PATH:-}"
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
rm -rf squashfs-root

echo "Done! Built ${APP_NAME}-x86_64.AppImage with bundled libmpv and libayatana-appindicator3"