#!/usr/bin/env bash
# Creates a self-signed code-signing certificate named "Notch Local Signing", once, in its own keychain
# (~/Library/Keychains/notch-signing.keychain-db, empty password) so your login keychain and password are untouched.
# A stable signature keeps Bluetooth and Accessibility grants across rebuilds (ad-hoc signatures change every build).
set -euo pipefail
NAME="Notch Local Signing"
KEYCHAIN="$HOME/Library/Keychains/notch-signing.keychain-db"

if [ -f "$KEYCHAIN" ] && security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
  echo "\"$NAME\" already exists."; exit 0
fi
[ -f "$KEYCHAIN" ] || security create-keychain -p "" "$KEYCHAIN"
security set-keychain-settings "$KEYCHAIN"          # never auto-lock
security unlock-keychain -p "" "$KEYCHAIN"
# Add to the search list so codesign finds it, keeping the existing ones.
EXISTING=$(security list-keychains -d user | tr -d '"')
security list-keychains -d user -s "$KEYCHAIN" $EXISTING

DIR="$(mktemp -d)"; trap 'rm -rf "$DIR"' EXIT
cat > "$DIR/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$DIR/cert.cnf" -keyout "$DIR/key.pem" -out "$DIR/cert.pem" 2>/dev/null
PASS="notch-$$"
openssl pkcs12 -export -inkey "$DIR/key.pem" -in "$DIR/cert.pem" -name "$NAME" -passout "pass:$PASS" -out "$DIR/id.p12" -legacy 2>/dev/null \
  || openssl pkcs12 -export -inkey "$DIR/key.pem" -in "$DIR/cert.pem" -name "$NAME" -passout "pass:$PASS" -out "$DIR/id.p12"
# -x: the private key cannot be exported, so nothing else can sign as this identity.
security import "$DIR/id.p12" -k "$KEYCHAIN" -P "$PASS" -x -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "" "$KEYCHAIN" >/dev/null
echo "Created \"$NAME\" in its own keychain."
