#!/bin/bash
# Tern's signing certificate. macOS and Tern's own updater know a new version by it, so the same one has to sign every release.
#   ./signing.sh create          makes it, once, in a keychain of its own
#   ./signing.sh backup <file>   saves it in a file under a password you choose
#   ./signing.sh restore <file>  puts it on another Mac
#   ./signing.sh sign <app>      used by build.sh; without a certificate the app is signed for this Mac only
set -euo pipefail
umask 077
ssl=/usr/bin/openssl
kc="${TERN_KEYCHAIN:-$HOME/Library/Keychains/tern-signing.keychain-db}"
item="Tern signing keychain${TERN_KEYCHAIN:+ $TERN_KEYCHAIN}" # its password, in the login keychain
say() { echo "$*" >&2; }
password() { security find-generic-password -s "$item" -w; }
identity() { security find-identity -p codesigning "$kc" | awk '/"Tern"/ {print $2; exit}'; }
work() { tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT; }
store() { # <p12> <its password>
  local p; p=$($ssl rand -hex 24)
  security create-keychain -p "$p" "$kc"
  trap 'security delete-keychain "$kc"; rm -rf "$tmp"' EXIT # nothing half made stays behind
  security set-keychain-settings -lut 600 "$kc" # locks itself after ten minutes
  security unlock-keychain -p "$p" "$kc"
  security import "$1" -k "$kc" -P "$2" -T /usr/bin/codesign -T /usr/bin/security >/dev/null
  security set-key-partition-list -S apple-tool:,apple: -s -k "$p" "$kc" >/dev/null 2>&1
  security add-generic-password -U -a tern -s "$item" -w "$p"
  trap 'rm -rf "$tmp"' EXIT
}
fresh() { if [ -e "$kc" ]; then say "There is already a certificate in $kc. It was left as it is."; exit 1; fi; }

case "${1:-}" in
create)
  fresh; work
  printf '%s\n' '[req]' 'distinguished_name=dn' 'x509_extensions=v3' 'prompt=no' '[dn]' 'CN=Tern' '[v3]' 'basicConstraints=critical,CA:false' 'keyUsage=critical,digitalSignature' 'extendedKeyUsage=critical,codeSigning' > "$tmp/conf"
  $ssl req -x509 -newkey rsa:3072 -sha256 -days 7300 -nodes -config "$tmp/conf" -keyout "$tmp/key" -out "$tmp/crt" 2>/dev/null
  P=$($ssl rand -hex 24); export P
  $ssl pkcs12 -export -inkey "$tmp/key" -in "$tmp/crt" -name Tern -out "$tmp/id.p12" -passout env:P
  store "$tmp/id.p12" "$P"
  say "Made the certificate $(identity). Now back it up: ./signing.sh backup <file>" ;;
backup)
  out="${2:?Say where to save it}"; [ ! -e "$out" ] || { say "$out is already there."; exit 1; }
  work; security unlock-keychain -p "$(password)" "$kc"
  P=$($ssl rand -hex 24); export P
  security export -k "$kc" -t identities -f pkcs12 -P "$P" -o "$tmp/id.p12" >/dev/null
  $ssl pkcs12 -in "$tmp/id.p12" -passin env:P -nodes -out "$tmp/pem" 2>/dev/null
  say "Choose a password for the backup. Without it the file is useless."
  $ssl pkcs12 -export -in "$tmp/pem" -name Tern -out "$out"
  say "Saved $out. Keep it and its password somewhere safe, not in the project folder." ;;
restore)
  fresh; in="${2:?Say which file}"; work
  P=$($ssl rand -hex 24); export P
  say "The password of the backup:"
  $ssl pkcs12 -in "$in" -nodes -out "$tmp/pem"
  $ssl pkcs12 -export -in "$tmp/pem" -name Tern -out "$tmp/id.p12" -passout env:P
  store "$tmp/id.p12" "$P"; say "Restored the certificate $(identity)." ;;
sign)
  app="${2:?Say which app}"
  if [ ! -e "$kc" ]; then codesign --force --sign - "$app"; exit; fi
  security unlock-keychain -p "$(password)" "$kc"
  # codesign only finds keys in keychains on the search list, so it is on it just for this.
  old=(); while IFS= read -r l; do l="${l#*\"}"; old+=("${l%\"*}"); done < <(security list-keychains -d user)
  trap 'security list-keychains -d user -s "${old[@]}"; security lock-keychain "$kc"' EXIT
  security list-keychains -d user -s "${old[@]}" "$kc"
  codesign --force --timestamp=none --keychain "$kc" --sign "$(identity)" "$app" ;;
*) sed -n '2,6s/^# *//p' "$0"; exit 1 ;;
esac
