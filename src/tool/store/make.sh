#!/bin/bash
# Everything for the App Store page, from the app itself: photographs, screens, posters (about five minutes).
cd "$(dirname "$0")/../.."; set -e; A=$PWD/build/store_art; mkdir -p "$A/pic"
[ -f "$A/pic/845.jpg" ] || python3 tool/store/photos.py "$A/pic"
bash tool/store/screens.sh "$A/pic" "$A/shots"
python3 tool/store/posters.py
