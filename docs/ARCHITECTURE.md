# RePhoenix Architecture

> Last updated: 2026-12-19
> This document describes what RePhoenix is, its confirmed requirements, how it should work, and key open technical questions.
> Labels used here: **CONFIRMED** (agreed/required or verified), **PROPOSED** (recommended design, subject to evidence), **UNRESOLVED** (needs proof before finalizing).

## 1. Overview

RePhoenix is a complete single-screen reimplementation of the Nintendo DS game *Phoenix Wright: Ace Attorney*, built with **Godot 4** and **GDScript**. It preserves the original investigation and courtroom experience while targeting **Android (10+ / API 29)**, **Windows (x86_64)**, and **Linux (x86_64)**.

- **Reimplementation, not emulation.** No ARM CPU, DS memory, or DS hardware emulation. Game data is extracted locally from a user-supplied `.nds` ROM and executed by a native Godot runtime.
- **Godot first.** Prefer built-in Godot systems (scenes, `Control` UI, `Theme`, `AnimationPlayer`/`Tween`, `AudioStreamPlayer`/buses, `InputMap`, `TranslationServer`, `TextServer`, `FileAccess`). Do not build a custom engine inside Godot.
- **Mandatory user-supplied ROM.** RePhoenix ships no copyrighted game assets or story text. Users select their own `.nds` ROM inside the app on desktop or Android. Gameplay stays locked until a valid one-time local import succeeds.
- **Full scope.** All five DS cases, including *Rise from the Ashes*. **Case 1 ("The First Turnabout")** is the initial vertical slice.

## 2. Confirmed Decisions

| ID | Decision |
|---|---|
| D-01 | Godot 4 + GDScript + native Godot systems; no custom engine. Pin one exact stable Godot 4 version for reproducible builds. |
| D-02 | Targets: Android 10+ (API 29), Windows x86_64, Linux x86_64. |
| D-03 | Unified adaptive single-screen stage (no literal DS dual-screen). Support 16:9, 4:3, and 16:10 with responsive desktop/mobile UI. |
| D-04 | Original artwork preserves aspect ratio and stays fully visible—never stretched or cropped to fill widescreen. Use themed/ambient framing or optional separate extended art. |
| D-05 | Original pixel art defaults to nearest-neighbor filtering, aspect-preserving containment, and integer scaling where practical. Smoothing/CRT filters are optional and off by default. HD packs may declare their own filtering metadata. |
| D-06 | Initial source baseline: EU En/Fr ROM (`AGYP`, v0), read-only analysis/local extraction authorized. Never modify or redistribute the ROM. Do not add other regions/revisions unless source analysis shows concrete technical necessity, documented first. |
| D-07 | Public source code only. ROMs, extracted assets, generated copyrighted content, saves, and signing material are excluded from the repository and release packages. |
| D-08 | Mandatory in-app `.nds` import on both Android and desktop with consistent UX. Validate ROM/revision, extract locally, organize into internal format, validate output, report clear errors, store locally, and gate gameplay on success. No external content-pack builder required for users. One-time import with repair/re-import support. Investigate real ROM formats before finalizing parsers/schemas; do not assume one generic extractor. |
| D-09 | Full scope is all five DS cases including *Rise from the Ashes*. Case 1 is the initial playable vertical slice. |
| D-10 | Fidelity by default: preserve original story, dialogue, mechanics, evidence/contradiction logic, penalties, progression, timing, and difficulty. Modernize presentation, input, accessibility, layouts, settings, and saving. Gameplay-affecting QoL (e.g., faster text/skip-read) must be optional and never silent. |
| D-11 | English is the initial development language. French is supported where source content is verified. Arabic is a complete **post-V1 language pack** once verified translation and licensed fonts are supplied (covering all player-facing text). RTL/bidi/shaping/Unicode/font-fallback infrastructure must be built and tested early. Original voice/audio is the default in every language; optional localized voice packs may be considered later if supplied. No machine-translated story or unlicensed fonts. |
| D-12 | V1 mods are **visual-only** (images, UI artwork, visual assets) installed from ZIP: enable/disable, priority, conflict reporting, validation, declarative only (no executable scripts or executable Godot resources). Audio, fonts, and localized text are outside V1 mod scope (language packs are a separate content layer). Layout/theme mods are deferred past V1. HD packs reuse the same logical asset IDs at higher resolution. |
| D-13 | New RePhoenix save format (no DS save import required): **6 manual slots**, **1 rolling autosave slot**, and a **hidden previous-good backup** for corruption recovery. Versioned schema, migrations, atomic writes, corruption handling. Manual saves allowed wherever original rules permit (verify exact rules from source analysis). |
| D-14 | Android: direct touch (tap dialogue to advance, tap hotspots directly, contextual buttons, no permanent virtual D-pad). Windows/Linux: full keyboard/mouse and full gamepad navigation for gameplay and menus. Shared semantic input actions and device-appropriate prompts. |
| D-15 | Target stable **60 FPS** with measurable verification (§6). Primary workflow: local Godot editor/headless tests, local exports, and real-device Android APK testing. Hosted CI is not required for V1. Keep toolchain minimal; install new dependencies only after approval and document exact versions/steps. |
| D-16 | Keep documentation limited to `docs/ARCHITECTURE.md`, `docs/STATUS.md`, and `docs/MEMORY.md`. Mark items verified only with evidence. |
| D-17 | Initial 60 FPS reference devices: **current CachyOS desktop** and **Redmi Note 15 5G**. Record actual hardware/OS/display configurations before claiming 60 FPS. |
| D-18 | Phase-gated execution: architecture approval authorizes **Phase 1 only**. Every later phase/sub-milestone (2A–2D, 3–8) requires its exit criteria met plus separate explicit user authorization. Phase 2D splits desktop and Android verification so Android toolchain issues do not block desktop work; 2D-Android is still required before Android claims/sign-off and V1 release. |

