#!/bin/bash

# Keep setup safe both when invoked with bash and when sourced by envsetup.
(
    set -e
    set -o pipefail
    device_dir=device/xiaomi/miuicamera-marble
    apk_dir=vendor/xiaomi/miuicamera-marble/proprietary/system/priv-app/MiuiCamera
    output="$apk_dir/MiuiCamera.apk"
    patch_file="$device_dir/patches/0008-Wait-for-the-rear-camera-after-Google-Lens.patch"
    apktool=prebuilts/extract-tools/common/apktool/apktool.jar
    java=prebuilts/jdk/jdk21/linux-x86/bin/java
    [[ -x "$java" ]] || java=java

    # Envsetup can invoke this script again after the device tree has run it.
    stamp="$apk_dir/.MiuiCamera.lens.inputs"
    inputs=("$output".part* "$patch_file" "$device_dir/vendorsetup.sh" "$apktool")
    signature() {
        LC_ALL=C stat -Lc '%d:%i:%s:%z:%n' -- "${inputs[@]}" "$output"
    }
    if [[ -f "$output" && -f "$stamp" ]] && current=$(signature) &&
            [[ "$current" == "$(cat "$stamp")" ]]; then
        exit 0
    fi

    # Extracted blobs are split for Git. Only rebuild the primary dex when needed.
    work=$(mktemp -d "$apk_dir/.lens-build.XXXXXXXX")
    trap 'rm -rf "$work"' EXIT
    cat "$output".part* > "$work/MiuiCamera.apk"
    mkdir "$work/input"
    unzip -q "$work/MiuiCamera.apk" classes.dex -d "$work/input"
    # Future extractions apply patches/ via extract-utils before splitting the APK.
    if ! LC_ALL=C grep -aqF 'Lcom/android/camera/LensCameraHandoff;' "$work/input/classes.dex"; then
        (cd "$work/input" && zip -q -0 ../primary.apk classes.dex)
        "$java" -jar "$apktool" d -r -f "$work/primary.apk" -o "$work/decoded"
        patch -s -p1 -d "$work/decoded" < "$patch_file"
        "$java" -jar "$apktool" b "$work/decoded" -o "$work/patched.apk"
        unzip -p "$work/patched.apk" classes.dex > "$work/input/classes.dex"
        (cd "$work/input" && zip -q -0 ../MiuiCamera.apk classes.dex)
    fi
    mv -f "$work/MiuiCamera.apk" "$output"
    signature > "$work/inputs"
    mv -f "$work/inputs" "$stamp"
)
