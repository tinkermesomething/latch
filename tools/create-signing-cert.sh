#!/usr/bin/env bash
# Creates a self-signed code-signing identity for latch in your keychain (once).
# Signing every build with it keeps the app's code requirement stable, so macOS keeps the
# Input Monitoring grant across upgrades.
#
#   tools/create-signing-cert.sh                      create in login keychain, print the identity hash
#   LATCH_P12_PASSWORD=... tools/create-signing-cert.sh out.p12
#                                                     also export a .p12 (for the CI secret)
# Env: LATCH_CERT_NAME, LATCH_KEYCHAIN, LATCH_KEYCHAIN_PASSWORD (skips the "Always Allow" prompt)
set -euo pipefail

NAME="${LATCH_CERT_NAME:-latch Local Signing}"
KEYCHAIN="${LATCH_KEYCHAIN:-$HOME/Library/Keychains/login.keychain-db}"
OUT_P12="${1:-}"
# Must be the system LibreSSL: Homebrew OpenSSL 3+/4 writes PKCS12 that macOS cannot import.
OPENSSL=/usr/bin/openssl

if [[ -n "$OUT_P12" && -z "${LATCH_P12_PASSWORD:-}" ]]; then
    echo "error: set LATCH_P12_PASSWORD to export a .p12" >&2; exit 1
fi

existing="$(security find-identity -p codesigning "$KEYCHAIN" | awk -v n="\"$NAME\"" 'index($0, n) {print $2; exit}')"
if [[ -n "$existing" && -z "$OUT_P12" ]]; then
    echo "Identity \"$NAME\" already exists."
    echo "LATCH_CODESIGN_IDENTITY=$existing"
    exit 0
fi
if [[ -n "$existing" ]]; then
    echo "error: identity \"$NAME\" already exists; export it from Keychain Access instead of creating a second one." >&2
    exit 1
fi

work="$(mktemp -d)"; chmod 700 "$work"; trap 'rm -rf "$work"' EXIT
cat > "$work/cert.cnf" <<CNF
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

"$OPENSSL" req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -keyout "$work/key.pem" -out "$work/cert.pem" -config "$work/cert.cnf" 2>/dev/null
pw="${LATCH_P12_PASSWORD:-$("$OPENSSL" rand -hex 16)}"
"$OPENSSL" pkcs12 -export -inkey "$work/key.pem" -in "$work/cert.pem" \
    -out "$work/id.p12" -name "$NAME" -passout "pass:$pw"

security import "$work/id.p12" -k "$KEYCHAIN" -P "$pw" -T /usr/bin/codesign >/dev/null
if [[ -n "${LATCH_KEYCHAIN_PASSWORD:-}" ]]; then
    security set-key-partition-list -S apple-tool:,apple:,codesign: -s \
        -k "$LATCH_KEYCHAIN_PASSWORD" -t private "$KEYCHAIN" >/dev/null
fi
[[ -n "$OUT_P12" ]] && install -m 600 "$work/id.p12" "$OUT_P12"

hash="$(security find-identity -p codesigning "$KEYCHAIN" | awk -v n="\"$NAME\"" 'index($0, n) {print $2; exit}')"
[[ -n "$hash" ]] || { echo "error: identity not found after import" >&2; exit 1; }
echo "Created \"$NAME\"."
echo "LATCH_CODESIGN_IDENTITY=$hash"
echo "Note: the first codesign run may show a keychain prompt — choose \"Always Allow\"."
