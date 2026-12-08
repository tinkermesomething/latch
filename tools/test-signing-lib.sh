#!/usr/bin/env bash
# Integration test for scripts/signing-lib.sh + tools/create-signing-cert.sh.
# Uses a throwaway keychain; never touches the login keychain or /Applications.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/signing-lib.sh"

W="$(mktemp -d)"; KC="$W/test.keychain-db"; KCPW="test-$$"
cleanup() { security delete-keychain "$KC" 2>/dev/null || true; rm -rf "$W"; }
trap cleanup EXIT
fails=0
check() { # desc, expected(0/1), command...
    local desc="$1" want="$2"; shift 2
    local got=0; "$@" || got=$?
    if [[ "$got" == "$want" ]]; then echo "ok   - $desc"; else echo "FAIL - $desc (exit $got, wanted $want)"; fails=$((fails+1)); fi
}

security create-keychain -p "$KCPW" "$KC"
security set-keychain-settings "$KC"
security unlock-keychain -p "$KCPW" "$KC"

mkapp() { # path
    mkdir -p "$1/Contents/MacOS"; cp /bin/echo "$1/Contents/MacOS/latch"; codesign --remove-signature "$1/Contents/MacOS/latch" 2>/dev/null
    cat > "$1/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleExecutable</key><string>latch</string><key>CFBundleIdentifier</key><string>com.local.latch.test</string><key>CFBundlePackageType</key><string>APPL</string></dict></plist>
PL
}
APP="$W/latch.app"; MARK="$W/marker"
mkapp "$APP"
unsigned="$(signing_requirement "$APP")"
check "unsigned bundle reported as unsigned"            0 test "$unsigned" = unsigned

unset LATCH_CODESIGN_IDENTITY LATCH_CODESIGN_KEYCHAIN
sign_app "$APP" >/dev/null 2>&1
check "ad-hoc bundle reported as adhoc"                 0 test "$(signing_requirement "$APP")" = adhoc
check "ad-hoc: reset always needed"                     0 tcc_reset_needed "$APP" "$MARK"
record_signing "$APP" "$MARK"
check "ad-hoc: reset still needed after recording"      0 tcc_reset_needed "$APP" "$MARK"

# --- stable identity A, via the real cert script
outA="$(LATCH_KEYCHAIN="$KC" LATCH_KEYCHAIN_PASSWORD="$KCPW" LATCH_CERT_NAME="latch test A" "$ROOT/tools/create-signing-cert.sh")"
idA="$(sed -n 's/^LATCH_CODESIGN_IDENTITY=//p' <<<"$outA")"
check "cert script returned a 40-hex identity"          0 test "${#idA}" -eq 40
check "cert script is idempotent"                       0 bash -c "LATCH_KEYCHAIN='$KC' LATCH_CERT_NAME='latch test A' '$ROOT/tools/create-signing-cert.sh' | grep -q 'already exists'"

export LATCH_CODESIGN_IDENTITY="$idA" LATCH_CODESIGN_KEYCHAIN="$KC"
sign_app "$APP" >/dev/null 2>&1
reqA="$(signing_requirement "$APP")"
check "cert-signed bundle verifies"                     0 codesign --verify --strict "$APP"
check "requirement pins the cert, not the binary hash"  0 grep -q 'certificate leaf = H"' <<<"$reqA"
check "transition adhoc->cert: reset needed (stale marker)" 0 tcc_reset_needed "$APP" "$MARK"
record_signing "$APP" "$MARK"
check "same identity again: NO reset"                   1 tcc_reset_needed "$APP" "$MARK"

# rebuild = different binary, same identity -> requirement must not change (this is the whole point)
cp /bin/ls "$APP/Contents/MacOS/latch"; codesign --remove-signature "$APP/Contents/MacOS/latch" 2>/dev/null; sign_app "$APP" >/dev/null 2>&1
check "new binary, same identity: requirement unchanged" 0 test "$(signing_requirement "$APP")" = "$reqA"
check "new binary, same identity: NO reset"             1 tcc_reset_needed "$APP" "$MARK"

# --- different identity B -> grant must be reset
outB="$(LATCH_KEYCHAIN="$KC" LATCH_KEYCHAIN_PASSWORD="$KCPW" LATCH_CERT_NAME="latch test B" "$ROOT/tools/create-signing-cert.sh")"
export LATCH_CODESIGN_IDENTITY="$(sed -n 's/^LATCH_CODESIGN_IDENTITY=//p' <<<"$outB")"
sign_app "$APP" >/dev/null 2>&1
check "different identity: reset needed"                0 tcc_reset_needed "$APP" "$MARK"

# --- p12 export needs a password
check "p12 export refuses without password"             1 bash -c "LATCH_KEYCHAIN='$KC' LATCH_CERT_NAME='latch test C' '$ROOT/tools/create-signing-cert.sh' '$W/x.p12' 2>/dev/null"

echo; [[ $fails -eq 0 ]] && echo "all signing tests passed" || { echo "$fails FAILED"; exit 1; }
