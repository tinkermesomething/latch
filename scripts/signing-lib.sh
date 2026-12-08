# Shared by postinstall and install.sh. Sourced, not executed.
#
# Why this exists: macOS ties the Input Monitoring grant to the app's code requirement.
# Ad-hoc signatures use the binary hash, so every build breaks the grant.
# A stable identity (self-signed cert or Developer ID) gives a requirement that survives upgrades.

# Prints "adhoc", "unsigned", or the app's designated requirement.
signing_requirement() {
    local app="$1" info dr
    info="$(codesign -dv "$app" 2>&1)" || { echo "unsigned"; return; }
    if grep -q 'Signature=adhoc' <<<"$info"; then echo "adhoc"; return; fi
    dr="$(codesign -d -r- "$app" 2>&1 | sed -n 's/^designated => //p')"
    echo "${dr:-unsigned}"
}

# Exit 0 if the TCC grant must be reset: ad-hoc/unsigned, or the requirement differs from the
# one recorded at the last install (stale entry from the old identity would fail silently).
tcc_reset_needed() {
    local app="$1" marker="$2" now
    now="$(signing_requirement "$app")"
    if [[ "$now" == "adhoc" || "$now" == "unsigned" ]]; then return 0; fi
    if [[ "$(cat "$marker" 2>/dev/null || true)" == "$now" ]]; then return 1; fi
    return 0
}

record_signing() {
    local app="$1" marker="$2"
    mkdir -p "$(dirname "$marker")"
    printf '%s\n' "$(signing_requirement "$app")" > "$marker"
}

# codesign wrapper honouring LATCH_CODESIGN_IDENTITY / LATCH_CODESIGN_KEYCHAIN (default: ad-hoc).
sign_app() {
    local app="$1" identity="${LATCH_CODESIGN_IDENTITY:--}"
    local args=(--force --sign "$identity")
    if [[ -n "${LATCH_CODESIGN_KEYCHAIN:-}" ]]; then args+=(--keychain "$LATCH_CODESIGN_KEYCHAIN"); fi
    codesign "${args[@]}" "$app"
    if [[ "$identity" == "-" ]]; then
        echo "    signed ad-hoc: Input Monitoring must be re-granted after every upgrade."
        echo "    Fix: run tools/create-signing-cert.sh once, then export LATCH_CODESIGN_IDENTITY."
    else
        echo "    signed with identity $identity"
    fi
}
