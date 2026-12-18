#!/usr/bin/env bash
# LÖVE 11.5 silent-device evidence on Linux. No window is created.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
mode="${1:?preflight, production, or decode}"
out="${2:?output directory}"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
cp tools/music_probe/*.lua "$stage/"
case "$mode" in
  preflight)
    "${LUAJIT:-luajit}" tools/music/preflight.lua "$out/signal.wav"
    oggenc -Q -q 4 -s 202 -o "$out/signal.ogg" "$out/signal.wav"
    ;;
  production|decode)
    mkdir -p "$stage/assets"
    cp -R assets/audio "$stage/assets/"
    ;;
  *) exit 2 ;;
esac
export ALSOFT_DRIVERS=null
if [[ "$(uname -s)" == Linux ]]; then
  SDL_VIDEODRIVER=x11 xvfb-run -a "${LOVE:-love}" "$stage" "$mode" "$out" "$PWD"
else
  "${LOVE:-love}" "$stage" "$mode" "$out" "$PWD"
fi
