#!/bin/bash
# Makes the key that signs the Android app, once. Every later version must be
# signed with the same key, or phones refuse the update.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
key="$HOME/physsense-release.jks"
settings="$root/android/key.properties"
if [ -e "$key" ] || [ -e "$settings" ]; then
  echo "A signing key already exists. Nothing was changed." >&2
  exit 1
fi
keytool=$(command -v /opt/homebrew/opt/openjdk@17/bin/keytool || command -v keytool)
read -rsp "Choose a password, 8 or more letters and digits: " KEY_PASSWORD; echo
read -rsp "Type it again: " again; echo
[ "$KEY_PASSWORD" = "$again" ] || { echo "The passwords differ. Nothing was changed." >&2; exit 1; }
[[ "$KEY_PASSWORD" =~ ^[A-Za-z0-9]{8,}$ ]] || { echo "Use 8 or more letters and digits only. Nothing was changed." >&2; exit 1; }
export KEY_PASSWORD
umask 077
"$keytool" -genkeypair -keystore "$key" -alias upload -keyalg RSA -keysize 4096 \
  -validity 10000 -dname "CN=Kathras" -storepass:env KEY_PASSWORD -keypass:env KEY_PASSWORD
printf 'storeFile=%s\nstorePassword=%s\nkeyAlias=upload\nkeyPassword=%s\n' \
  "$key" "$KEY_PASSWORD" "$KEY_PASSWORD" > "$settings"
echo "Done. Keep a copy of $key and the password somewhere safe, away from this Mac."
