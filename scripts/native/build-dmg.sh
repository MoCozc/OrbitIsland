#!/bin/bash
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/../.." && pwd)"
source_app="${1:-/Applications/OrbitIsland·环屿.app}"
output_dmg="${2:-$repo_root/dist/OrbitIsland-1.0.0-macOS.dmg}"
volume_name="${DMG_VOLUME_NAME:-OrbitIsland·环屿 1.0.0}"
app_name="${DMG_APP_NAME:-OrbitIsland·环屿.app}"
icon_src="${DMG_ICON_PATH:-$repo_root/native/Resources/Pacer.icns}"

if [ ! -d "$source_app" ]; then
    printf 'Error: Source app bundle not found: %s\n' "$source_app" >&2
    exit 1
fi

if ! codesign --verify --deep --strict "$source_app" >/dev/null 2>&1; then
    printf 'Warning: codesign verification did not pass for %s\n' "$source_app" >&2
fi

work_dir="$(mktemp -d /private/tmp/orbitisland-dmg.XXXXXX)"
staging_dir="$work_dir/staging"
mount_dir="$work_dir/mnt"
rw_dmg="$work_dir/temp-rw.dmg"
mounted=0

cleanup() {
    local exit_code=$?
    if [ "$mounted" -eq 1 ] && [ -d "$mount_dir" ]; then
        hdiutil detach "$mount_dir" -quiet 2>/dev/null || hdiutil detach "$mount_dir" -force -quiet 2>/dev/null || true
    fi
    rm -rf -- "$work_dir"
    exit "$exit_code"
}
trap cleanup EXIT INT TERM

mkdir -p "$staging_dir" "$mount_dir" "$(dirname "$output_dmg")"

printf 'Staging %s...\n' "$source_app"
ditto "$source_app" "$staging_dir/$app_name"
ln -s /Applications "$staging_dir/Applications"

has_icon=0
if [ -f "$icon_src" ]; then
    cp -X "$icon_src" "$staging_dir/.VolumeIcon.icns"
    has_icon=1
else
    printf 'Warning: Volume icon not found at %s; skipping custom volume icon.\n' "$icon_src" >&2
fi

if [ "$has_icon" -eq 1 ] && command -v SetFile >/dev/null 2>&1; then
    printf 'Creating temporary read-write disk image to apply custom volume icon...\n'
    hdiutil create \
        -volname "$volume_name" \
        -srcfolder "$staging_dir" \
        -fs HFS+ \
        -format UDRW \
        -ov \
        "$rw_dmg"

    hdiutil attach \
        -readwrite \
        -noverify \
        -noautoopen \
        -nobrowse \
        -mountpoint "$mount_dir" \
        "$rw_dmg" >/dev/null
    mounted=1

    SetFile -a C "$mount_dir"
    SetFile -a V "$mount_dir/.VolumeIcon.icns" 2>/dev/null || true
    sync

    hdiutil detach "$mount_dir" -quiet
    mounted=0

    rm -f -- "$output_dmg"
    printf 'Compressing disk image to UDZO: %s\n' "$output_dmg"
    hdiutil convert "$rw_dmg" \
        -format UDZO \
        -imagekey zlib-level=9 \
        -ov \
        -o "$output_dmg"
else
    if [ "$has_icon" -eq 1 ]; then
        printf 'Note: SetFile not available; skipping custom icon attribute.\n'
    fi
    rm -f -- "$output_dmg"
    printf 'Creating compressed UDZO disk image: %s\n' "$output_dmg"
    hdiutil create \
        -volname "$volume_name" \
        -srcfolder "$staging_dir" \
        -fs HFS+ \
        -format UDZO \
        -imagekey zlib-level=9 \
        -ov \
        "$output_dmg"
fi

printf 'Created DMG: %s\n' "$output_dmg"
