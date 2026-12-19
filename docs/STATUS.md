# Project Status

> Last updated: 2026-12-19
> Current stage: **Phase 1 technical analysis & desktop verification COMPLETE; real-device Android SAF/`content://` feasibility probe is BLOCKED by missing Android toolchain/device.**
> Detailed evidence, commands, and draft internal schema: local ignored `source/phase1/work/PHASE1_REPORT.md`.
> **Gate:** Phase 2A has **not** started and requires separate explicit user authorization.

## 1. Overall Snapshot

| Area | Status | Notes |
|---|---|---|
| Discovery Rounds 1–2 | DONE | Confirmed decisions D-01 through D-18 recorded in `ARCHITECTURE.md`. |
| Documentation | UPDATED | Simplified `ARCHITECTURE.md`, `STATUS.md`, and `MEMORY.md` updated with verified Phase 1 evidence (2026-12-19). |
| Git repository & hygiene | PRESENT | HEAD `e91fbbc`. `.gitignore` restored (`HEAD` rules + `/android/`); ROM and `source/` ignored. Added `source/.gdignore` to stop future Godot imports of `source/`. |
| Godot project skeleton | BARE SKELETON | Default `project.godot` ("New Game Project") and `icon.svg`. No `src/`, `scenes/`, `tests/`, or gameplay/importer GDScript. |
| Engine version alignment | MISMATCH | CLI Godot is `4.7.1.stable.fedora.a13da4feb`; `project.godot` says feature `"4.8"`. |
| Phase 1 ROM/asset/script/audio proof | DONE (VERIFIED) | Header/CRCs, NitroFS, 299/299 BGs, 286/286 char/anim pairs, 37/37 Fr/En script pairs, `SDAT` + PSG/noise + `SE032` diagnosis, Case 1 scope, save/timing rules, host benchmarks, and draft schema written in `source/phase1/work/PHASE1_REPORT.md`. |
| Phase 1 Android SAF/`content://` probe | BLOCKED | No `java`, `adb`, `sdkmanager`, `gradle`, Godot export templates, or APK in this environment. Headless Godot 4.7.1 API probe passed only for API presence. |
| Reference devices (60 FPS) | DESIGNATED ONLY | CachyOS desktop and Redmi Note 15 5G designated; actual configs not recorded. |
| Automated tests, builds & FPS | NONE | No game build, test suite, or performance benchmark has been run. |

## 2. Environment & Source Facts (Verified)

- **Workspace path:** `/sdcard/Documents/Codes/RePhoenix` (older docs and `.venv/pyvenv.cfg` referenced `/root/Codes/RePhoenix`).
- **Source ROM (untouched):** `Phoenix Wright - Ace Attorney (Europe) (En,Fr).nds`
  - Size: `67,108,864` bytes (64 MiB)
  - SHA-256: `dd29f09fa7ea8aa1f5e40dc5498c9e2b0b42ed1f71f882ac64b454e56dc68182`
  - Header (re-verified 2026-12-19): title `PHOENIX WRIG`, game code `AGYP`, maker `08`, unit `0x00`, encryption `0x00`, capacity `0x09` (64 MiB), region `0x00`, version `0`, autostart `0x00`.
  - CRCs (recomputed CRC16-MODBUS): logo `0xCF56` (match), header `0x0744` (match — internal consistency only).
  - NitroFS: FNT `0x000fa000` (181 B), FAT `0x000fa200` (120 B, 15 files: `file_00.bin`–`file_14.bin`).
- **Installed tools:**
  - `/usr/sbin/godot` → `4.7.1.stable.fedora.a13da4feb`
  - `/usr/sbin/python3` → `3.15.3` (`source/phase1/.venv` uses Python `3.14.10` with `ndspy 4.2.0`)
  - `/usr/sbin/git` → `2.56.1`
  - `/data/data/com.termux/files/usr/bin/ffmpeg`
  - **Missing (checked PATH, `/usr/lib/jvm`, `/opt/android*`, `~/Android`, `~/.local/share/godot/export_templates`):** `java`, `adb`, `sdkmanager`, `gradle`, Godot export templates.
