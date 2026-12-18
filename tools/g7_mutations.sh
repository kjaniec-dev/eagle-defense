#!/usr/bin/env bash
# G7 review mutations. Each detector runs green before a deliberate
# edit in a private copy. The log retains the detector's actual failure.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOGS="${1:-$ROOT/build/g7-mutations}"
mkdir -p "$LOGS"
LOGS="$(cd "$LOGS" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
platform="$("$ROOT"/tools/platform.sh)"
export LUA_PATH="./?.lua;./?/init.lua;$ROOT/.rocks/$platform/share/lua/5.1/?.lua;$ROOT/.rocks/$platform/share/lua/5.1/?/init.lua;;"
export LUA_CPATH="$ROOT/.rocks/$platform/lib/lua/5.1/?.so;;"
BUSTED="$ROOT/.rocks/$platform/lib/luarocks/rocks-5.1/busted/2.3.0-1/bin/busted"
cd "$ROOT"
cp -R src config tools tests levels assets art docs "$work"
cd "$work"

spec() { luajit "$BUSTED" --output=plainTerminal "$@"; }
assets() { luajit tools/check_assets.lua; }
catalog() { luajit tools/validate_levels.lua; }
lock() { luajit tools/freeze_campaign.lua --check; }
sha_files() {
  luajit -e 'local f=require("tools.lib.frozen"); assert(not f.open_write("tests/fixtures/replays/stage01_g6_solo.lua"), "historical replay writable")'
}

count=0
mutation() {
  local name="$1" file="$2" from="$3" to="$4" expected="$5"
  shift 5
  "$@" >"$LOGS/$name.baseline.log" 2>&1 || { cat "$LOGS/$name.baseline.log" >&2; return 1; }
  if [[ "$1" == spec ]]; then
    grep -Eq '^[1-9][0-9]* success' "$LOGS/$name.baseline.log"
  fi
  cp "$file" "$work/original"
  FROM="$from" TO="$to" perl -0777 -pi -e '
    $n = s/\Q$ENV{FROM}\E/$ENV{TO}/g;
    die "mutation did not change $ARGV\n" unless $n and $ENV{FROM} ne $ENV{TO};
  ' "$file"
  local code=0
  "$@" >"$LOGS/$name.log" 2>&1 || code=$?
  mv "$work/original" "$file"
  if [[ "$code" -ne 1 ]] || ! grep -Eq "$expected" "$LOGS/$name.log"; then
    echo "SURVIVED $name (detector exit $code)" >&2
    cat "$LOGS/$name.log" >&2
    return 1
  fi
  echo "DETECTED $name"
  count=$((count + 1))
}

failed='[1-9][0-9]* (failure|error)'
flow=tests/app/dev_selectors_spec.lua
campaign=tests/sim/campaign_spec.lua
routes=tests/sim/campaign_battlefields_spec.lua
env=tests/render/env_spec.lua
diag=tests/sim/campaign_diag_spec.lua
arena=src/app/states/arena.lua
inventory=docs/evidence/G7/music/approved-audio.sha256

