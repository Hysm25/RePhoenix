# Project Status

> Last updated: 2026-12-25
> Current stage: **Phase 3 (Case 1 Opening Slice) — MAJOR VISUAL FIDELITY FIXES VERIFIED (ARM9 BG table `0xA95C4`/`0xA869C`, `256×384` vertical BG untiling, `screen_fade` modes corrected, bogus overlay anim calls removed; 37/37 tests + real pixel renders verified).**
> **Android SAF / `content://`:** remains **UNVERIFIED / BLOCKED** until tested on a real Android 10+ APK build & device (Phase 2D-Android).
> **Scope note:** Full investigation/courtroom/evidence/Court Record systems are **not** started yet; this slice covers Case 1 opening sections `0–1` (EN/FR).

## 1. Overall Snapshot

| Area | Status | Notes |
|---|---|---|
| Discovery Rounds 1–2 | DONE | Confirmed decisions D-01 through D-18 recorded in `ARCHITECTURE.md`. |
| Phase 1 ROM/asset/script/audio proof | DONE (WITH LIMITATIONS) | Desktop/ROM analysis verified (`source/phase1/work/PHASE1_REPORT.md`). Android SAF/`content://` probe remains **BLOCKED**. |
| Phase 2A Foundation | DONE (VERIFIED) | Pinned Godot `4.7.1`, `project.godot`, audio buses, semantic `InputMap`, hardened `SettingsService`, `PresentationProfile`/`PresentationHost`, `PlatformService`, `App.tscn`. |
| Phase 2B Content Store & ROM Import | DONE (VERIFIED ON DESKTOP) | `NdsCodec`, `RomValidator`, `ContentStore`, `BgExtractor`, `CharExtractor`, `ScriptExtractor`, `SdatExtractor`, `ContentImportService`, `ImportFlowPanel`. Verified against real `AGYP` v0 ROM (`57.43 MiB`, `16.59 s`, temp store deleted). |
| Phase 2C Recovery & Desktop Reliability | DONE (VERIFIED ON DESKTOP) | `recover_interrupted_commit()` (missing live, stale backup, corrupt live w/ valid backup, both-corrupt fail-safe), atomic `manifest.json` write, silent JSON parsing, async `start_verify()`, built-in `FileDialog` fallback for desktop without portal, recovery/issue UI notices, safe shutdown thread cancel (`NOTIFICATION_WM_CLOSE_REQUEST` + `_exit_tree`). |
| Phase 3 Case 1 Runtime Foundation | IN PROGRESS (OPENING SLICE VERIFIED) | `NametagExtractor` (53 EN + 53 FR), `SaveService` (D-13), `cmd30`/`bganim`/`cmd6B`/`cmd74` (0 unknown ops in EN/FR sec 0–1), typed-array `SseqSynth` (`BGM024` `714.6` → `277.2 ms`/s, `3.61×` RT), Android touch fix (`OverlayLayer`/`FlowLayer` `MOUSE_FILTER_IGNORE` + emulated-click guard), `personvanish`, `shift_background`, `fademusic`, `CasePlayer`. |
| Git repository & hygiene | PRESENT | `.gitignore` covers ROM, `/source/`, saves, keys, builds, `/android/`, `.obsidian/`, `.nomedia`. |
| Engine version alignment | RESOLVED | `project.godot` pinned to **`4.7.1.stable.fedora.a13da4feb`** (`"4.7"` feature). |
| Phase 2D Android SAF/`content://` | UNVERIFIED / BLOCKED | No `java`, `adb`, `sdkmanager`, `gradle`, Godot export templates, or APK in this environment. |
| Reference devices (60 FPS) | DESIGNATED ONLY | CachyOS desktop and Redmi Note 15 5G designated; actual configs not recorded. |
| Automated headless tests | PASSING (37/37) | `tests/run_tests.gd` passes cleanly on Godot `4.7.1` headless with zero engine errors and zero copyrighted fixtures. |
| Exports & 60 FPS benchmarks | NONE | Not started; no 60 FPS claim is made. |

