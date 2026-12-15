#!/bin/bash
# Buduje wszystkie skrypty: uruchamia kazdy src/**/build.sh,
# ktory generuje gotowy plik w folderze odpowiadajacym karcie SD Flippera.
set -eu
cd "$(dirname "$0")"
find src -name build.sh -type f | sort | while read -r b; do
  echo "== $b"
  bash "$b"
done