- **Current `project.godot`:** `config/name="New Game Project"`, `config/features=PackedStringArray("4.8", "Mobile")`, `renderer/rendering_method="mobile"`, `window/stretch/mode="canvas_items"`, `window/stretch/aspect="expand"`.

## 3. Completed in Phase 1 (Verified with Reproducible Scripts)

All scripts and JSON evidence live in `source/phase1/work/` (ignored by Git):

- **ROM & NitroFS verification:** confirmed header, CRC16s, SHA-256, and all 15 FAT entries (`file_00.bin` 51.6 MB gfx, `file_01.bin` 2.4 MB scripts, `file_02.bin` 5.1 MB `SDAT`, `file_03..14.bin` 100 B–75.2 KB).
- **Graphics & animations (`verify_graphics.py` → `graphics_verification.json`):**
  - `file_00.bin` confirmed as a flat concatenated blob (first 450 entries span `0x0..0x1bd415`, `case5-badger` sub-archive, 0 out-of-bounds).
  - Resolved `pt_extract/run.log` `size/bpp dont match` warnings: `filemap_phoenix1_eu.txt` is from the EU multi-language (`it`/`de`/`es`) ROM, and its raw offsets do **not** align with `AGYP` `file_00.bin`.
  - **Striped backgrounds:** **299/299 OK, 0 failures** (`273×256`, `24×512`, `2×384`; `175×4bpp`, `124×8bpp`; 5.59 MiB compressed → 11.02 MiB indexed → 60.75 MiB RGBA).
  - **Character/animation pairs (`0x2225888`):** **286/286 RLE pairs OK, 0 failures, 0 empty-table pairs** (`11,247` tiles, `708` anim tables, `9,340` frames, `148` nonzero `palmod`, **`10,963/10,963`** unique referenced RLE tile blocks decoded cleanly, durations `1..255` DS ticks; 595 frames use `255`).
- **Scripts, French completeness & original rules (`verify_scripts_and_rules.py` → `scripts_verification.json`):**
  - **37/37 script pairs verified:** even = French, odd = English, **0 section mismatches** across all 74 scripts (`94` unique opcodes, `37` unnamed `cmdXX`).
  - **Case mapping verified:** `s00`/`s01` = **Case 1** (114 sections, 1,642 EN text lines, 20 `testimony_box`, 25 `return_to_testimony`, 1 `scenario_end_save`, 19 BG IDs incl. `4095`, 8 char IDs, 8 unnamed `cmdXX`; waits differ by language: EN `1,131` / med `15`, FR `968` / med `20`). `s02`–`s11` = Case 2; `s12`–`s23` = Case 3; `s24`–`s33` = Case 4; `s34`–`s71` = Case 5; `s72`/`s73` = system/save prompts.
  - **Original save rules verified:** `s73` + `scenario_end_save` (52 total) confirm cleared-stage saves after each part + suspend-save (`"Save game and suspend play?"`).
- **Audio (`verify_audio.py` → `audio_verification.json`):**
  - `file_02.bin` (`SDAT`): `179/464` non-empty sequences (`49` `BGM`, `130` `SE0`), `142` banks, `138` wave archives (`1` empty), `0` streams, `369` `SWAV`s (`177` `PCM8`, `191` `IMA-ADPCM`, `1` `PCM16`, `169` looped; `4.56` MiB raw → `13.66` MiB PCM16).
  - **Instrument types verified across all 142 banks:** `1,726` PCM (`type 1`), **`134` PSG square wave (`type 2`)**, **`54` PSG noise (`type 3`)**.
  - **`SE032` (ID 92) diagnosed:** `WAVE_AGB_SE030` has 0 waves because `inst[18]` is `NoteType=2` (PSG square wave).
  - **Case 1 (`s01`) audio checked:** 10/10 music sequences present (`2, 3, 4, 8, 10, 11, 13, 20, 23, 24`; `255` = sentinel), **all 10 actually switch to PSG square wave** (`2, 3, 4, 20` also switch to noise; `9/10` jump-loop, `BGM023` does not). 15/15 SFX present (incl. PSG-only `SE031`/`91`). Out-of-range instrument switches observed in `BGM008` (`64`) and `BGM017` (`126`). `32/49` BGMs loop via `JumpSequenceEvent` (0 use `LoopStart`/`LoopEnd`).