## 2. Phase 2A Implemented Files & Decisions

- **`project.godot`:** `config/name="RePhoenix"`, features `["4.7", "Mobile"]`, `run/main_scene="res://scenes/app/App.tscn"`, `audio/buses/default_bus_layout="res://default_bus_layout.tres"`, `rendering/textures/canvas_textures/default_texture_filter=0` (Nearest per `D-05`), `1280×720` default window, and 10 semantic `rp_*` `InputMap` actions (`rp_advance`, `rp_back`, `rp_court_record`, `rp_present`, `rp_press`, `rp_prev`, `rp_next`, `rp_up`, `rp_down`, `rp_menu`) with keyboard + gamepad bindings (`D-14`).
- **`default_bus_layout.tres`:** `Master`, `Music`, `SFX`, and `Voice` buses.
- **`src/core/settings/settings_service.gd`:** versioned `ConfigFile` (`user://settings.cfg`, `SCHEMA_VERSION = 1`), parent-dir creation, staged `.tmp` write + read-back verification + atomic rename (with `.bak` fallback/restore), strict type sanitization (no silent `"false"`→`true` or `"abc"`→`0.0`), unknown-key rejection, `ERR_FILE_CORRUPT` on missing/zero `schema_version`, safe refusal of newer future schema versions, defaults honoring `D-05`/`D-10`.
- **`src/core/content/content_gate_stub.gd`:** minimal Phase 2A gate stub keeping gameplay locked (`is_content_ready() == false`) until Phase 2B replaces it with `ContentStore`.
- **`src/ui/presentation_profile.gd` & `presentation_host.gd`:** pure `RefCounted` aspect calculator (named constants; `< 1.46` → `4:3`, `< 1.69` → `16:10`, else `16:9`; `256×192` uncropped stage; `22%` desktop / `24%` mobile dialogue height; degenerate/tiny viewport safety; strict integer enclosure with zero tolerance hack) plus `PresentationHost` (`AmbientBackdrop`, `StageSlot` nearest-neighbor, `is_pixel_smoothing_enabled()`, defensive copy on `layout_updated`).
- **`src/platform/platform_service.gd`:** thin facade for OS name, mobile check, `user://` path, window-offset-aware viewport-scaled safe-area rect, feature-checked `can_pick_rom_file()`, and quit helper.
- **`scenes/app/App.tscn` & `src/app/app.gd`:** composition root matching `ARCHITECTURE.md` §3, enforcing the startup content gate, displaying active profile/stage/platform/engine info, and toggling a modal Settings overlay (`is_settings_open()`/`set_settings_open()`, click-blocking backdrop, keyboard/gamepad focus save/restore, `rp_menu` / `rp_back` / Android back request).
- **`tests/run_tests.gd` & `tests/test_foundation.gd`:** SceneTree headless runner (runs on first `_process` frame so `add_child` triggers `_ready()`, `get_recent_failures()`) with **8** unit/smoke tests.

## 3. Reproducible Local Verification Commands

```bash
# Run Phase 2A headless tests (exit 0 on pass, 1 on fail)
godot --headless --path . --script res://tests/run_tests.gd

# Verify main scene boots cleanly
godot --headless --path . --quit-after 3
```

