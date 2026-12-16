#!/bin/bash
# Empaqueta OptiReader.app en un DMG: la app, un acceso a /Applications y una nota en inglés y español.
# La app va con firma ad hoc, sin notarizar: la primera vez hay que permitirla en Ajustes del Sistema.
# Con un Developer ID: firmar en bundle.sh y luego `xcrun notarytool submit … --wait` y `xcrun stapler staple …`.
set -euo pipefail
cd "$(dirname "$0")/.."
STAGE="$(mktemp -d)"; trap 'rm -rf "$STAGE"' EXIT
STAGE_DIR="$STAGE" SCRATCH="${SCRATCH:-/private/tmp/optireader-release}" ./scripts/bundle.sh
APP="$STAGE/OptiReader.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
DMG="build/OptiReader-$VERSION.dmg"
ln -s /Applications "$STAGE/Applications"
cat > "$STAGE/Read me first · Léeme primero.txt" <<'TXT'
OptiReader
Fiat lux: let no equation remain in the dark.

1. Drag OptiReader onto the Applications folder.
2. Open it from Applications. macOS will say it cannot verify the app, because it is not notarized by Apple. Click Done.
3. Go to System Settings > Privacy & Security, scroll down and click "Open Anyway". You only do this once.

Needs macOS 26 or later on a Mac with Apple silicon.

----------------------------------------------------------------

OptiReader
Fiat lux: que ninguna ecuación quede en la oscuridad.

1. Arrastra OptiReader a la carpeta Applications (Aplicaciones).
2. Ábrela desde Aplicaciones. macOS dirá que no puede verificarla, porque no está notarizada por Apple. Pulsa Aceptar.
3. Ve a Ajustes del Sistema > Privacidad y seguridad, baja y pulsa «Abrir igualmente». Solo se hace una vez.

Necesita macOS 26 o posterior en un Mac con Apple silicon.

https://github.com/amusingfran/OptiReader
TXT
rm -f "$DMG"
hdiutil create -quiet -volname "OptiReader $VERSION" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
hdiutil verify -quiet "$DMG"
(cd build && shasum -a 256 "OptiReader-$VERSION.dmg" | tee "OptiReader-$VERSION.dmg.sha256")
echo "OK: $DMG ($(du -h "$DMG" | cut -f1 | tr -d ' '))"