- **Benchmarks & report (`verify_benchmarks.py` → `benchmarks.json`, `PHASE1_REPORT.md`):**
  - Read `file_00.bin` (49.26 MiB): `41.5 ms`, peak `49.38 MiB`
  - LZ10 decode all 299 BGs (11.02 MiB indexed): `7,419.4 ms`, peak `0.06 MiB`
  - Render 10 BGs to RGBA (Python pixel loop): `3,328.7 ms`, peak `0.83 MiB`
  - Parse all 286 char/anim pairs (708 tables, 9,340 frames): `1,414.5 ms`, peak `0.12 MiB`
  - Read 74 script bins (6.95 MiB): `142.0 ms`, peak `0.31 MiB`
  - Read `file_02.bin` (`SDAT`, 4.85 MiB): `4.6 ms`, peak `4.97 MiB`
  - Draft normalized internal schema and storage estimates documented in `source/phase1/work/PHASE1_REPORT.md` (§5–6).
- **Godot 4.7.1 API probe (`check_godot_apis.gd`, headless Linux):** `file_dialog_show=true`, `file_dialog_with_options_show=true`, `request_permissions=true`, `get_granted_permissions=true`, `TextServerManager.get_interface_count()=2`, `FEATURE_NATIVE_DIALOG_FILE=false` (expected in headless Linux).
- **Hygiene:** added `source/.gdignore` so Godot ignores `source/` on future scans.

## 4. Remaining / Deferred Items & Blockers

| Item | Status / Blocker |
|---|---|
| Android SAF / `content://` real-device feasibility probe | **BLOCKED:** no JDK, `adb`, `sdkmanager`, `gradle`, Godot export templates, or APK in this environment. Must run on a real Android 10+ device when toolchain is available. |
| Audio synth vs import-time render choice | Open design decision for Phase 2B (must support PCM + PSG square wave + PSG noise + `JumpSequenceEvent` loops). |
| Unnamed `cmdXX` opcodes & `file_03..14.bin` | Minor remaining reverse-engineering items (**8** unnamed `cmdXX` in Case 1, `37` across all 74 scripts; 12 small FAT files). |
| `AGYP` embedded-image localized UI graphics map | Needs `AGYP`-specific offset scan (cannot reuse `filemap_phoenix1_eu.txt`). |
| Godot version mismatch | `project.godot` targets `"4.8"`, while installed `/usr/sbin/godot` is `4.7.1.stable.fedora`. Reconcile and pin one version in Phase 2A. |
| Pre-existing `.import` files inside `source/phase1/work/png_probe/` | `source/.gdignore` prevents new imports; old `.import` sidecars were left untouched. |
| Python venv path mismatch | `source/phase1/.venv` uses Python `3.14.10` (`/root/Codes/RePhoenix`); shell `python3` is `3.15.3`. Works via `PYTHONPATH=source/phase1/.venv/lib/python3.14/site-packages`. |
| Phase 2A+ authorization | **Not authorized yet.** Requires explicit user approval before starting Phase 2A. |

## 5. Roadmap & Phase Gates

Approval boundary: each phase/sub-milestone requires its exit criteria met plus separate explicit user authorization. **2D-Desktop** and **2D-Android** are independent tracks—Android toolchain issues must not block 2A–2C or 2D-Desktop, though 2D-Android is required before Android claims/sign-off and V1 release.

