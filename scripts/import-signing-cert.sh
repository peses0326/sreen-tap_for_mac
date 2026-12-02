#!/bin/zsh
# Import the self-signed ScreenTap code-signing certificate into a temporary keychain.
# Usage: SIGNING_P12_BASE64=... SIGNING_P12_PASSWORD=... ./scripts/import-signing-cert.sh <keychain-path>
# A stable certificate keeps the app's designated requirement identical across releases,
# so macOS keeps Accessibility / Screen Recording approval after updates.
set -euo pipefail
keychain="${1:?keychain path required}"
: "${SIGNING_P12_BASE64:?SIGNING_P12_BASE64 is not set}"
: "${SIGNING_P12_PASSWORD:?SIGNING_P12_PASSWORD is not set}"
keychain_password=$(openssl rand -hex 16)
p12=$(mktemp -t screentap-signing).p12
trap 'rm -f "$p12"' EXIT
print -rn -- "$SIGNING_P12_BASE64" | base64 --decode > "$p12"
security create-keychain -p "$keychain_password" "$keychain"
security set-keychain-settings -lut 3600 "$keychain"
security unlock-keychain -p "$keychain_password" "$keychain"
security import "$p12" -k "$keychain" -P "$SIGNING_P12_PASSWORD" -T /usr/bin/codesign
security set-key-partition-list -S apple-tool:,apple: -s -k "$keychain_password" "$keychain" >/dev/null
# Add to the search list so codesign can find the identity by name.
security list-keychains -d user -s "$keychain" $(security list-keychains -d user | tr -d '"')
