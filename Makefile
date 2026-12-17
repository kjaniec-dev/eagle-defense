# Eagle Defense — developer and CI entry points.
# `make check` is the gate for every PR.

# Native toolchains are kept per platform (tools/platform.sh), so a macOS
# host and a Linux container can share this checkout without overwriting
# each other's binaries: .rocks/<platform>/ and .tools/<platform>/.
PLATFORM   := $(shell $(CURDIR)/tools/platform.sh)
ifeq ($(PLATFORM),)
$(error tools/platform.sh could not determine the platform key)
endif
ROCKS      := $(CURDIR)/.rocks/$(PLATFORM)
TOOLS      := $(CURDIR)/.tools/$(PLATFORM)
BUSTED     := $(ROCKS)/bin/busted
LUACHECK   := $(ROCKS)/bin/luacheck
STYLUA     := $(TOOLS)/stylua
LUAJIT     ?= luajit
LOVE       ?= love
SMOKE_TICKS ?= 120
BUILD      := $(CURDIR)/build

export LUA_PATH  := ./?.lua;./?/init.lua;$(ROCKS)/share/lua/5.1/?.lua;$(ROCKS)/share/lua/5.1/?/init.lua;;
export LUA_CPATH := $(ROCKS)/lib/lua/5.1/?.so;;

LUA_SOURCES := main.lua conf.lua src config tests tools art assets/manifest.lua

.PHONY: audio-check music-check music-probe listening-bundle campaign-diag help bootstrap toolchain require-toolchain fmt fmt-check lint test validate art-check art-build \
	art-sheets smoke render-check shader-check hidpi-sim review-captures love \
	love-dev run check evidence evidence-dev mockups busted-version luacheck-version stylua-version clean

help:
	@echo "bootstrap  install pinned toolchain for this platform (.rocks/$(PLATFORM)/, .tools/$(PLATFORM)/)"
	@echo "toolchain  print the resolved platform and toolchain paths"
	@echo "fmt        format Lua sources with StyLua"
	@echo "fmt-check  verify formatting"
	@echo "lint       luacheck + shellcheck"
	@echo "test       busted unit/scenario tests (LuaJIT)"
	@echo "validate   boundaries + presentation purity + assets + DPI + levels + campaign lock"
	@echo "audio-check  verify SFX and short music excerpts"
	@echo "music-check  regenerate full PCM and verify the soundtrack inventory"
	@echo "music-probe  verify the committed OGG inventory and runtime with LÖVE 11.5"
	@echo "listening-bundle  build the consolidated SFX and music listening archive"
	@echo "art-check  rebuild atlases from art/ in memory: decoded RGBA + quad metadata + art rules (LÖVE)"
	@echo "art-build  rebuild assets/sprites/* from art/src and art/palette.gpl (LÖVE, CPU only)"
	@echo "art-sheets review sheets and animation previews -> build/art/ (LÖVE, CPU only)"
	@echo "smoke      headless LÖVE run (Xvfb) with PNG capture"
	@echo "render-check  real-app cell-accurate terrain check over goldens + fault proofs (Xvfb on Linux)"
	@echo "shader-check  real-app R3 shader checks (GL and GLES, identity, concealment, occlusion, fallbacks)"
	@echo "hidpi-sim  SIMULATED HiDPI regression harness (integer + fit, DPI 1/1.25/1.5/2)"
	@echo "review-captures  verified canvas + window in-game captures -> REVIEW_OUT (default build/review-captures; sandbox only)"
	@echo "love       build dist/eagle-defense.love from the committed HEAD (+ .sha256, .commit)"
	@echo "love-dev   build dist/eagle-defense.love from the working tree (marked -dirty)"
	@echo "check      fmt-check lint test validate art-check audio-check smoke render-check shader-check hidpi-sim"
	@echo "campaign-diag  extended campaign diagnostics (outside check; DIAG_ARGS=...) -> build/campaign-diag/"
	@echo "evidence   FINAL review evidence package (requires a clean tree; fails closed)"
	@echo "evidence-dev  development snapshot package (dirty tree allowed, marked DEV)"
	@echo "mockups    G1 art-direction concept mockups -> docs/art/mockups (CPU only, deterministic)"

bootstrap:
	./tools/bootstrap.sh

toolchain:
	@echo "platform=$(PLATFORM)"
	@echo "rocks=$(ROCKS)"
	@echo "tools=$(TOOLS)"
	@echo "lua_path=$(LUA_PATH)"
	@echo "lua_cpath=$(LUA_CPATH)"

# Fails with a clear message instead of "No such file" when this platform
# has not been bootstrapped yet (e.g. first run in a new container).
require-toolchain:
	@for t in "$(BUSTED)" "$(LUACHECK)" "$(STYLUA)"; do \
	  if [ ! -x "$$t" ]; then \
	    echo "toolchain for $(PLATFORM) is not installed (missing $$t); run: make bootstrap" >&2; \
	    exit 1; \
	  fi; \
	done