**Latest results (2026-12-25, Godot `4.7.1.stable.fedora.a13da4feb`):**
- `tests/run_tests.gd`: **37 passed, 0 failed** (`test_foundation.gd`: 8, `test_content_store.gd`: 6, `test_extractors.gd`: 5, `test_import_pipeline.gd`: 1, `test_recovery.gd`: 8, `test_script_parser.gd`: 2, `test_scenario_runner.gd`: 4, `test_sseq_synth.gd`: 2, `test_save_service.gd`: 1). Zero engine errors; 100% synthetic fixtures.
- Main-scene boot check (`--quit-after 3`): exit code `0`, no script errors.
- Full real `AGYP` v0 ROM import + `CasePlayer` EN/FR E2E verification (read-only ROM, temp store deleted afterward):
  - Import: `668` files (`299` BGs, `286` char pairs / `708` tables / `9,340` frames, `53×2` EN/FR nametags, `74` scripts / `37` pairs, `179` seqs / `142` banks / `138` wave archives), `state=5` (`SUCCEEDED`), `23,908 ms`, `0` errors.
  - `NametagExtractor` visual check: **53/53 EN & 53/53 FR** nametags pixel-exact (verified `???`, `Phoenix`, `Alarmclock`/`Horloge`, `Mia`, `Judge`/`Juge`, `Payne`/`Boulay`, `Butz`/`Defès`, `Sahwit`/`Khavu`).
  - **Visual fidelity fixes (verified by actual rendered PNG inspection against `AGYP` v0 ROM):**
    - **BG table mapping (`src/core/import/bg_extractor.gd` + `rom_validator.gd` + `content_import_service.gd`):** replaced sequential scan indices with the authoritative `AGYP` `arm9.bin` BG table at `0xA95C4` (`110` logical entries, `108` striped decoded cleanly; `bg_id=64,65` non-striped deferred) and EN variant table at `0xA869C` (`18` localized EN/FR pairs written as `bg_%03d.png` + `bg_%03d_en.png`, e.g., `bg_011` `BONJOUR`/`WELCOME`). Previously, FR/EN duplicates shifted `bg_id=33/34` to Bluecorp instead of Case 1's actual opening scenes.
    - **Vertical `256×384` scrolling BGs:** BGs with `(flags & 0x0F) == 4` (incl. Case 1 `bg_033` Thinker statue and `bg_035` Sahwit over Cindy Stone) are now decoded as 6 strips × 64 px tall (`256×384`, zero seams/tearing) instead of `512×192`. `CasePlayer` displays wide/tall BGs via a `256×192` `AtlasTexture` viewport window with smooth `shift_background` panning.
    - **`screen_fade` mode fix (`src/ui/case_player.gd`):** corrected inverted modes to match `AGYP` `script_01.bin` (`1`=fade IN from black, `2`=fade OUT to black, `3`=flash white / fade IN, `4`=fade OUT to white) with DS-tick speed. Previously, `mode=1` faded TO solid black and `mode=3` faded TO solid white.
    - **Bogus overlay sprite fix (`src/ui/case_player.gd`):** stopped passing `cmd 0x2F animation` (`60`, `61`) and `cmd 0x69 bganim` (`98, 625/626/627`) into `CharExtractor`'s character `animations.json` (which erroneously drew Mia-in-Maya's-clothes and Case 5 sprite fragments on top of the opening scene). Verified `CharExtractor` character sprites (`anim_001` Phoenix, `anim_077` Mia, `anim_092` Judge, `anim_198` Larry, `anim_224` Sahwit) assemble pixel-accurately.
    - **Note:** existing local `user://` content stores must **re-import** the `.nds` ROM once to regenerate `assets/bg/bg_XXX.png` and `definitions/backgrounds.json` with the corrected `arm9.bin` IDs and `256×384` layout.
- Typed-array `SseqSynth` benchmark (`file_02.bin`, 32,728 Hz, host CPU — **not** Android; zero `NaN`/`Inf`, identical peaks):
  - `BGM002`: `421.59 ms` → **`147.11 ms`** / 1.0 s (`2.37×` → **`6.80×` RT**, peak `0.283`)
  - `BGM023`: `107.65 ms` → **`76.08 ms`** / 1.0 s (`9.29×` → **`13.14×` RT**, peak `0.392`)
  - `BGM024`: `714.58 ms` → **`277.15 ms`** / 1.0 s (`1.40×` → **`3.61×` RT**, peak `0.424`)
