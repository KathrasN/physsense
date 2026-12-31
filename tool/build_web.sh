#!/bin/bash
# Builds the web version into build/web: tool/build_web.sh [/path/on/the/site/]
#
# Never uses secrets.json: anyone can read everything in a website.
set -euo pipefail
base=${1:-/}
cd "$(dirname "$0")/.."
server=$(python3 -I -c 'import json; print(json.load(open("release.json"))["STATION_SERVER"])')
rm -rf build/web
flutter build web --release --no-web-resources-cdn --base-href "$base" \
  --dart-define-from-file=release.json
sed -i.bak "s|%STATION_SERVER%|$server|" build/web/index.html
rm build/web/index.html.bak
# Unused: this website keeps no copy for offline use.
rm -f build/web/flutter_service_worker.js build/web/.last_build_id
# The same privacy page as the server's.
python3 -I tool/build_server.py
python3 -I - > build/web/privacy.html <<'PYTHON'
import json
script = open('server/worker.js', encoding='utf-8').read()
start = script.index('const PRIVACY_PAGE = ') + len('const PRIVACY_PAGE = ')
print(json.JSONDecoder().raw_decode(script, start)[0])
PYTHON
# Only for debugging.
find build/web \( -name '*.symbols' -o -name '*.map' \) -delete
if grep -rlaF -e "$HOME" build/web; then
  echo "The website contains this computer's home folder path." >&2
  exit 1
fi
if grep -rla OPENAQ_API_KEY build/web; then
  echo "The website mentions the OpenAQ key." >&2
  exit 1
fi
echo "Ready: build/web"
