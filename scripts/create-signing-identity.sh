#!/usr/bin/env bash
# Creates a self-signed code signing identity ("ShareMac Local Signing") in the login keychain.
#
# Signing every build with the same certificate keeps the app's identity stable, so macOS keeps
# the Screen Recording permission and the login item across rebuilds. The certificate is only
# good for this Mac. Distributing ShareMac to other people needs an Apple "Developer ID
# Application" certificate instead.
#
# Remove it later with:
#   security delete-identity -c "ShareMac Local Signing" ~/Library/Keychains/login.keychain-db
set -euo pipefail

NAME="ShareMac Local Signing"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
    echo "\"$NAME\" already exists."
    exit 0
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/cert.conf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF

# /usr/bin/openssl is LibreSSL, whose PKCS#12 output the macOS keychain can import.
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$TMP/cert.conf" \
    -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
PASS="sharemac-$RANDOM$RANDOM"
/usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$NAME" \
    -passout "pass:$PASS" -out "$TMP/identity.p12"

# -T lets codesign use the private key without asking for permission each time.
security import "$TMP/identity.p12" -k "$KEYCHAIN" -P "$PASS" -T /usr/bin/codesign >/dev/null
echo "Created \"$NAME\" in your login keychain."