- Arabic RTL/shaping probe (Godot `4.7.1` headless):
  - `TextServer`: `ICU / HarfBuzz / Graphite (Built-in)`, `FEATURE_BIDI_LAYOUT=true`, `FEATURE_SHAPING=true`.
  - Pure Arabic, mixed Arabic/English/numbers (`"القضية رقم 1: Phoenix Wright (2026)"`), and lam-alef shaped cleanly (`shaped=true`); `Label` accepts `TEXT_DIRECTION_RTL` + `LAYOUT_DIRECTION_RTL`.
  - Only Latin `Noto Sans` is installed on this host and `ThemeDB.fallback_font` lacks Arabic glyphs; visual Arabic QA requires a licensed Arabic font in the post-V1 language pack (`D-11`).
- Android touch fix verified (headless):
  - Fixed root cause in `App.tscn` + `PresentationHost`: `OverlayLayer` (always visible) and `FlowLayer` defaulted to `MOUSE_FILTER_STOP`, swallowing all pointer/touch events to `StageSlot` and `DialogueBar`. Set container layers to `MOUSE_FILTER_IGNORE` (modal `_settings_backdrop` still blocks input when open).
  - Updated `CasePlayer._on_tap_advance` to ignore `InputEvent.DEVICE_ID_EMULATION` mouse events so a single Android touch never double-advances, set `MOUSE_FILTER_IGNORE` on non-interactive dialogue chrome, and sized contextual buttons ≥ `40 px` tall.
- Real Case 1 `ScriptParser` check (`script_00.bin` FR & `script_01.bin` EN):
  - `case1_fr`: `ok=true`, `114` sections, `2` jumplut entries, `8,839` commands, `2,149` separated text entries.
  - `case1_en`: `ok=true`, `114` sections, `2` jumplut entries, `9,009` commands, `2,179` separated text entries (inline glyph tokens `384`=`-`, `385`=`"`, `386`=`'` verified and mapped).
- Real Case 1 `ScenarioRunner` dry-run (EN sections `0–1`): completed cleanly (`FINISHED`) in `10,437` ticks, `51` dialogue pages, BGs `[33, 34, 4095, 35, 36, 37, 38, 42, 2]`, music `[23, 8, 255]`, SFX `[17, 105, 14]`; deferred opcodes recorded safely: `["bganim", "cmd30", "cmd6B", "cmd74", "personvanish"]`.
- Real Case 1 `SdatReader` + `SseqSynth` check (`file_02.bin`, 32,728 Hz, host CPU — **not** Android):
  - **12/12 sequences** loaded cleanly, non-silent, zero `NaN`/`Inf` (incl. `BGM008` OOB switch and PSG-only `SE031`/`91`, `SE032`/`92`).
  - Render times per `1.0 s` audio (`0.5 s` for SFX): `BGM023` `97.2 ms` (`10.3×` RT), `BGM002/003/004/008/010/011/013/020` `327–439 ms` (`2.3–3.1×` RT), `BGM024` `637.3 ms` (`1.57×` RT — optimize dict voices or use `FORMAT_QOA` if Android needs headroom), `SE031` `9.4 ms`, `SE032` `37.6 ms`.
- Live mid-extraction cancel check (real `AGYP` v0 ROM on worker `Thread`, temp dir deleted): reached `EXTRACTING` (`≥ 15%`), cancelled cleanly to `CANCELLED`, **`0` staging dirs left**, existing live store remained intact (`ok=true`).

**Real `AGYP` v0 ROM end-to-end verification (read-only ROM, temp store deleted afterward):**
- Validate ROM (SHA-256 + CRC16-MODBUS + FAT): `ok=true` (`402 ms`, `sha=dd29f09fa7ea8aa1…`)
- Read `file_00.bin` (`51,648,408` B): `36 ms`
- `BgExtractor`: **299/299 BGs** (`5,397 ms`)
- `CharExtractor`: **286/286 pairs**, **708 anim tables**, **9,340 frames**, **11,137 deduplicated atlas parts** (`7,391 ms`)
- `ScriptExtractor`: **74/74 scripts**, **37 FR/EN pairs**, **0 section mismatches** (`982 ms`)
- `SdatExtractor`: **179/464 sequences**, **142 banks**, **138 wave archives**, **0 streams**, **451 FAT records** (`40 ms`)
- Deep manifest SHA-256 verification (**665 files**): `ok=true`, `0` issues (`2,342 ms`)
- **Total extracted store size: `57.43 MiB`** (smaller than the 64 MiB ROM); **total cold time: `16.59 s`** in pure GDScript.