## 3. Runtime Design (PROPOSED)

Keep one persistent main scene and separate game logic, content, presentation, and platform services. Game logic must be testable headless without UI nodes.

### Scene tree

```text
App (Node, main scene)
├── Services (Node)          # settings, ContentImportService, ContentStore, SaveService, etc.
├── AudioHost (Node)         # AudioStreamPlayers and audio buses
├── PresentationHost (Control)
│   ├── StageSlot            # backgrounds, characters, visual effects
│   ├── DialogueBar          # adaptive dialogue box and contextual actions
│   ├── OverlayLayer         # Court Record, evidence details, profiles, menus
│   └── FlowLayer            # first-run import, progress, error, repair UI
└── ContentHost (Node)       # title / active case presentation views
```

- **Startup gate:** `App` loads settings and checks the local content store under `user://`. If no valid imported content exists, it opens the import flow and locks gameplay routes. Corrupt/incompatible content opens repair/re-import.
- **Minimize autoloads:** no gameplay autoloads by default. Prefer direct typed calls and signals.

### Game runtime (headless-testable `RefCounted` objects)

```text
GameSession
├── CaseState                # explicit serializable state: flags, evidence, profiles, penalties, position
├── ScenarioRunner           # executes data-driven command lists (no general-purpose scripting language)
├── InvestigationController  # examine, talk, move, present, conditional unlocks
├── CourtroomController      # testimony playback, cross-examination, press, present, contradictions, verdict
├── EvidenceService          # lookup, acquisition, presentation validation
└── PresentationPort         # semantic effects interface (implemented by UI or test double)
```

Flow: input maps to a semantic command (e.g., `advance_dialogue`, `press_statement`, `present_evidence`) → controller validates and updates `CaseState` → controller emits semantic presentation effects (`show_character`, `play_sfx`, `show_dialogue`, `await_advance`) → `PresentationPort` renders/plays and signals completion. Logic never reads screen dimensions, pixel positions, or node trees, and never parses dialogue text to evaluate contradictions.

### System boundaries

