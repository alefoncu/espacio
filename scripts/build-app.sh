#!/bin/zsh
set -eu
cd "${0:A:h:h}"
scratch="${TMPDIR:-/tmp}/storage-autopilot-build-v2"
signing_identity="${STORAGE_SIGNING_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development:/ {print $2; exit}')}"
if [[ -z "$signing_identity" ]]; then
    print -u2 -- "No hay identidad Apple Development disponible. Configura una identidad estable para conservar los permisos entre compilaciones."
    exit 1
fi
swift build --scratch-path "$scratch" -c release
products="$(swift build --scratch-path "$scratch" -c release --show-bin-path)"
artifact_root="$(mktemp -d "${TMPDIR:-/tmp}/storage-autopilot-artifacts.XXXXXX")"
app="$artifact_root/Espacio.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$products/StorageAutopilot" "$app/Contents/MacOS/StorageAutopilot"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/PrivacyInfo.xcprivacy "$app/Contents/Resources/PrivacyInfo.xcprivacy"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp Resources/Assets.car "$app/Contents/Resources/Assets.car"
ditto "$products/StorageAutopilot_StorageCore.bundle" "$app/Contents/Resources/StorageAutopilot_StorageCore.bundle"
# Desktop widget: a sandboxed WidgetKit extension inside the app bundle.
widget="$app/Contents/PlugIns/StorageWidget.appex"
mkdir -p "$widget/Contents/MacOS"
cp "$products/StorageWidget" "$widget/Contents/MacOS/StorageWidget"
cp Resources/Widget-Info.plist "$widget/Contents/Info.plist"
xattr -cr "$app"
codesign --force --sign "$signing_identity" --timestamp=none --options runtime --entitlements Resources/Widget.entitlements "$widget"
codesign --force --sign "$signing_identity" --timestamp=none "$app/Contents/Resources/StorageAutopilot_StorageCore.bundle"
codesign --force --sign "$signing_identity" --timestamp=none --options runtime "$app"
codesign --verify --strict "$app"
installed="$HOME/Applications/Espacio.app"
# Actualizar la app de uso diario es parte de la entrega; no sustituirla mientras se ejecuta.
if pgrep -f "$HOME/Applications/(Espacio|Respiro|Storage Autopilot).app/Contents/MacOS/StorageAutopilot" >/dev/null; then
    print -u2 -- "Compilación lista en $app. Cierra Espacio o Respiro y vuelve a ejecutar este script para instalarla."
    exit 1
fi
mkdir -p "$HOME/Applications"
ditto "$app" "$installed"
xattr -cr "$installed"
codesign --verify --strict "$installed"
# Refresh this bundle's Launch Services registration and icon metadata after an update.
touch "$installed"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$installed"
pluginkit -a "$installed/Contents/PlugIns/StorageWidget.appex" 2>/dev/null || true
# Rebranding: retirar el bundle antiguo para que no queden dos apps en Launchpad.
for legacy in "$HOME/Applications/Respiro.app" "$HOME/Applications/Storage Autopilot.app"; do
    if [[ -d "$legacy" ]]; then
        /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$legacy" || true
        backup="$(mktemp -d "${TMPDIR:-/tmp}/espacio-previous-app.XXXXXX")"
        mv "$legacy" "$backup/"
    fi
done
print -r -- "$installed"
