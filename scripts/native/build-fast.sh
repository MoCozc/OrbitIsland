#!/bin/bash
set -euo pipefail
task_root="$(cd "$(dirname "$0")/../.." && pwd)"
task_build="/private/tmp/orbitisland-fastbuild-$(id -u)"
task_app="${1:-$task_root/dist/OrbitIsland·环屿.app}"
task_config="${2:-release}"
mkdir -p "$task_build/native"
source "$task_root/scripts/native/swiftpm-environment.sh"
rsync -a --delete --exclude=.build --exclude=.swiftpm "$task_root/native/" "$task_build/native/"
task_flags=("${task_swift_flags[@]}" -c "$task_config")
swift build "${task_flags[@]}"
task_bin="$(swift build "${task_flags[@]}" --show-bin-path)"
rm -rf -- "$task_app"
mkdir -p "$task_app/Contents/MacOS" "$task_app/Contents/Resources" "$task_app/Contents/Frameworks"
cp -X "$task_bin/CodexPacerIsland" "$task_app/Contents/MacOS/CodexPacerIsland"
cp -X "$task_bin/PacerRelaunch" "$task_app/Contents/MacOS/PacerRelaunch"
ditto --norsrc --noextattr "$task_bin/CodexPacerIsland_PacerCore.bundle" "$task_app/Contents/Resources/CodexPacerIsland_PacerCore.bundle"
cp -X "$task_root/native/Resources/Pacer.icns" "$task_app/Contents/Resources/Pacer.icns"
cp -X "$task_root/native/Resources/Sparkle-LICENSE.txt" "$task_app/Contents/Resources/Sparkle-LICENSE.txt"
cp -X "$task_root/native/Sources/CZstd/LICENSE" "$task_app/Contents/Resources/Zstandard-LICENSE.txt"
cp -X "$task_root/native/Info.plist" "$task_app/Contents/Info.plist"
sign_identity="${PACER_SIGN_IDENTITY:-}"
sign_mode=""
if [ -n "$sign_identity" ]; then
    sign_mode="env PACER_SIGN_IDENTITY"
else
    trusted_identities="$(security find-identity -v -p codesigning 2>/dev/null || true)"
    all_identities="$(security find-identity -p codesigning 2>/dev/null || true)"
    orbit_sha1="$(printf '%s\n' "$all_identities" | awk 'index($0, "\"OrbitIslandLocalDev\"") > 0 { for (i=1; i<=NF; i++) if (length($i) == 40 && $i ~ /^[0-9A-Fa-f]+$/) { print $i; exit } }')"

    if printf '%s\n' "$trusted_identities" | grep -Fq '"OrbitIslandLocalDev"'; then
        sign_identity="OrbitIslandLocalDev"
        sign_mode="trusted OrbitIslandLocalDev"
    elif [ -n "$orbit_sha1" ]; then
        sign_identity="$orbit_sha1"
        sign_mode="OrbitIslandLocalDev SHA-1 (untrusted local cert, stable requirement)"
    elif printf '%s\n' "$trusted_identities" | grep -Fq '"CodexPacerLocalDev"'; then
        sign_identity="CodexPacerLocalDev"
        sign_mode="trusted CodexPacerLocalDev"
    else
        sign_identity="-"
        sign_mode="ad-hoc"
    fi
fi
printf 'Signing identity: %s (%s)\n' "$sign_identity" "$sign_mode"
sign_extra=()
if [ "$sign_identity" != "-" ] && [[ "$sign_identity" != Developer\ ID* ]]; then
    sign_extra+=(--timestamp=none)
fi
python3 "$task_root/scripts/native/embed-sparkle.py" "$task_build/.build/artifacts" "$task_app" "$sign_identity"
codesign --force --sign "$sign_identity" "${sign_extra[@]}" "$task_app/Contents/MacOS/PacerRelaunch"
codesign --force --sign "$sign_identity" "${sign_extra[@]}" "$task_app"
codesign --verify --deep --strict "$task_app"
printf 'App: %s\n' "$task_app"
