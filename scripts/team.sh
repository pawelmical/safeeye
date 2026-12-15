#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
# Match the unique valid signing identity to a public certificate. Never export private keys.
identity=$(security find-identity -v -p codesigning | awk '/"Apple Development:/{print $2}')
if ! printf '%s\n' "$identity" | grep -Eq '^[A-Fa-f0-9]{40}$' || [ "${#identity}" -ne 40 ]; then
    echo "Select a unique Apple Development team manually in Xcode." >&2
    exit 1
fi
team=$(security find-certificate -a -c 'Apple Development' -p | (
    cert=''
    while IFS= read -r line; do
        cert="$cert$line
"
        if [ "$line" = '-----END CERTIFICATE-----' ]; then
            hash=$(printf '%s' "$cert" | openssl x509 -noout -fingerprint -sha1 | cut -d= -f2 | tr -d :)
            if [ "$hash" = "$identity" ]; then
                printf '%s' "$cert" | openssl x509 -noout -subject -nameopt multiline | awk -F' = ' '/organizationalUnitName/{print $2}'
            fi
            cert=''
        fi
    done
))
if [ "${#team}" -ne 10 ] || ! printf '%s\n' "$team" | grep -Eq '^[A-Z0-9]{10}$'; then
    echo "Could not determine a unique signing team from the certificate." >&2
    exit 1
fi
printf 'DEVELOPMENT_TEAM = %s\n' "$team" > .build/LocalTeam.xcconfig