fmt: require-toolchain
	$(STYLUA) $(LUA_SOURCES)

fmt-check: require-toolchain
	$(STYLUA) --check $(LUA_SOURCES)

lint: require-toolchain
	$(LUACHECK) $(LUA_SOURCES)
	@if command -v shellcheck >/dev/null 2>&1; then shellcheck tools/*.sh tools/lib/*.sh && echo "shellcheck: OK"; \
	else echo "shellcheck: not installed (skipped)"; fi

test: require-toolchain
	$(BUSTED) --lua=$(LUAJIT) --output=utfTerminal

validate:
	$(LUAJIT) tools/check_boundaries.lua
	$(LUAJIT) tools/check_render_purity.lua
	$(LUAJIT) tools/check_assets.lua
	$(LUAJIT) tools/check_dpi.lua
	$(LUAJIT) tools/validate_levels.lua
	$(LUAJIT) tools/freeze_campaign.lua --check

# G3 asset pipeline (G3-D1): headless, CPU-only LÖVE tool; no Xvfb needed.
art-check:
	$(LOVE) tools/build_sprites --check

art-build:
	$(LOVE) tools/build_sprites

art-sheets:
	@mkdir -p $(BUILD)/art/preview
	$(LOVE) tools/build_sprites --sheet $(BUILD)/art
	$(LOVE) tools/build_sprites --preview $(BUILD)/art/preview

audio-check:
	$(LUAJIT) tools/sfx/main.lua --check
	$(LUAJIT) tools/music/check.lua

music-check:
	@mkdir -p "$(BUILD)/music"
	$(LUAJIT) tools/music/check.lua --full "$(BUILD)/music"

music-probe:
	./tools/music_probe.sh production "$(BUILD)/music-decoded"

listening-bundle:
	./tools/music_probe.sh decode "$(BUILD)/music-decoded"
	@mkdir -p "$(BUILD)/listening"/sfx "$(BUILD)/listening"/sfx_repeat "$(BUILD)/listening"/music "$(BUILD)/listening"/cues "$(BUILD)/listening"/sequences
	$(LUAJIT) tools/sfx/listening.lua "$(BUILD)/listening" "$(BUILD)/music-decoded"
	cd "$(BUILD)/listening" && if command -v sha256sum >/dev/null 2>&1; then sha256sum -c SHA256SUMS; else shasum -a 256 -c SHA256SUMS; fi
	cd "$(BUILD)/listening" && { cut -c 67- SHA256SUMS; echo SHA256SUMS; } | zip -q -FS "$(BUILD)/g7-d-e-listening.zip" -@
	unzip -tq "$(BUILD)/g7-d-e-listening.zip"


smoke:
	./tools/smoke.sh $(SMOKE_TICKS) $(BUILD)/smoke.png

render-check:
	./tools/render_check.sh $(BUILD)/render-check

# R3 real-app shader check: GL + GLES (Linux), induced fallbacks.
shader-check:
	./tools/shader_check.sh $(BUILD)/shader-check

hidpi-sim:
	./tools/hidpi_sim.sh $(BUILD)/hidpi-sim

# Verified in-game review captures (canvas + window per arena, metadata).
# SANDBOX evidence only (Linux, Xvfb, llvmpipe). Not part of `make check`.
REVIEW_OUT ?= $(BUILD)/review-captures
review-captures:
	./tools/review_captures.sh $(REVIEW_OUT)

love:
	./tools/build_love.sh --commit
	$(LUAJIT) tools/check_love_package.lua dist/eagle-defense.love

love-dev:
	./tools/build_love.sh --worktree
	$(LUAJIT) tools/check_love_package.lua dist/eagle-defense.love

run:
	$(LOVE) .

check: fmt-check lint test validate art-check audio-check smoke render-check shader-check hidpi-sim

# The extended tier of the campaign diagnostics (G7_PLAN §6.3). Not part of
# check: run it for content and balance batches. DIAG_ARGS narrows the matrix.
campaign-diag: require-toolchain
	$(LUAJIT) tools/campaign_diag.lua $(DIAG_ARGS)

evidence:
	./tools/evidence.sh

evidence-dev:
	./tools/evidence.sh --dev

# G1 visual direction spike: concept art only (never shipped). Headless,
# CPU-only LÖVE run; output PNGs are byte-deterministic.
mockups:
	@mkdir -p docs/art/mockups
	$(LOVE) tools/mockup docs/art/mockups

busted-version: require-toolchain
	@$(BUSTED) --lua=$(LUAJIT) --version

luacheck-version: require-toolchain
	@$(LUACHECK) --version

stylua-version: require-toolchain
	@$(STYLUA) --version

clean:
	rm -rf $(BUILD) dist evidence
