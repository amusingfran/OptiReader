#!/bin/bash
# Compila en release y empaqueta OptiReader.app. Basta con las Command Line Tools (no hace falta Xcode).
set -euo pipefail
cd "$(dirname "$0")/.."
# Nombre visible de la app. Debe coincidir con Loc.appName (Sources/ReaderKit/Loc.swift).
APP_NAME=OptiReader
VERSION=1.0.0
BUNDLE_ID=io.github.amusingfran.optireader
# SCRATCH cambia la carpeta de compilación (make-dmg.sh usa una neutra para no publicar rutas personales).
SCRATCH="${SCRATCH:-.build}"
python3 scripts/compile_strings.py
swift build -c release --scratch-path "$SCRATCH"
BIN="$(swift build -c release --scratch-path "$SCRATCH" --show-bin-path)"
# El tutorial se regenera siempre desde su contenido (Sources/ReaderKit/TutorialContent.swift).
"$BIN/tutorialgen" Resources/Tutorial.pdf
# `build` es un enlace a `build.nosync`: si el proyecto está en iCloud, así no aparecen copias "OptiReader 2.app".
[ -e build ] || { mkdir -p build.nosync; ln -s build.nosync build; }
# La app se arma y se firma en una carpeta temporal: si el proyecto está en iCloud Drive, este añade metadatos a los
# archivos y codesign los rechaza. STAGE_DIR permite a make-dmg.sh e install.sh usar directamente esa copia limpia.
if [ -z "${STAGE_DIR:-}" ]; then STAGE_DIR="$(mktemp -d)"; trap 'rm -rf "$STAGE_DIR"' EXIT; fi
APP="$STAGE_DIR/$APP_NAME.app"; RES="$APP/Contents/Resources"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$RES" "$APP/Contents/Helpers"
cp "$BIN/ReaderApp" "$APP/Contents/MacOS/$APP_NAME"
# Ayudante de OCR: Vision vive en este proceso aparte y se cierra tras 30 s de reposo
cp "$BIN/readerocr" "$APP/Contents/Helpers/readerocr"
strip -S -x "$APP/Contents/MacOS/$APP_NAME" "$APP/Contents/Helpers/readerocr"
cp Resources/Tutorial.pdf LICENSE "$RES/"
# Libro de ayuda de Apple (en/es): lo genera helpgen desde docs/help/*.md y los atajos reales de MainMenu.swift.
"$BIN/helpgen" --out "$RES/$APP_NAME.help" --app "$APP_NAME" --id "$BUNDLE_ID.help"
# Cadenas localizadas (en/es): Loc.bundle las busca en Contents/Resources.
cp -R "$BIN/OptiReader_ReaderKit.bundle" "$RES/"
# Icono: con Xcode se compila AppIcon.icon; sin él se usan las exportaciones guardadas del mismo documento.
if xcrun --find actool >/dev/null 2>&1; then
    xcrun actool Resources/AppIcon.icon --compile "$RES" \
        --platform macosx --target-device mac --minimum-deployment-target 26.0 \
        --app-icon AppIcon --output-partial-info-plist "$(mktemp)" >/dev/null
else
    cp Resources/AppIcon.icns Resources/Assets.car "$RES/"
fi
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>$APP_NAME</string>
<key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleName</key><string>$APP_NAME</string>
<key>CFBundleDisplayName</key><string>$APP_NAME</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleHelpBookFolder</key><string>$APP_NAME.help</string>
<key>CFBundleHelpBookName</key><string>$BUNDLE_ID.help</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>es</string></array>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleIconName</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSApplicationCategoryType</key><string>public.app-category.education</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSHumanReadableCopyright</key><string>© 2026 amusingfran. MIT License.</string>
<key>CFBundleURLTypes</key><array><dict>
<key>CFBundleURLName</key><string>$BUNDLE_ID.deeplink</string>
<key>CFBundleURLSchemes</key><array><string>optireader</string><string>reader</string></array>
</dict></array>
<key>CFBundleDocumentTypes</key><array><dict>
<key>CFBundleTypeName</key><string>PDF</string>
<key>CFBundleTypeRole</key><string>Viewer</string>
<key>LSHandlerRank</key><string>Alternate</string>
<key>LSItemContentTypes</key><array><string>com.adobe.pdf</string></array>
</dict></array>
</dict></plist>
PL
# Firma ad hoc de dentro hacia fuera. Si falla, la compilación falla: una app mal sellada no se abre en otro Mac.
xattr -cr "$APP"
codesign --force --sign - "$APP/Contents/Helpers/readerocr"
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
rm -rf "build/$APP_NAME.app"; ditto --norsrc "$APP" "build/$APP_NAME.app"
# La copia de trabajo no se anuncia a Launch Services: en «Abrir con» solo debe salir la instalada (scripts/install.sh).
LSR=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LSR" -u "$PWD/build.nosync/$APP_NAME.app" >/dev/null 2>&1 || true
"$LSR" -u "$APP" >/dev/null 2>&1 || true
echo "OK: build/$APP_NAME.app"
