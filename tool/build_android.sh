#!/bin/bash
# Builds the Android app for other people: tool/build_android.sh apk|appbundle
#
# Builds in a neutral folder, because the compiler writes the project's path,
# and with it the name of the Mac's user, into the app. Never uses secrets.json.
set -euo pipefail
kind=${1:-apk}
case $kind in
  apk) out=build/app/outputs/flutter-apk/app-release.apk ;;
  appbundle) out=build/app/outputs/bundle/release/app-release.aab ;;
  *) echo "Use apk or appbundle." >&2; exit 1 ;;
esac
root=$(cd "$(dirname "$0")/.." && pwd)
work=/private/tmp/physsense-release
rm -rf "$work"
trap 'rm -rf "$work"' EXIT
mkdir -m 700 "$work"
rsync -a --exclude build --exclude .dart_tool --exclude secrets.json --exclude .idea \
  --exclude ephemeral --exclude android/.gradle "$root/" "$work/"
cd "$work"
flutter pub get
# Almost no phone needs the x86 part, and it makes the download a third larger.
platforms=()
[ "$kind" = apk ] && platforms=(--target-platform android-arm,android-arm64)
flutter build "$kind" --release --dart-define-from-file=release.json ${platforms[@]+"${platforms[@]}"}
unzip -qo "$out" -d "$work/check"
if grep -rlaF -e "$HOME" "$work/check"; then
  echo "The app still contains this Mac's home folder path." >&2
  exit 1
fi
if [ -f "$root/secrets.json" ]; then
  key=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1])).get("OPENAQ_API_KEY",""))' "$root/secrets.json")
  if [ -n "$key" ] && grep -rlaF -f <(printf '%s\n' "$key") "$work/check"; then
    echo "The app contains the OpenAQ key." >&2
    exit 1
  fi
fi
mkdir -p "$root/build/release"
cp "$out" "$root/build/release/"
echo "Ready: build/release/$(basename "$out")"
