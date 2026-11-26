#!/bin/bash
set -euo pipefail

PROJ="$(cd "$(dirname "$0")" && pwd)"
SRC="$PROJ/InPostLegacy"
OUT="$PROJ/build"
RAW_SDK="${RAW_SDK:-$HOME/theos/sdks/iPhoneOS10.3.sdk}"
PSDK="$PROJ/sdk/iPhoneOS10.3-device.sdk"
MINVER=6.1

if [ ! -d "$PSDK" ]; then
    echo "== preparing patched device SDK (one-time) =="
    mkdir -p "$PROJ/sdk"
    cp -a "$RAW_SDK" "$PSDK"
    find "$PSDK" -name '*.tbd' -print0 | xargs -0 perl -pi -e '
        s/\[ armv7, armv7s, arm64, i386, x86_64 \]/[ armv7, armv7s, arm64 ]/g;
        s/, i386, x86_64 \]/ ]/g; s/\[ i386, x86_64, /[ /g;
        s/, i386,/,/g; s/, x86_64,/,/g; s/, i386 \]/ ]/g; s/, x86_64 \]/ ]/g;'
fi

rm -rf "$OUT"; mkdir -p "$OUT/obj"
APP="$OUT/InPostLegacy.app"; mkdir -p "$APP"

CFLAGS=(-arch armv7 -marm -isysroot "$PSDK" -miphoneos-version-min="$MINVER"
        -fno-modules -Wall -O2)
echo "== compiling (ARM) =="
OBJS=()
for m in "$SRC"/*.m; do
    o="$OUT/obj/$(basename "${m%.m}").o"
    echo "  $(basename "$m")"
    clang "${CFLAGS[@]}" -fobjc-arc -fno-objc-exceptions -c "$m" -o "$o"
    OBJS+=("$o")
done
for c in "$SRC"/*.c "$SRC"/vendor/*.c; do
    o="$OUT/obj/$(basename "${c%.c}").o"
    echo "  $(basename "$c")"
    clang "${CFLAGS[@]}" -std=c99 -c "$c" -o "$o"
    OBJS+=("$o")
done

CLANG_RT="$(dirname "$(xcrun -f clang)")/../lib/clang"
CLANG_RT="$(find "$CLANG_RT" -name libclang_rt.ios.a | head -1)"
echo "== linking =="
ld -arch armv7 -platform_version ios "$MINVER" 10.3 -syslibroot "$PSDK" \
   -U _objc_msgSend_stret -U _objc_msgSend_fpret \
   -U _objc_msgSendSuper_stret -U _objc_msgSendSuper2_stret \
   -framework UIKit -framework Foundation -framework CoreGraphics -framework QuartzCore \
   -framework AVFoundation -framework CoreMedia -framework CoreVideo \
   -framework CoreLocation -framework MapKit -framework MessageUI \
   -lobjc -lSystem "$CLANG_RT" \
   "${OBJS[@]}" -o "$APP/InPostLegacy"

cp "$SRC/Resources/Info.plist" "$APP/Info.plist"
for res in Icon.png "Icon@2x.png" Icon-Small.png "Icon-Small@2x.png" \
           Logo.png "Logo@2x.png" "Default@2x.png" "Default-568h@2x.png" \
           TabParcels.png "TabParcels@2x.png" TabSend.png "TabSend@2x.png" \
           TabLockers.png "TabLockers@2x.png" \
           TabSettings.png "TabSettings@2x.png"; do
    [ -f "$SRC/Resources/$res" ] && cp "$SRC/Resources/$res" "$APP/$res"
done
for lp in "$SRC"/Resources/*.lproj; do
    mkdir -p "$APP/$(basename "$lp")"
    for s in "$lp"/*.strings; do
        plutil -convert binary1 -o "$APP/$(basename "$lp")/$(basename "$s")" "$s"
    done
done
cat > "$OUT/ent.plist" <<'ENT'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>get-task-allow</key><true/></dict></plist>
ENT
BUNDLE_ID=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")
ldid -I"$BUNDLE_ID" -S"$OUT/ent.plist" "$APP/InPostLegacy"

PKG=$(awk -F': *' '/^Package:/{print $2}' "$PROJ/control" | tr -d '\r')
VER=$(awk -F': *' '/^Version:/{print $2}'  "$PROJ/control" | tr -d '\r')
DEBROOT="$OUT/debroot"
rm -rf "$DEBROOT"; mkdir -p "$DEBROOT/DEBIAN" "$DEBROOT/Applications"
cp "$PROJ/control" "$DEBROOT/DEBIAN/control"
cat > "$DEBROOT/DEBIAN/postinst" <<'POST'
#!/bin/sh
chown -R root:wheel /Applications/InPostLegacy.app
chmod +x /Applications/InPostLegacy.app/InPostLegacy
su mobile -c uicache 2>/dev/null || uicache 2>/dev/null || true
exit 0
POST
chmod 0755 "$DEBROOT/DEBIAN/postinst"
cp -R "$APP" "$DEBROOT/Applications/"
DEB="$OUT/${PKG}_${VER}_iphoneos-arm.deb"
dpkg-deb -Zgzip --root-owner-group -b "$DEBROOT" "$DEB" >/dev/null

rm -rf "$OUT/Payload"; mkdir -p "$OUT/Payload"
cp -R "$APP" "$OUT/Payload/"
( cd "$OUT" && rm -f InPostLegacy.ipa && zip -qr InPostLegacy.ipa Payload && rm -rf Payload )

echo "== done =="
file "$APP/InPostLegacy"
nm -m "$APP/InPostLegacy" | grep ' _main$'
echo "APP:     $APP"
echo "DEB:     $DEB   (jailbreak: dpkg -i)"
echo "IPA:     $OUT/InPostLegacy.ipa   (sideload w/ AppSync)"