| System | Owns | Must not own |
|---|---|---|
| `App` | Startup, content-readiness gate, routing | Case rules, ROM parsing, layout math |
| `ContentImportService` | Import job state machine, staging, atomic commit, repair, error reporting | Codec details, UI rendering, gameplay |
| `RomSourceParsers` / `ResourceExtractors` | ROM identification and format-specific decoding per resource family | UI, persistence policy, generic catch-all decoding |
| `ContentValidator` | Schema, reference integrity, hash, and media validation | Importing or presentation |
| `ContentStore` / `ContentRepository` | Local `user://` install, manifest checks, staging-to-live promotion, ID lookup | Mutable case state, UI state |
| `AssetProvider` | Layered lookup across base content, language packs, visual mods/HD packs | Parsing untrusted archives |
| `GameSession` / controllers | Rules, progression, testimony/contradiction logic, penalties | Nodes, textures, audio players |
| `PresentationHost` / `PresentationPort` | Unified Stage, overlays, animations, audio triggers, focus/touch | Rule decisions, hidden state mutation |
| `LocalizationService` | Locale selection, fallback, text resolution, RTL direction, font policy | Hardcoded story text |
| `AudioDirector` | Buses, music state, ducking, SFX/voice playback | Story-level decisions |
| `SaveService` | 6 manual slots, rolling autosave, hidden backup, atomic I/O, migrations | Node-tree serialization |
| `ModManager` | Visual-only V1 ZIP validation, enable/disable, priority, conflict reports | Audio/font/text mods, code execution |
| `PlatformService` | File picking/SAF, writable paths, lifecycle, Android back, safe areas | Gameplay rules, ROM decoding |

## 4. Content, Import Pipeline, and Verified ROM Format Findings

### Mandatory in-app import pipeline (PROPOSED)

```text
User selects .nds via platform file picker / stream
  -> create isolated staging job (live install untouched)
  -> validate source profile (format, supported game/revision)
  -> parse container & dispatch each resource family to its specific extractor
  -> normalize into internal schema + runtime media formats
  -> validate schema, references, media, limits, and checksums
  -> write manifest + per-file hashes
  -> atomically promote staging -> local content store (user://)
  -> open gameplay gate
```

- **Read-only & safe:** never modify the original ROM. Treat ROMs, mods, and packs as untrusted input: bounds-check reads, cap decompression/allocations/file counts, sanitize paths, reject symlinks/traversal, and never execute code or load executable Godot resources (`.gd`, `.pck`, scripts, scenes) from imported or mod content.
- **Atomic & recoverable:** failed or cancelled imports discard staging and leave any existing valid install intact. Repair/re-import runs the same staged pipeline.
- **Clear errors:** categorize failures (unsupported ROM, wrong revision, corrupt/truncated file, extraction error, validation failure, low storage, I/O error, cancelled) with technical details in local logs.
- **Runtime independence:** after import, gameplay reads only the local content store—never the ROM. On Android, if a `content://` URI requires a temporary copy, delete it after import completes or fails.
- **Android access test required:** native file picking, Storage Access Framework (SAF), and `content://` URI reading must be verified on a real Android 10+ device before finalizing the Android importer.

### Verified EU ROM format findings (Phase 1 evidence)

From direct read-only inspection of `Phoenix Wright - Ace Attorney (Europe) (En,Fr).nds` (`AGYP`, v0, 67,108,864 bytes, SHA-256 `dd29f09fa7ea8aa1f5e40dc5498c9e2b0b42ed1f71f882ac64b454e56dc68182`; logo CRC16 `0xCF56` and header CRC16 `0x0744` match recomputed CRC16-MODBUS values; NitroFS FAT has 15 files). Full details and reproducible commands live in local ignored `source/phase1/work/PHASE1_REPORT.md`.