mutation golden-byte tests/fixtures/replays/stage01_g6_solo.lua 'return {' '-- changed
return {' "$failed" spec tests/sim/golden_manifest_spec.lua
mutation golden-write-guard tools/lib/frozen.lua 'if M.is_frozen(path) then' 'if false then' 'historical replay writable' sha_files
mutation frozen-stage-byte levels/01.lua 'Opening Gate' 'Opening Field' 'stage 01: file_sha256' lock
mutation candidate-stage-byte levels/08.lua 'Steel Seam' 'Steel Pass' 'stage 08: file_sha256' lock
mutation missing-lock-row tests/fixtures/campaign_v1.lock.lua '    [50] = {' '    [49] = {' 'missing stage 50' lock
mutation catalog-order src/sim/campaign.lua '    if id ~= i then' '    if false then' "$failed" spec --filter='identity = position' "$campaign"
mutation catalog-completeness src/sim/campaign.lua '  if opts and opts.complete and not' '  if false and not' "$failed" spec --filter='completeness rule' "$campaign"
mutation production-completeness tools/validate_levels.lua 'opts = { complete = true }' 'opts = { complete = false }' "$failed" spec --filter='production catalog by default' "$campaign"
mutation chapter-environment levels/08.lua 'env = "classic"' 'env = "winter"' 'belongs to chapter classic' catalog
mutation stage-id-presentation src/sim/level.lua '  h:str(arena.id(built))' '  h:str(arena.id(built)):str(built.meta.env)' "$failed" spec --filter='outside the stage identity' tests/sim/campaign_lock_spec.lua
mutation steel-seam-closed levels/08.lua 'SSSSBBSSWWSS..SSWWSSBBSSSS' 'SSSSBBSSWWSSBBSSWWSSBBSSSS' "$failed" spec --filter='shoot%-free center crossing' "$routes"
mutation pipe-gallery-closed levels/22.lua 'SSBB..SSBBSSSSSSBBSS..BBSS' 'SSBBSSSSBBSSSSSSBBSSSSBBSS' "$failed" spec --filter='stage 22 provides' "$routes"
mutation coolant-catwalk-narrow levels/26.lua 'WWWWWWWW....WW....WWWWWWWW' 'WWWWWWWWW..WWWW..WWWWWWWWW' "$failed" spec --filter='stage 26 provides' "$routes"
mutation siege-edge-narrow levels/46.lua 'SS....SSSSSSSSSSSSSS....SS' 'SS..SSSSSSSSSSSSSSSSSS..SS' "$failed" spec --filter='stage 46 provides' "$routes"
mutation no-layered-cover levels/21.lua '    "....SS....BBBBBB....SS....",
    "....SS....BBBBBB....SS....",' '    "....SS..............SS....",
    "....SS....BBBBBB....SS....",' "$failed" spec --filter='forward cover' "$routes"
mutation late-first-carrier levels/09.lua 'BBBAPPFBPBBPFBBBPFBA' 'BPBBPBFBPBBPFBABPFBA' "$failed" spec --filter='stage 09 places' "$routes"
mutation finale-over "$arena" 'self.phase = "complete"' 'self.phase = "over"' "$failed" spec --filter='completes at stage 50' "$flow"
mutation boundary-no-carry src/sim/campaign.lua 'session.carry = M.copy_carry(result.carry_out)' 'session.carry = M.fresh_carry(session.players, { lives = 3, score = 0, level = 0 })' "$failed" spec --filter='exact .* state across' "$flow"
mutation wrap src/sim/campaign.lua 'session.stages[i % #session.stages + 1]' 'session.stages[math.min(i + 1, #session.stages)]' "$failed" spec --filter='returns to stage 01' "$flow"
mutation stale-release src/render/env.lua '      atlas.release(previous)' '      -- Deliberately retain the old atlas.' "$failed" spec --filter='swaps production terrain' "$env"
mutation stale-env-label "$arena" 'env = self.env,' 'env = "classic",' "$failed" spec --filter='opens all 50 stages' "$flow"
mutation diagnostics-invariant tools/lib/campaign_diag.lua '    if #bad > 0 then' '    if false then' "$failed" spec --filter='reports an invariant violation' "$diag"
mutation diagnostics-spawner tools/lib/campaign_diag.lua '    elseif spawner_breach(w) then' '    elseif false then' "$failed" spec --filter='reports a spawner' "$diag"
mutation audio-inventory-entry "$inventory" 'assets/audio/music/' 'assets/audio/music/replaced-' 'SHA-256 differs from owner-approved audio' assets
mutation audio-provenance assets/manifest.lua 'ai_assisted = true,' 'ai_assisted = "unknown",' 'ai_assisted' assets
mutation audio-encoded-bytes assets/audio/music/theme_classic_PLACEHOLDER.ogg 'OggS' 'OggX' 'SHA-256|sha256' assets
mutation music-release src/audio/music.lua '    m.backend.stop(m.active.handle)' '    -- Deliberately retain the outgoing source.' "$failed" spec --filter='releases the outgoing theme' tests/audio/music_spec.lua

printf 'g7-mutations: %d detected\n' "$count"
