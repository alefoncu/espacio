#!/bin/zsh
set -eu
cd "${0:A:h:h}"
scratch="${TMPDIR:-/tmp}/storage-autopilot-build-v2"
signing_identity="${STORAGE_SIGNING_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development:/ {print $2; exit}')}"
if [[ -z "$signing_identity" ]]; then
    print -u2 -- "No hay identidad Apple Development disponible. Configura una identidad estable para conservar los permisos entre compilaciones."
    exit 1
fi
# Metadatos de App Intents: SwiftPM no los genera, así que se piden al compilador los valores constantes
# (-emit-const-values) y después se ejecuta appintentsmetadataprocessor, como hace Xcode.
mkdir -p "$scratch"
gather="$scratch/const-gather-protocols.json"
print -r -- '["AppIntent","EntityQuery","AppEntity","TransientEntity","AppEnum","AppShortcutProviding","AppShortcutsProvider","AnyResolverProviding","AppIntentsPackage","DynamicOptionsProvider","_IntentValueRepresentable","_AssistantIntentsProvider","_GenerativeFunctionExtractable","IntentValueQuery"]' > "$gather"
swift build --scratch-path "$scratch" -c release -Xswiftc -emit-const-values -Xswiftc -Xfrontend -Xswiftc -const-gather-protocols-file -Xswiftc -Xfrontend -Xswiftc "$gather"
products="$(swift build --scratch-path "$scratch" -c release --show-bin-path)"
artifact_root="$(mktemp -d "${TMPDIR:-/tmp}/storage-autopilot-artifacts.XXXXXX")"
app="$artifact_root/Espacio.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$products/StorageAutopilot" "$app/Contents/MacOS/StorageAutopilot"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/PrivacyInfo.xcprivacy "$app/Contents/Resources/PrivacyInfo.xcprivacy"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp Resources/Assets.car "$app/Contents/Resources/Assets.car"
# Localización: el español es el idioma de origen; el inglés se añade como en.lproj.
mkdir -p "$app/Contents/Resources/es.lproj"
ditto Resources/en.lproj "$app/Contents/Resources/en.lproj"
ditto "$products/StorageAutopilot_StorageCore.bundle" "$app/Contents/Resources/StorageAutopilot_StorageCore.bundle"
# Desktop widget: a sandboxed WidgetKit extension inside the app bundle.
widget="$app/Contents/PlugIns/StorageWidget.appex"
mkdir -p "$widget/Contents/Resources/es.lproj"
ditto Resources/en.lproj "$widget/Contents/Resources/en.lproj"
mkdir -p "$widget/Contents/MacOS"
cp "$products/StorageWidget" "$widget/Contents/MacOS/StorageWidget"
cp Resources/Widget-Info.plist "$widget/Contents/Info.plist"
# App Intents (Atajos y Spotlight). Si el procesador falla, la app se instala igualmente sin los atajos.
intents_out="$artifact_root/Metadata.appintents-build"
const_list="$artifact_root/const-values.txt"
source_list="$artifact_root/sources.txt"
empty_list="$artifact_root/empty.txt"
find "$scratch" -path "*StorageAutopilot.build*" -name "*.swiftconstvalues" > "$const_list"
ls "$PWD"/Sources/StorageAutopilot/*.swift > "$source_list"
: > "$empty_list"
if [[ -s "$const_list" ]] && xcrun appintentsmetadataprocessor --output "$intents_out" \
    --toolchain-dir "$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain" --module-name StorageAutopilot \
    --sdk-root "$(xcrun --sdk macosx --show-sdk-path)" --xcode-version "$(xcodebuild -version | awk '/Build version/ {print $3}')" \
    --platform-family macOS --deployment-target 14.0 --target-triple arm64-apple-macos14.0 \
    --source-file-list "$source_list" --swift-const-vals-list "$const_list" \
    --metadata-file-list "$empty_list" --static-metadata-file-list "$empty_list" --no-app-shortcuts-localization --force; then
    if [[ -d "$intents_out/Metadata.appintents" ]]; then ditto "$intents_out/Metadata.appintents" "$app/Contents/Resources/Metadata.appintents"; else print -u2 -- "Aviso: no se generó Metadata.appintents."; fi
else
    print -u2 -- "Aviso: no se pudieron generar los metadatos de App Intents; se instala sin Atajos."
fi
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
# Sustituir el bundle completo: ditto sobre uno existente deja archivos antiguos y rompe el sello de la firma.
rm -rf "$installed"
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