**Host Godot `4.7.1` feasibility benchmarks (synthetic, not Android):**
- BG 8bpp untile + RGB555→RGBA8 LUT (`encode_s32`): `6.08 ms/BG` (4bpp: `4.70 ms/BG`).
- BG LZ10 decode (synthetic 49 KB): `~4.0 ms/BG` (`~1.2 s` est. for 299 BGs).
- Native `Image.save_png_to_buffer()` (256×192): `1.29 ms/BG`.
- Audio 16-voice mix @ 32,728 Hz (12 PCM linear + 3 PSG square + 1 LFSR noise): `97.08 ms` / 1.0 s (**`10.3×` realtime**).
- `AudioStreamWAV` supports `FORMAT_8_BITS=0`, `FORMAT_16_BITS=1`, `FORMAT_IMA_ADPCM=2`, `FORMAT_QOA=3`.

**Refined `SDAT` findings (verified 2026-12-19):**
- `BeginLoopSequenceEvent`/`EndLoopSequenceEvent` **are** used in 3 sequences (`BGM005`, `BGM031`, `SE030`; 13 pairs total).
- `0` sequences use variable, random, conditional, or tie opcodes. Max tracks per BGM = `16`.
- PSG square `waveID` spans `0..6` (7 DS duty ratios); PSG noise uses `waveID=0` (`54` defs).
- `559` `RawDataSequenceEvent` items are trailing/unreachable padding bytes (`808140ff`, `ff0000`, etc.) or unparsed jumps (`94xxxxxx`).

## 4. Environment & Source Facts (Verified)

- **Workspace path:** `/sdcard/Documents/Codes/RePhoenix` (older Phase 1 `.venv/pyvenv.cfg` referenced `/root/Codes/RePhoenix`).
- **Source ROM (untouched):** `Phoenix Wright - Ace Attorney (Europe) (En,Fr).nds` (`67,108,864` B, SHA-256 `dd29f09fa7ea8aa1f5e40dc5498c9e2b0b42ed1f71f882ac64b454e56dc68182`, `AGYP` v0).
- **Tools:** `/usr/sbin/godot` (`4.7.1.stable.fedora.a13da4feb`), `/usr/sbin/python3` (`3.15.3`), `/usr/sbin/git` (`2.56.1`), `ffmpeg`; missing Android toolchain (`java`, `adb`, `sdkmanager`, `gradle`, Godot export templates).
- **Phase 1 evidence:** `source/phase1/work/PHASE1_REPORT.md` (299/299 BGs, 286/286 char/anim pairs, 10,963/10,963 RLE tiles decoded, 37/37 Fr/En script pairs, `SDAT` PCM + PSG square/noise + `JumpSequenceEvent` analysis, host benchmarks, draft schema).

## 5. Remaining Items & Blockers

| Item | Status / Blocker |
|---|---|
| Android SAF / `content://` real-device probe | **BLOCKED:** no JDK, `adb`, `sdkmanager`, `gradle`, export templates, or APK on this host. |
| Audio synth vs import-time render choice | **DECIDED (2026-12-19):** shared pure GDScript `SseqSynth` (realtime worker-`Thread` `AudioStreamGenerator` for BGM, cached `AudioStreamWAV` for SFX, `FORMAT_QOA` fallback). Verify CPU headroom on Redmi Note 15 5G in Phase 2D-Android/5. |
| Asset-decoding strategy | **DECIDED (2026-12-19):** `PackedByteArray` LZ10/RLE + `PackedInt32Array` RGB555 LUT + `save_png_to_buffer()`, deduplicated per-pair character atlases + `animations.json`. |
| Unnamed `cmdXX` opcodes & `file_03..14.bin` | Deferred reverse-engineering (`8` unnamed in Case 1, `37` game-wide; 12 small FAT files). |
| `AGYP` embedded-image localized UI graphics map | Needs `AGYP`-specific offset scan (cannot reuse `filemap_phoenix1_eu.txt`). |
| Phase 2B+ authorization | Phase 2A–2C complete on desktop. **Phase 2D-Android** requires Android toolchain/device. **Phase 3** requires explicit user authorization. |

