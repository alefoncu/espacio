#!/bin/zsh
# Genera el icono de Respiro en claro, oscuro y (iOS) tintado.
#  - iOS: tres PNG opacos en AppIcon.appiconset (iOS 18+ elige según la apariencia).
#  - macOS: Resources/Respiro.icon -> Resources/Assets.car (claro/oscuro/tintado en macOS 26+, con material Liquid Glass) y AppIcon.icns como respaldo.
set -eu
cd "${0:A:h:h}"
gen() { swift scripts/generate-icon.swift "$@"; }

ios_set=iOS/Resources/Assets.xcassets/AppIcon.appiconset
tmp="$(mktemp -d)"
for style in light dark tinted; do
    name="AppIcon.png"; [[ $style != light ]] && name="AppIcon-$style.png"
    gen "$ios_set/$name" ios $style
    # Los iconos de App Store deben ser opacos: pasar por JPEG elimina el canal alfa.
    sips -s format jpeg -s formatOptions best "$ios_set/$name" --out "$tmp/flat.jpg" >/dev/null
    sips -s format png "$tmp/flat.jpg" --out "$ios_set/$name" >/dev/null
done
cat > "$ios_set/Contents.json" <<'JSON'
{
  "images" : [
    { "filename" : "AppIcon.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" },
    { "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ], "filename" : "AppIcon-dark.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" },
    { "appearances" : [ { "appearance" : "luminosity", "value" : "tinted" } ], "filename" : "AppIcon-tinted.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
JSON

# macOS: Resources/Respiro.icon (capas SVG con material Liquid Glass) es la fuente; ictool lo renderiza con el diseño de macOS 27.
ictool="/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool"
for pair in "Default:AppIcon-respiro" "Dark:AppIcon-respiro-dark"; do
    "$ictool" Resources/Respiro.icon --export-image --output-file "$tmp/${pair#*:}-raw.png" --platform macOS --rendition "${pair%%:*}" \
        --width 824 --height 824 --scale 1 --design-generation 27 >/dev/null
    swift scripts/pad-icon.swift "$tmp/${pair#*:}-raw.png" "Resources/Brand/${pair#*:}.png"
done
xcrun actool Resources/Respiro.icon --compile "$tmp" --app-icon Respiro --platform macosx --minimum-deployment-target 14.0 \
    --target-device mac --output-partial-info-plist "$tmp/partial.plist" >/dev/null
cp "$tmp/Assets.car" Resources/Assets.car

iconset="$tmp/AppIcon.iconset"
mkdir -p "$iconset"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" Resources/Brand/AppIcon-respiro.png --out "$iconset/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" Resources/Brand/AppIcon-respiro.png --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o Resources/AppIcon.icns
