#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
#
# Notarizes dist/Headroom.app with Apple and staples the ticket to it, then
# zips it again. Run after scripts/bundle.sh signed it with a Developer ID.
#
# Uses an App Store Connect API key:
#   NOTARY_KEY        the .p8 key's contents
#   NOTARY_KEY_ID     its key ID
#   NOTARY_ISSUER_ID  the issuer ID from App Store Connect → Users and Access → Integrations

set -euo pipefail

cd "$(dirname "$0")/.."

: "${NOTARY_KEY:?set NOTARY_KEY}" "${NOTARY_KEY_ID:?set NOTARY_KEY_ID}" "${NOTARY_ISSUER_ID:?set NOTARY_ISSUER_ID}"

APP="dist/Headroom.app"
ZIP="dist/Headroom-macOS.zip"
KEY_FILE="$(mktemp -t notary).p8"
trap 'rm -f "$KEY_FILE"' EXIT
printf '%s' "$NOTARY_KEY" > "$KEY_FILE"

# Apple notarizes the zip; the ticket is then stapled to the app inside it.
ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" --key "$KEY_FILE" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID" \
    --wait --timeout 30m --output-format json | tee dist/notarization.json
status="$(plutil -extract status raw -o - dist/notarization.json)"
if [ "$status" != "Accepted" ]; then
    id="$(plutil -extract id raw -o - dist/notarization.json)"
    xcrun notarytool log "$id" --key "$KEY_FILE" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID" || true
    echo "Notarization finished with status: $status" >&2
    exit 1
fi

xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
spctl --assess --type execute --verbose=2 "$APP"

rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "Notarized and stapled $APP"