## 6. Roadmap & Phase Gates

| Phase | Scope | Status |
|---|---|---|
| 0. Discovery | Decisions D-01..D-18 | DONE |
| 1. Source analysis & proof | ROM formats, extraction proof, report, schema, benchmarks; Android SAF probe | DONE (WITH LIMITATIONS — Android probe BLOCKED) |
| 2A. Foundation | Godot `4.7.1` pin, skeleton, buses, `InputMap`, settings, profiles, `App.tscn`, cleanup, headless tests | DONE (VERIFIED 8/8) |
| 2B. Content store & import | `user://` store, manifest, source validator/parser, full ROM extractors, staging/atomic commit, import UI, gate | DONE (VERIFIED 19/19 + real ROM) |
| 2C. Validation / repair / recovery | Interrupted-commit recovery, corrupt staging/backup fail-safe, atomic manifest, async verify, desktop `FileDialog` fallback, safe shutdown cancel | DONE (VERIFIED 27/27 + live cancel) |
| 2D. Desktop / Android verification | **2D-Desktop:** end-to-end desktop import/repair/export. **2D-Android:** real Android 10+ APK SAF/`content://` test | TODO |
| 3. Case 1 runtime foundation | `ScriptParser`, `CaseState`, `PresentationPort`, `ScenarioRunner`, `SdatReader`/`SseqSynth`/`AudioDirector` (typed-array fast path), `NametagExtractor` (53 EN + 53 FR), `SaveService` (D-13), `cmd30`/`bganim`/`cmd6B`/`cmd74`, Android touch fix, playable Case 1 opening (sec 0–1, EN/FR) | IN PROGRESS (37/37 tests + 0 unknown ops + `BGM024` 2.6× faster; Court Record, licensed Arabic font QA, manual GUI audio check still TODO) |
| 4. Case 1 courtroom | Testimony, cross-exam, press, present, contradictions, penalties, verdict | TODO |
| 5. Slice hardening | 6 manual + autosave + backup + migrations, inputs, layouts, visual mods/HD, `ARCHITECTURE.md` §6 perf tests | TODO |
| 6. Full game (5 cases) | All 5 cases incl. *Rise from the Ashes*, En + verified Fr, visual mods/HD | TODO |
| 7. V1 release hardening | Polish, Win/Linux/Android exports & signing docs, license/asset audit | TODO |
| 8. Arabic pack (post-V1) | Verified Arabic text, licensed fonts, optional supplied voice packs, full RTL QA | TODO |

## 7. Performance Verification Status

No 60 FPS benchmarks have been run yet (Phase 5). Workloads **P1–P5** are all `TODO` (host Python extraction baseline exists in `source/phase1/work/benchmarks.json`).

## 8. Next Concrete Actions

1. Run a manual desktop GUI smoke test of Case 1 opening (EN & FR) with live `SseqSynth` audio, nametags, `personvanish`, `shift_background`, and Quick Save/Load.
2. Continue **Phase 3** incrementally: decode remaining opening ops (`bganim`, `cmd30`, `cmd6B`, `cmd74`), optimize `SseqSynth` hot loop (typed parallel arrays instead of per-voice `Dictionary`), add Court Record / Evidence UI, and run RTL/bidi shaping proof.
3. Run real-device **Android SAF / `content://` verification** (Phase 2D-Android) once JDK/SDK/Godot export templates and an Android 10+ device are available.
4. Keep watching `git diff project.godot` before commits (external Godot `4.8` editor repeatedly rewrote `"4.7"`→`"4.8"` and dropped audio bus config).
