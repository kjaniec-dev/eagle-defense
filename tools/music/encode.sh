#!/usr/bin/env bash
# Authoring only. Run after make music-check has rendered build/music/*.wav.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
encoder="$(command -v oggenc)"
expected=904677e40d0a2411ed5cedf53c9feb74d4ef68dc32540af9fce3585de5980768
test "$(sha256sum "$encoder" | cut -d' ' -f1)" = "$expected"
test "$(dpkg-query -W -f='${Version}' libvorbisenc2)" = "1.3.7-3+deb13u0+dhi0"
test "$(dpkg-query -W -f='${Version}' libvorbis0a)" = "1.3.7-3+deb13u0+dhi0"
test "$(dpkg-query -W -f='${Version}' libogg0)" = "1.3.5-3+deb13u0+dhi0"
export LC_ALL=C
mkdir -p assets/audio/music
serial=700
for composition in art/audio/music/*.lua; do
  id="${composition##*/}"
  id="${id%.lua}"
  "$encoder" -Q -q 4 -s "$serial" -o "assets/audio/music/${id}_PLACEHOLDER.ogg" "build/music/${id}.wav"
  serial=$((serial + 1))
done
