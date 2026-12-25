# Project Memory

> Concise handoff notes for future AI sessions. Last updated: 2026-12-25.
> Details live in `docs/ARCHITECTURE.md` (design & decisions), `docs/STATUS.md` (verified state & roadmap), and local ignored `source/phase1/work/PHASE1_REPORT.md` (full Phase 1 technical evidence + draft schema).

## Project at a glance

- **RePhoenix:** single-screen Godot 4 + GDScript reimplementation of Nintendo DS *Phoenix Wright: Ace Attorney* (all 5 cases incl. *Rise from the Ashes*; Case 1 is the vertical slice).
- **Targets:** Android 10+ (API 29), Windows x86_64, Linux x86_64. Stable 60 FPS target on CachyOS desktop + Redmi Note 15 5G (configs not recorded yet).
- **Core model:** mandatory in-app `.nds` import on desktop and Android → local extraction/validation under `user://` → gameplay locked until import succeeds. No emulation. Public code only (no ROMs/copyrighted assets in repo).
- **Workspace:** `/sdcard/Documents/Codes/RePhoenix`.

## Current state (2026-12-19)

- **Phase 1 analysis & desktop proofs DONE** (ROM untouched). Full evidence + reproducible scripts + draft schema live in `source/phase1/work/` (`PHASE1_REPORT.md` + `*_verification.json` + `benchmarks.json`). **Android SAF/`content://` probe is BLOCKED** (no `java`, `adb`, `sdkmanager`, `gradle`, export templates, or APK).
- **Phase 2A (Foundation) CLEANED UP & verified on desktop (headless):**
  - `project.godot` pinned to Godot **`4.7.1.stable.fedora.a13da4feb`** (`"4.7"` + `"Mobile"`), `RePhoenix`, Nearest default texture filter (`0`), `1280×720`, 10 semantic `rp_*` `InputMap` actions (keyboard + gamepad; `InputEventKey.device=16` is Godot 4.7.1's normal default).
  - Hardened `SettingsService` (atomic save + read-back check + `.bak` fallback, strict type sanitization, nested dir creation), `PresentationProfile` (strict zero-tolerance enclosure, degenerate/tiny safety), `PresentationHost` (defensive copy on `layout_updated`), `PlatformService` (window-offset safe area, feature-checked file dialog), `App` (public overlay API, modal dimmer backdrop, focus save/restore).
  - Headless test runner: `godot --headless --path . --script res://tests/run_tests.gd` (**8 passed, 0 failed**).
- **Phase 3 (Case 1 Opening Slice) UPGRADED & verified on desktop (2026-12-25):**
  - `NametagExtractor` extracts **53 EN + 53 FR** pixel-exact `48×13` speaker nametag atlases from `AGYP` `file_00.bin` (palette `0x01A807B4`, EN `0x01A87440`, FR `0x01A8CC40`, `k==4` band-wrap reuses `k==0` top border tiles). Zero hardcoded copyrighted text.
  - `SaveService` (`src/core/saves/save_service.gd`, D-13): 6 manual slots (`1..6`) + autosave (`0`) + hidden `.bak` backup, atomic temp-write/read-back/rename, canonical `payload_json` SHA-256 verification, future-schema refusal, corruption recovery preserving `.corrupt`.
  - `CasePlayer` + `CharacterStageSprite` + `AudioDirector`: displays localized DS nametag `AtlasTexture`, `personvanish` smooth fade (`mode=3/4`), `shift_background` pan, overlay `animation` sprites (`anim 60/61`), real `fademusic` volume ramp, damped `screen_shake`, `cmd30`/`bganim`/`cmd6B`/`cmd74`, and Quick Save/Load wired to `SaveService`.
  - Typed-array `SseqSynth` (`render_frames` inlined, swap-remove): `BGM002` `421.6`→`147.1 ms`/s (`6.80×` RT), `BGM023` `107.7`→`76.1 ms`/s (`13.14×` RT), `BGM024` `714.6`→`277.2 ms`/s (`3.61×` RT).
  - **Visual fidelity root causes fixed & pixel-verified (2026-12-25):**
    - `BgExtractor` now uses `AGYP` `arm9.bin` BG table `0xA95C4` (110 logical entries, 108 striped OK; `64,65` non-striped) + EN variant table `0xA869C` (18 localized pairs -> `bg_%03d_en.png`).
    - BGs with `(flags & 0x0F) == 4` (e.g. Case 1 `bg_033`, `bg_035`) are **vertical `256×384`** (6 strips × 64 px), not `512×192`. `CasePlayer` crops wide/tall BGs with a `256×192` `AtlasTexture` viewport for scrolling.
    - `CasePlayer._screen_fade` modes fixed (`1`=in from black, `2`=out to black, `3`=in from white flash, `4`=out to white).
    - Stopped routing `cmd 0x2F animation` (`60`/`61`) and `cmd 0x69 bganim` (`98, 625–627`) into character `animations.json` (which drew Mia/Maya and Case 5 fragments over the opening scene).
    - **Existing `user://` imports must re-import once** to rebuild `assets/bg/` and `definitions/backgrounds.json`.
  - Android touch fix: `App.tscn` + `PresentationHost` container layers (`OverlayLayer`, `FlowLayer`, `StageSlot`, `DialogueBar`) set to `MOUSE_FILTER_IGNORE` (previously invisible `OverlayLayer` swallowed all taps/clicks); `CasePlayer._on_tap_advance` ignores `DEVICE_ID_EMULATION` mouse events to prevent touch double-advance.
  - Arabic RTL probe: Godot `4.7.1` `TextServer` (`ICU / HarfBuzz / Graphite`) supports shaping & bidi (`FEATURE_BIDI_LAYOUT`, `FEATURE_SHAPING`); visual Arabic QA needs a licensed Arabic font (`ThemeDB.fallback_font` lacks Arabic glyphs).
  - Headless test suite: **`37 passed, 0 failed`**, zero engine errors. Full real `AGYP` v0 ROM Case 1 EN/FR opening E2E verified (`unknown_ops=[]`).
- **Android SAF / `content://` remains UNVERIFIED** (no Android toolchain/templates/device; Phase 2D-Android).
- **Still TODO in Phase 3:** Court Record/evidence UI, licensed Arabic font visual QA, real-device Android touch/audio check, and manual desktop GUI audio playthrough.

## Key confirmed decisions (do not re-litigate)

- **D-01/D-02/D-15:** Godot 4 + GDScript, native systems, pinned exact version; Win/Linux x86_64 + Android 10+; local editor/CLI/APK workflow (no hosted CI required for V1).
- **D-03/D-04/D-05:** Unified single-screen stage (16:9, 4:3, 16:10); uncropped aspect-preserving art; nearest-neighbor pixel art + integer scaling where practical; smoothing/CRT off by default; themed/ambient framing; HD packs declare their own filter metadata.
- **D-06/D-07/D-08:** EU En/Fr ROM (`AGYP`, v0) baseline, read-only, never redistributed; mandatory one-time in-app import with repair/re-import; investigate formats before finalizing parser/schema.
- **D-09/D-10:** All 5 DS cases, Case 1 slice first; preserve original story, rules, contradictions, penalties, timing, difficulty (QoL optional only).
- **D-11:** English dev default; French verified in all 37 script pairs; Arabic is a complete **post-V1** language pack (no MT, licensed fonts only); early RTL/bidi/shaping proof required; original audio default in every language.
- **D-12:** V1 mods are **visual-only** ZIPs (declarative, no scripts/audio/fonts/text); language packs are separate; layout/theme mods deferred.
- **D-13:** New save format: 6 manual slots + 1 rolling autosave + hidden previous-good backup; atomic writes, versioned migrations, corruption recovery.
- **D-14:** Android direct touch (no permanent virtual D-pad); desktop full keyboard/mouse + full gamepad navigation.
- **D-16/D-17/D-18:** Only 3 docs in `docs/`; record reference device configs before FPS claims; phase-gated authorization (each phase 2A–2D, 3–8 needs exit criteria + separate explicit approval; Android issues must not block desktop 2A–2C/2D-Desktop).

## Verified Phase 1 ROM facts (reuse, don't redo)

- **ROM:** `Phoenix Wright - Ace Attorney (Europe) (En,Fr).nds` — `67,108,864` B, SHA-256 `dd29f09fa7ea8aa1f5e40dc5498c9e2b0b42ed1f71f882ac64b454e56dc68182`, `AGYP` v0, logo/header CRCs `0xCF56`/`0x0744` match, NitroFS has 15 files (`file_00..14.bin`).
- **`file_00.bin` (51.6 MB):** flat concatenated blob (first 450 entries = `case5-badger`, `0x0..0x1bd415`). **299/299 striped BGs OK** (`0x1c1f574..0x220f788`, LZ10 strips, 4bpp/8bpp, 256/384/512×192). **286/286 char/anim pairs OK** (`0x2225888`, 11,247 tiles, 708 tables, 9,340 frames, **`10,963/10,963`** unique referenced RLE tile blocks decoded cleanly, durations `1..255` DS ticks; 595 frames use `255`).
- **`file_01.bin` (2.4 MB):** **37/37 script pairs verified** (even = French, odd = English, 0 section mismatches, 94 opcodes, 37 unnamed `cmdXX`). **Case 1 = `s00`/`s01` only** (8 unnamed `cmdXX`; `s02`/`s03` starts Case 2!). `s72`/`s73` hold system/save prompts.
- **`file_02.bin` (5.1 MB, `SDAT`):** `179/464` non-empty seqs (`49` `BGM`, `130` `SE0`), `142` banks, `138` wave archives (`1` empty), `0` streams, `369` `SWAV`s (`177` PCM8, `191` IMA-ADPCM, `1` PCM16; `169` looped). **CRITICAL: banks contain `1,627` PCM (`type 1`), `134` PSG square wave (`type 2`, `waveID 0..6` = 7 duty ratios), and `54` PSG noise (`type 3`, `waveID 0`).** Max tracks/BGM = `16`. All 10 Case 1 BGMs switch to PSG square wave (`2, 3, 4, 20` also switch to noise; `9/10` jump-loop, `BGM023` does not). `SE032`/92 & `SE031`/91 are PSG-only. `BGM008` (`64`) and `BGM017` (`126`) have OOB instrument switches. `32/49` BGMs jump-loop; **`BGM005`, `BGM031`, `SE030` use `BeginLoopSequenceEvent`/`EndLoopSequenceEvent`** (13 pairs); `0` seqs use var/random/cond/tie.
- **Original save rules:** cleared-stage save (`scenario_end_save`, 52 total) + suspend-save (`s73` sec 1 `"Save game and suspend play?"`). DS clock ~59.8261 Hz (~60 ticks/sec).

## Watch out / active traps

- **`filemap_phoenix1_eu.txt` is NOT for `AGYP`:** it's from the EU multi-lang (`it`/`de`/`es`) ROM; raw offsets don't match our `file_00.bin` (which caused the `pt_extract` size/bpp mismatch warnings).
- **Audio requires PSG + noise:** raw `SWAV` dumps alone will drop/break every Case 1 BGM and PSG SFX (`SE031`/`SE032`).
- **Godot headless tests:** `SceneTree` tests in `tests/run_tests.gd` must run in `_process()` (first frame), not `_init()`, so `tree.root.add_child()` fires `_ready()`.
- **Pre-existing `.import` files:** `source/.gdignore` blocks new imports, but old `.import` sidecars still sit in `source/phase1/work/png_probe/`.
- **Python venv:** `source/phase1/.venv` is Python `3.14.10` (`/root/Codes/RePhoenix`); run `ndspy` scripts with `PYTHONPATH=source/phase1/.venv/lib/python3.14/site-packages python3 ...`.
- **Android toolchain missing:** no `java`, `adb`, `sdkmanager`, `gradle`, export templates, or APK in workspace.
- **Extraction speed:** naive Python pixel-by-pixel RGBA took ~330 ms/BG; Godot 4.7.1 GDScript with `PackedInt32Array` RGB555 LUT + `encode_s32` runs at `4.7–6.1 ms/BG` (~55× faster) with native `save_png_to_buffer()` at `1.29 ms/BG`.
- **SaveService JSON int/float trap:** Godot parses JSON numbers as `float`, so re-stringifying parsed dicts breaks SHA-256; `SaveService` stores and hashes canonical `payload_json` string.
- **Nametag `k==4` band wrap:** every 5th nametag in each `0x800` band of `message-box-nametags.4bpp` wraps its top border tiles; `NametagExtractor` reuses `k==0`'s identical border tiles.
- **External `project.godot` overwrite trap:** an external Godot `4.8` editor rewrote `project.godot` once (dropping `[audio] buses/default_bus_layout` and changing `"4.7"`→`"4.8"`); restored to pinned `"4.7"`. Watch `git diff project.godot` before committing.

## Immediate next steps

1. Continue **Phase 3**: speaker/evidence name tables, `personvanish`/`bganim`/`swoosh` handling, typed-array `SseqSynth` optimization, Court Record/evidence UI, save/load base, and RTL/bidi proof.
2. Run manual desktop GUI check of Case 1 opening (EN/FR + live `SseqSynth` audio) and verify `origin/main` hygiene.
3. Run Android SAF / `content://` verification (Phase 2D-Android) once Android toolchain and a real device are available.