- **`file_00.bin` (51,648,408 bytes — flat concatenated blob):** contains sub-archives, raw graphics, striped backgrounds, and sprite/animation tables. The first 450 `(offset, length)` entries span `0x0..0x1bd415` (`case5-badger` sub-archive, 0 out-of-bounds). **Important:** `filemap_phoenix1_eu.txt` is from the EU multi-language (`it`/`de`/`es`) ROM and its raw offsets do **not** align with `AGYP`'s `file_00.bin`—never hardcode them in the importer.
- **Striped backgrounds (`0x1c1f574..0x220f788`):** header count `7` plus 7 `(offset, length)` LE pairs—entry 0 is palette (`32` B for 4bpp or `512` B for 8bpp), entries 1–6 are LZ10 strips (32 px tall each = 192 px total). **299/299 verified OK, 0 failures** (`273×256` px, `24×512` px, `2×384` px; `175×4bpp`, `124×8bpp`; 5.59 MiB compressed → 11.02 MiB indexed → 60.75 MiB RGBA).
- **Character sprites & animations (`0x2225888`):** `572` entries = **286 graphics/animation pairs**. **286/286 RLE pairs verified OK, 0 failures, 0 empty-table pairs** (`11,247` tile entries, `708` animation tables, `9,340` frames, `148` nonzero `palmod`, **`10,963/10,963`** unique referenced RLE tile blocks decoded cleanly, durations `1..255` DS ticks; `255` appears on 595 frames, likely a hold sentinel).
- **`file_01.bin` (2,443,208 bytes — 74 scripts):** all **37/37 script pairs verified** (even = French, odd = English, 0 section mismatches; 94 unique opcodes, 37 unnamed `cmdXX`). Case 1 ("The First Turnabout") is **`s00`/`s01`** (114 sections, 1,642 EN text lines, 20 `testimony_box`, 25 `return_to_testimony`, 1 `scenario_end_save`, 19 BG IDs incl. `4095`, 8 char IDs, 8 unnamed `cmdXX`; waits differ by language: EN `1,131` / med `15`, FR `968` / med `20`). `s02`/`s03`–`s10`/`s11` = Case 2; `s12`–`s23` = Case 3; `s24`–`s33` = Case 4; `s34`–`s71` = Case 5; `s72`/`s73` = system/save prompts.
- **`file_02.bin` (5,080,992 bytes — `SDAT`):** `179/464` non-empty sequences (`49` `BGM`, `130` `SE0`), `142` banks, `138` wave archives (`1` empty: `WAVE_AGB_SE030`), `0` streams. `369` `SWAV`s (`177` `PCM8`, `191` `IMA-ADPCM`, `1` `PCM16`; `169` looped; `4.56` MiB raw → `13.66` MiB PCM16). **Bank instruments include hardware PSG:** `1,726` PCM (`type 1`), `134` PSG square wave (`type 2`), and `54` PSG noise (`type 3`). All 10 Case 1 BGMs (`2, 3, 4, 8, 10, 11, 13, 20, 23, 24`) actually switch to PSG square wave (`2, 3, 4, 20` also switch to noise; `9/10` jump-loop, `BGM023` does not); `SE031`/`91` and `SE032`/`92` are PSG-only. `BGM008` (`64`) and `BGM017` (`126`) contain out-of-range instrument switches to handle safely. `32/49` BGMs loop via `JumpSequenceEvent` (0 use `LoopStart`/`LoopEnd`).
- **Original save & timing rules:** `s73` and `scenario_end_save` (52 total) show the DS original has (1) cleared-stage saves after each part and (2) suspend-save during active gameplay (`"Save game and suspend play?"`). DS clock is ~59.8261 Hz (~60 ticks/sec); `wait`, `speed` (`0..10`, `255`=instant/reset), `shake`, `screen_fade`, and sprite frame `duration` use DS ticks.
- **Internal schema status:** draft schema written in `source/phase1/work/PHASE1_REPORT.md` (§6); **not frozen yet** pending unnamed `cmdXX` opcodes, audio synthesis choice, and Phase 2A approval.

### Content layers and asset resolution (PROPOSED)

Resolution priority, lowest to highest:

1. Locally imported base content (`user://` — immutable once committed)
2. Active language pack (text, fonts, optional future voice)
3. Enabled V1 visual mods / HD packs (in priority order)
4. Built-in project fallback/error asset (never copyrighted content)

