#!/bin/bash
# sign.sh ID FILE [plain]: signs a program of ours, so that macOS knows the next build of it for the same one.
#
# The Keychain opens an entry to the build that was allowed, and to no other: neither a name in the signature nor a
# certificate made at home changes that. Only a certificate from Apple does, for then it goes by the team. The free one
# will do: Xcode > Settings > Accounts > Manage Certificates > + > Apple Development. Once it has been used it has to be
# there: a build without it would ask for the Keychain again. `plain` signs without: for others, whom my name in the
# certificate doesn't concern, and with PLAIN=1 every build is so.
set -e
id=$1; file=$2; kept="$(dirname "$0")/out/.team"
if [ "$3" != plain ] && [ -z "$PLAIN" ]; then
  was=$(cat "$kept" 2> /dev/null || true)
  for hash in $(security find-identity -v -p codesigning | awk '/"Apple Development: /{print $2}' | sort -u); do
    team=$(security find-certificate -a -c "Apple Development: " -Z -p | awk -v h="$hash" '/^SHA-1 hash:/{on=$3==h} on&&/^-----BEGIN/{p=1} on&&p{print} /^-----END/{p=0}' |
      /usr/bin/openssl x509 -noout -subject -nameopt multiline | awk -F' = ' '/organizationalUnitName/{print $2; exit}')
    [ -n "$team" ] && { [ -z "$was" ] || [ "$was" = "$team" ]; } || continue
    codesign --force --timestamp=none --sign "$hash" --identifier "$id" \
      -r="designated => identifier \"$id\" and anchor apple generic and certificate leaf[subject.OU] = \"$team\"" "$file"
    echo "$team" > "$kept"; exit
  done
  if [ -n "$was" ]; then
    echo "The Apple Development certificate of team $was is missing or has run out, and without it macOS would ask for the Keychain again." >&2
    echo "Make a new one in Xcode > Settings > Accounts > Manage Certificates, or build with PLAIN=1." >&2; exit 1
  fi
fi
codesign --force --sign - --identifier "$id" -r="designated => identifier \"$id\"" "$file"