| Phase | Scope | Exit criteria | Status |
|---|---|---|---|
| 0. Discovery | Two interview rounds, confirmed decisions | Decisions D-01..D-18 recorded | DONE |
| 1. Source analysis & proof | Reproducible Case 1 extraction proof, format report, save/timing rules, audio analysis, draft schema, benchmarks, Android SAF probe (or blocker) | Practical proof + report + schema + estimates + Android probe/blocker | DONE (desktop/analysis verified; Android probe recorded as BLOCKED) |
| 2A. Foundation | Pin Godot version, project skeleton, headless test runner, settings, input actions, presentation profile shell | Opens/runs on desktop; headless tests pass; reproducible steps documented | TODO (needs approval) |
| 2B. Content store & import | `user://` content store, manifest, source validator/parser, Case 1 extractors, staging/atomic commit, import UI, gameplay gate | Valid ROM imports/commits on desktop; invalid rejected; relaunch skips re-import; cancel leaves no partial state | TODO |
| 2C. Validation / repair / recovery | Content integrity checks, corrupt/incompatible detection, repair/re-import, interrupted-job recovery | Automated tests pass for corrupt/missing/cancelled/repair scenarios on desktop | TODO |
| 2D. Desktop / Android verification | **2D-Desktop:** end-to-end import/repair/relaunch + local export. **2D-Android:** real Android 10+ APK test of SAF/`content://`, import/repair/relaunch, storage/atomicity | Desktop clears prerequisite for Phase 3; Android required before Android claims/V1 release | TODO |
| 3. Case 1 investigation | Scenario runner, examine/talk/move/present, evidence, Court Record, localization base, save base, RTL/bidi proof | Opening investigation playable from imported content; logic/save/RTL tests pass | TODO |
| 4. Case 1 courtroom | Testimony, cross-examination, press, present, contradictions, penalties, verdict | Trial playable through verdict; key branches covered by tests | TODO |
| 5. Slice hardening | 6 manual + autosave + backup + migrations, all inputs, 16:9/16:10/4:3, visual defaults, visual mods/HD, Android device checks, `ARCHITECTURE.md` §6 perf tests | Passes platform/input/layout matrix; P1–P3 pass on CachyOS + Redmi Note 15 5G with configs recorded; 2D-Android done | TODO |
| 6. Full game (5 cases) | Remaining cases incl. *Rise from the Ashes*, full extraction, En + verified Fr, full V1 visual mod/HD support | All 5 cases completable from one user import; no release blockers | TODO |
| 7. V1 release hardening | Polish, migrations, mod/HD compatibility, Win/Linux/Android exports & signing docs, license/asset audit | Release checklist passes on all 3 platforms with recorded configs | TODO |
| 8. Arabic pack (post-V1) | Complete verified Arabic text, licensed fonts, optional supplied voice packs, full RTL/shaping QA | Validated across all cases/UI on desktop and Android; original audio default intact | TODO |

## 6. Test & Performance Results

- **Builds / exports:** none run.
- **Automated game tests:** none run.
- **Performance benchmarks (60 FPS):** none run. No 60 FPS claim is made.

| ID | Workload | Status |
|---|---|---|
| P1 | Investigation / dialogue (60s after 5s warm-up; mean ≥ 59.5, 1% low ≥ 55, stall ≤ 100 ms) | TODO |
| P2 | Courtroom testimony / effects | TODO |
| P3 | Overlays / drawers / transitions / heavy effects | TODO |
| P4 | In-app ROM import / repair (wall-clock, RAM, storage) | TODO (host Python baseline recorded in `benchmarks.json`) |
| P5 | Heaviest supported visual mod / HD pack under P1–P3 | TODO |

## 7. Next Concrete Actions

1. User reviews Phase 1 results (`source/phase1/work/PHASE1_REPORT.md` and this file) and decides whether to authorize **Phase 2A** (Foundation — desktop track does not wait on Android toolchain).
2. Before/during Phase 2A: reconcile and pin Godot version (`4.7.1` vs `4.8`).
3. Before/during Phase 2B: decide audio strategy (runtime `SSEQ`+PSG/noise synth vs import-time rendering) and benchmark `PackedByteArray` decoding in GDScript.
4. When Android toolchain/device becomes available: run the standalone SAF / `content://` feasibility probe to clear the Android blocker.