Conceptual layout inside `<imported-base-content>/`: `manifest.json` (versions, source identity, file hashes), `cases/`, `scripts/`, `definitions/` (evidence, profiles, characters, testimonies, conditions), `assets/`, and `locales/`. All records use stable namespaced IDs (e.g., `case1.evidence.badge`); logic data is separate from localized text.

## 5. Presentation, Input, Localization, Mods, and Saves

- **Unified Stage & visuals (CONFIRMED direction):** `PresentationHost` chooses a layout profile for 16:9, 4:3, or 16:10 within safe-area insets (notches/system bars). The stage renders original art aspect-preserving and uncropped; themed/ambient framing fills unused space. Original pixel art uses nearest-neighbor filtering and integer scaling where practical; smoothing/CRT filters are optional and off by default. Secondary info (Court Record, evidence, profiles, menus) uses overlays/drawers with explicit focus ownership.
- **Input (CONFIRMED):** Shared semantic `InputMap` actions. Android uses direct touch (tap dialogue, tap hotspots, contextual buttons; no permanent virtual D-pad). Windows/Linux support full keyboard/mouse and full gamepad navigation across gameplay and menus, with device-appropriate prompts.
- **Localization (CONFIRMED direction; format PROPOSED):** Every player-facing string uses a stable ID. External locale packs define BCP 47 tag, direction (`ltr`/`rtl`), font stack, and fallback chain ending in English (with a visible missing-key marker on miss). Use Godot `TranslationServer`, `TextServer` Advanced for Arabic shaping/bidi (never reverse/reshape manually), bidi isolation for mixed text/numbers, and native `Control.layout_direction`. Implement and verify RTL/bidi early with synthetic text and licensed test fonts; ship the complete Arabic pack post-V1 when verified translation and licensed fonts exist. Original voice/audio remains the default for every language.
- **V1 visual mods & HD packs (CONFIRMED scope; format PROPOSED):** ZIP containing `mod.json` (ID, version, target versions, priority, file hashes, optional filter metadata) plus replacement images keyed by existing logical asset IDs. Staged validation rejects path traversal, symlinks, invalid hashes/sizes, unsupported file types, scripts, scenes, `.pck`, audio, fonts, and locale text. Users can enable/disable, reorder priority, and inspect conflicts. Disabling never deletes files.
- **Saves (CONFIRMED rules; format PROPOSED):** Serialized semantic runtime state (never node trees). Visible slots: manual `1..6` plus one dedicated rolling autosave ("Continue"). A hidden previous-good backup supports corruption recovery without appearing as a playable slot. Envelope (JSON proposed) holds format marker, schema version, content version, timestamps, payload, and integrity hash. Writes use temp file → flush → read-back validation → atomic rename, keeping the previous-good copy. Corrupt files are preserved and reported; recovery is offered explicitly. Migrations step one version at a time and refuse unknown future versions. Settings and mod state are stored separately from saves.

## 6. Performance Target & Local Workflow

- **Reference devices (CONFIRMED):** current **CachyOS desktop** and **Redmi Note 15 5G**. Record full device/OS/driver/display/Godot/renderer/vsync/power-thermal config before accepting any performance run. One device never substitutes for the other.
- **Measurable protocol (PROPOSED thresholds):** each FPS workload runs a 5s warm-up + **60s measured segment**. Pass = mean FPS **≥ 59.5**, **1% low ≥ 55 FPS**, no frame stall **> 100 ms**, and no sustained input/audio stutter.

| ID | Workload | Pass criterion |
|---|---|---|
| P1 | Investigation / dialogue (Case 1, later full-game representative scenes) | 60 FPS thresholds above |
| P2 | Courtroom testimony, cross-examination, press/present, objection/penalty effects | 60 FPS thresholds above |
| P3 | Court Record, profiles, drawers, menus, transitions, heaviest approved effects | 60 FPS thresholds above |
| P4 | In-app ROM import / repair from device storage | Report wall-clock time, peak RAM, storage, cancel/error behavior (no FPS target) |
| P5 | Heaviest supported visual mod / HD pack under P1–P3 | Same as P1–P3 if 60 FPS is claimed for that setup |

