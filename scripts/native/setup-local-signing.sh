#!/bin/bash
set -euo pipefail

# Creates a persistent self-signed local Code Signing certificate ("OrbitIslandLocalDev")
# in the user's login keychain so macOS Accessibility (TCC) permissions survive app rebuilds.

CERT_NAME="OrbitIslandLocalDev"
LOGIN_KC="$HOME/Library/Keychains/login.keychain-db"

trusted_identities="$(security find-identity -v -p codesigning 2>/dev/null || true)"
if printf '%s\n' "$trusted_identities" | grep -Fq "\"$CERT_NAME\""; then
    echo "Code signing identity '$CERT_NAME' already exists in login keychain and is trusted (ready)."
    exit 0
fi

all_identities="$(security find-identity -p codesigning 2>/dev/null || true)"
if printf '%s\n' "$all_identities" | grep -Fq "\"$CERT_NAME\""; then
    cert_sha1="$(printf '%s\n' "$all_identities" | awk -v name="\"$CERT_NAME\"" 'index($0, name) > 0 { for (i=1; i<=NF; i++) if (length($i) == 40 && $i ~ /^[0-9A-Fa-f]+$/) { print $i; exit } }')"
    echo "Code signing identity '$CERT_NAME' is already imported in login keychain${cert_sha1:+ (SHA-1: $cert_sha1)}, but is not yet marked trusted."
    echo ""
    echo "Optional one-time trust step: open Keychain Access -> login -> Certificates -> double-click '$CERT_NAME' -> Trust -> Code Signing -> 'Always Trust'."
    echo "Note: Even before trusting, scripts/native/build-fast.sh can sign OrbitIsland.app using its SHA-1 hash so macOS uses a stable certificate requirement instead of a changing ad-hoc cdhash."
    exit 0
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

cat > "$TMP_DIR/cert.cfg" <<'EOF'
[ req ]
default_bits       = 2048
distinguished_name = req_dn
x509_extensions    = v3_codesign
prompt             = no

[ req_dn ]
CN = OrbitIslandLocalDev
O  = OrbitIsland Local Dev

[ v3_codesign ]
keyUsage         = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
basicConstraints = critical, CA:false
EOF

openssl req -x509 -newkey rsa:2048 -nodes \
    -keyout "$TMP_DIR/key.pem" \
    -out "$TMP_DIR/cert.pem" \
    -days 3650 \
    -config "$TMP_DIR/cert.cfg" >/dev/null 2>&1

openssl pkcs12 -export \
    -inkey "$TMP_DIR/key.pem" \
    -in "$TMP_DIR/cert.pem" \
    -out "$TMP_DIR/cert.p12" \
    -passout pass:pacerlocal \
    -legacy >/dev/null 2>&1 || \
openssl pkcs12 -export \
    -inkey "$TMP_DIR/key.pem" \
    -in "$TMP_DIR/cert.pem" \
    -out "$TMP_DIR/cert.p12" \
    -passout pass:pacerlocal >/dev/null 2>&1

security import "$TMP_DIR/cert.p12" -k "$LOGIN_KC" -P pacerlocal -T /usr/bin/codesign -T /usr/bin/security

echo ""
if security find-identity -v -p codesigning 2>/dev/null | grep -Fq "\"$CERT_NAME\""; then
    echo "Imported '$CERT_NAME' into login keychain and it is trusted (ready)."
else
    cert_sha1="$( (security find-identity -p codesigning 2>/dev/null || true) | awk -v name="\"$CERT_NAME\"" 'index($0, name) > 0 { for (i=1; i<=NF; i++) if (length($i) == 40 && $i ~ /^[0-9A-Fa-f]+$/) { print $i; exit } }')"
    echo "Imported '$CERT_NAME' into login keychain${cert_sha1:+ (SHA-1: $cert_sha1)}, not yet marked trusted."
    echo "Optional one-time trust step: open Keychain Access -> login -> Certificates -> double-click '$CERT_NAME' -> Trust -> Code Signing -> 'Always Trust'."
    echo "Note: Even before trusting, scripts/native/build-fast.sh can sign OrbitIsland.app with its SHA-1 hash so macOS uses a stable certificate requirement instead of a changing ad-hoc cdhash."
fi