- **Local workflow (CONFIRMED):** Godot editor runs, headless CLI tests, local desktop/Android exports, and real-device APK testing. Hosted CI is not required for V1. Exact Godot version and matching export templates must be pinned.

## 7. Planned Repository Layout (PROPOSED)

Not created yet (currently only `project.godot`, `icon.svg`, `docs/`, and local untracked `source/` exist):

```text
docs/          # ARCHITECTURE.md, STATUS.md, MEMORY.md (only these three)
scenes/        # app shell, stage, UI overlays, import flow
src/
  app/         # startup, content gate, routing
  core/        # import/, content/, loc/, mods/, saves/
  runtime/     # CaseState, ScenarioRunner, investigation, courtroom
  presentation/# PresentationPort implementations, animation/audio adapters
  ui/          # layouts, widgets, themes
  platform/    # PlatformService facade and adapters
content/       # schemas and project-owned non-copyright metadata/assets
assets/        # project-owned art/audio/fonts only
shaders/       # optional visual effects
tests/         # headless tests and synthetic fixtures (no copyrighted data)
tools/         # optional developer analysis scripts (not required by users)
source/        # local ignored scratch/analysis workspace (never committed)
```

`user://` stores imported base content, saves, settings, visual mods, language packs, staging files, logs, and hidden backups. `.gitignore` must exclude ROMs, `/source/`, extracted/generated content, saves, keys/signing files, exports/APKs, and local caches.

## 8. Unresolved Questions & Key Risks

### Unresolved technical questions
- **Engine version pin:** `project.godot` currently specifies feature `"4.8"`, while installed CLI Godot is `4.7.1.stable.fedora.a13da4feb`. Decide and pin one exact version.
- **Audio synthesis/playback strategy:** `file_02.bin` uses sequenced `SSEQ` + `SBNK` + `SWAR` with **PCM, PSG square wave, and PSG noise** instruments (`JumpSequenceEvent` loops). Choose between a compact runtime `SSEQ` synthesizer vs rendering looped PCM/Ogg inside the in-app importer (and verify loop/restart fidelity on Case 1 BGMs + PSG SFX).
- **Remaining extraction details:** decode unnamed `cmdXX` opcodes, verify small NitroFS files `file_03..14.bin`, and locate/map `AGYP`-specific embedded-image localized UI graphics (since `filemap_phoenix1_eu.txt` offsets do not match `AGYP`).
- **Gameplay fidelity details:** verify exact transition interruption rules and `duration=255` sentinel semantics in character animations.
- **Normalized internal schema:** draft proposed in `source/phase1/work/PHASE1_REPORT.md` §6; freeze after audio strategy and `cmdXX` semantics are resolved.
- **Android import & toolchain:** SAF/`content://` URI reading, worker-thread vs incremental scheduling, memory/storage/duration on Android 10+, atomic rename guarantees, and JDK/SDK/export-template/signing setup.
- **Visual/mod details:** exact base canvas resolution, per-aspect layout details, mod/archive size limits, HD filtering metadata schema, and renderer selection (`mobile` vs others).
- **Reference device configs:** actual hardware/OS/display details for CachyOS desktop and Redmi Note 15 5G are not recorded yet.

### Key risks and mitigations
- **Extraction complexity / fidelity loss:** validate every resource family with reproducible extraction proofs and round-trip fixtures before freezing schemas.
- **Android import performance & file access:** run a minimal real-device SAF/`content://` probe and benchmark memory/time early; use streaming/chunked staging and disk checks.
- **Copyright leakage:** original `.gitignore` rules are restored (with `/android/` preserved as an additional rule); keep enforcing them, never commit ROMs, `source/`, or extracted assets, and audit releases.
- **Save corruption (especially Android):** atomic temp-write + read-back + rename + hidden previous-good backup + migration tests on device.
- **RTL/bidi breakage:** test early with Godot `TextServer` Advanced and licensed test fonts before expanding UI.
- **Godot/template mismatch:** pin one exact version across `project.godot`, CLI, and export templates.
- **Scope creep:** hold the Case 1 vertical slice and phase gates before expanding to Cases 2–5 or post-V1 features.
