# Architecture

> Status: **FINAL DRAFT FOR APPROVAL — Discovery Rounds 1 and 2 are recorded. Implementation has not started and is not approved.**
> Last updated: 2026-12-18
> All Round 1 and Round 2 answers are **CONFIRMED**. Remaining implementation details are **PROPOSED** pending source-format evidence, or **UNRESOLVED** where explicitly listed.
> **Approval boundary:** explicit user approval of this architecture and the roadmap in `STATUS.md` authorizes **Phase 1 only**. Phase 2 and every later phase require their own exit criteria plus separate explicit user authorization before implementation begins.

## Decision labels

- **CONFIRMED** — Required by the project brief, directly observed, verified in the environment, or explicitly approved by the user.
- **PROPOSED** — Recommended technical design within confirmed requirements; awaits approval and/or source-format evidence.
- **UNRESOLVED** — Must be answered with evidence before the dependent implementation is finalized.

## 1. Project overview

RePhoenix is a complete single-screen reimplementation of the Nintendo DS game *Phoenix Wright: Ace Attorney*, built with Godot 4 and GDScript. It preserves the original investigation and courtroom experience while targeting Android, Windows, and Linux.

The original Nintendo DS ROM is **mandatory user-supplied source material**. The application itself must import a user's `.nds` file on desktop and Android, validate it, extract required game data into RePhoenix's internal content format, validate the result, and store it locally. Gameplay is unavailable until a successful import exists. No external content-pack builder is required of users.

The runtime uses Godot's native scene, UI, rendering, animation, audio, input, resource, and persistence systems. Custom code is limited to game-specific runtime behavior, the in-app ROM import/extraction pipeline, and supporting content systems. The ROM is never executed or emulated and is never modified.

### Workspace and environment evidence (as of 2026-12-18)

- Workspace root: `/root/Codes/RePhoenix`.
- Present source file: `Phoenix Wright - Ace Attorney (Europe) (En,Fr).nds` in the project root.
- File size: 67,108,864 bytes (64 MiB).
- SHA-256: `dd29f09fa7ea8aa1f5e40dc5498c9e2b0b42ed1f71f882ac64b454e56dc68182`.
- Header title: `PHOENIX WRIG`; game code: `AGYP` (European region code); maker code: `08`; unit/device codes: `0x00`; capacity byte `0x09` (64 MiB); ROM version `0`; region byte `0x00`; autostart/flags `0x00`.
- Logo CRC16 (`0xCF56`) and header CRC16 (`0x0744`) fields match recomputed values. This confirms internal header consistency, not authenticity.
- No Godot project, extracted assets, scripts, tests, Git repository, or local content store exists yet.
- No language content, file formats, scripts, images, audio, animations, or save rules have been inspected. "Europe (En,Fr)" currently comes from the filename only.
- **Godot verified available:** `/usr/sbin/godot` reports `4.7.1.stable.fedora.a13da4feb`.
- Java/JDK, adb, sdkmanager, gradle, and Android environment variables were not found in the current shell. Android export templates and signing setup are not verified.
- The user reports that an Android APK is available for practical device testing. No APK was found in the project workspace during inspection; its location/use is not yet documented.
- `docs/` contains exactly `ARCHITECTURE.md`, `STATUS.md`, and `MEMORY.md`.

**Source baseline — CONFIRMED:** the existing EU En/Fr ROM (`AGYP`, v0) is the initial supported baseline. Read-only inspection, parsing, and local extraction for technical analysis are authorized. The ROM must never be modified or redistributed. No other region/revision is introduced unless source analysis demonstrates a concrete technical necessity, documented before proceeding. No extraction has been performed.

## 2. Core architectural principles

1. **Godot first (CONFIRMED).** Prefer scenes, nodes, Control layout, Themes, AnimationPlayer/AnimationTree, AudioStreamPlayers/Audio Buses, InputMap, Resources, TranslationServer, and Godot's import/render systems. Do not build a custom engine inside Godot.
2. **Reimplementation, not emulation (PROPOSED).** No ARM CPU, DS memory, or DS hardware emulation. Source data is validated, extracted, converted, and run through a purpose-built game runtime.
3. **Fidelity by default (CONFIRMED).** Original story, dialogue, rules, evidence/contradiction logic, penalties, progression, timing, and intended difficulty take precedence. Modernization is limited to presentation, input, accessibility, responsive layouts, settings, and saving; gameplay-affecting QoL changes are optional and never silent.
4. **Mandatory, self-contained local import (CONFIRMED).** Users import their own `.nds` ROM inside RePhoenix on Android or desktop. The app extracts and stores content locally; no separate external builder is required. The game is unplayable until import succeeds.
5. **Separate logic, content, presentation, and services (PROPOSED).** Case rules and progression must be testable without rendering. Presentation must not own game rules.
6. **Explicit, serializable state (PROPOSED).** Mutable case state lives in plain runtime objects, never implicitly in node trees. Presentation is reproducible from state plus events.
7. **Content is identified, not hardcoded (CONFIRMED).** Dialogue, portraits, sounds, evidence, and flows use stable IDs. No dialogue text is embedded in gameplay scripts.
8. **Presentation is resolution-independent (CONFIRMED).** Game logic knows semantic concepts such as "show evidence" or "play testimony", never coordinates, pixels, or screen aspect.
9. **Evidence before formats (CONFIRMED).** Investigate actual ROM formats before finalizing the parser, extraction pipeline, or internal content schema. Do not assume one generic extraction method for all resources.
10. **Public code, no copyrighted assets (CONFIRMED).** The repository and release packages contain code, schemas, tooling, and only legally distributable project-made assets. Original assets, extracted content, and generated copyrighted content stay out of public code/releases.
11. **Simple boundaries first (PROPOSED).** Use direct typed calls and signals through a small number of well-defined interfaces. No generic event bus or custom scripting language unless concrete evidence requires it.

## 3. Confirmed requirements

### 3.1 Product and scope

- Complete reimplementation of the Nintendo DS *Phoenix Wright: Ace Attorney* experience: dialogue, investigation, evidence/profiles, courtroom testimony, cross-examination, pressing, presenting evidence, contradictions, penalties, and progression.
- Full project scope is **all five DS cases**, including *Rise from the Ashes*. Incremental delivery does not reduce final scope.
- **Case 1, "The First Turnabout"**, is the initial playable vertical slice; validate the architecture against Case 1 before expanding.
- Targets: **Android, Windows, Linux**.
- Godot 4 + GDScript + native Godot systems; no custom engine.
- Presentation profiles: 16:9, 4:3, 16:10; responsive desktop/mobile UI.
- Original DS assets and future HD replacements must both be supported.

### 3.2 Source ROM and mandatory in-app import

- The original `.nds` ROM is mandatory. The user must import their own ROM inside the app before gameplay is available.
- The import workflow must work on **both Android and desktop** with a consistent user experience.
- After ROM selection, RePhoenix must:
  1. validate ROM format and supported game revision;
  2. parse the ROM and extract required content locally (ROM remains read-only);
  3. extract and organize assets/game data into RePhoenix's internal content format;
  4. validate extracted content and report errors clearly;
  5. store successfully imported content locally;
  6. make the game playable only after successful import.
- Users must **not** be required to obtain a separately generated content pack from an external builder.
- Import is **one-time**: subsequent launches use locally stored extracted content without re-importing the ROM.
- Re-importing or repairing local extracted content must be supported when necessary.
- The original ROM must remain unchanged. ROM files and copyrighted extracted content must not be redistributed.
- Actual ROM formats must be investigated before the parser, extraction pipeline, or internal content schema is finalized. One generic extraction method must not be assumed.

### 3.3 Source baseline and licensing

- Initial source baseline: existing EU En/Fr ROM (`AGYP`, v0); read-only analysis/extraction authorized; never modify or redistribute.
- No other region/revision unless source analysis shows concrete technical necessity, documented before proceeding.
- Public source-code distribution without original game assets or story content.
- Users provide their own legally obtained ROM and import it locally.
- Original assets, extracted content, and generated copyrighted content are excluded from the public repository and release packages unless distribution rights are obtained.

### 3.4 Fidelity and modernization

- Preserve original story/dialogue, investigation and courtroom mechanics, evidence and contradiction logic, penalties/progression, original gameplay timing, and intended difficulty.
- Modernization focuses on presentation, input, accessibility, responsive layouts, settings, and saving.
- Faster dialogue, skip-read, and similar convenience options may be considered only as optional choices; gameplay-affecting changes must never silently alter the original experience.

### 3.5 Localization and voice

- **Arabic** is a complete **future language pack release**, delivered once verified translation and properly licensed fonts are available. It covers all player-facing text: dialogue/narration, evidence names/descriptions, character profiles, menus/settings/system UI, and anything else player-facing.
- Arabic **RTL layout, bidi handling, shaping, Unicode support, and font fallback must be implemented and tested early**, independent of when the Arabic text pack ships.
- **French** is supported if source analysis verifies the required content.
- English is the initial development language.
- Localization infrastructure starts from the beginning: stable text IDs, external independent language packs, fallback, Unicode, custom fonts, font fallback, no hardcoded dialogue, no gameplay-code changes to add languages.
- **Original voice clips and audio remain the default in every language.**
- Separate localized voice packs may be considered later only if properly supplied.
- Arabic text and fonts must be supplied or appropriately licensed. No machine-translated story; no unlicensed fonts.

### 3.6 Presentation and visual defaults

- **Unified Stage** confirmed: scene occupies the primary stage; dialogue and contextual actions use adaptive UI regions; Court Record, evidence details, profiles, and menus use overlays/drawers or equivalent; layout adapts to desktop and mobile; no literal DS dual-screen reproduction.
- Original artwork preserves aspect ratio and remains fully visible. Never stretch or crop original art merely to fill widescreen.
- Original pixel art uses **nearest-neighbor filtering**, aspect-ratio-preserving containment, and integer scaling where practical.
- Smoothing and CRT-style filters are optional features, **disabled by default**.
- Unused space is handled with themed or ambient framing, not distortion. Extended/replacement artwork is separate from original assets.
- HD asset packs may declare their own filtering metadata.
- HD packs reuse the same logical asset IDs and provide higher-resolution replacements.

### 3.7 Input

- **Android:** direct touch controls; tap dialogue to advance; tap scene objects/hotspots directly; contextual on-screen buttons for gameplay actions; no permanently visible virtual D-pad.
- **Windows and Linux:** full keyboard and mouse support; full gamepad navigation for both gameplay and menus.
- Shared semantic input actions; device-appropriate prompts.

### 3.8 Mods and HD packs

- V1 mods may replace **images, UI artwork, and other visual assets only**.
- Audio, fonts, and localized-text replacement are outside V1 mod scope. (Language packs are a separate content layer, not V1 mods.)
- Custom layout and theme modifications are deferred until after V1.
- Mods install from ZIP, can be enabled/disabled, have priority, produce conflict reports, and are validated.
- All mod packages remain declarative and validated. Arbitrary executable scripts or executable Godot resources are not allowed.
- HD packs are visual asset packs using the same logical IDs with higher-resolution replacements and optional filtering metadata.

### 3.9 Saves

- New RePhoenix save format; importing original Nintendo DS saves is not required.
- **Six manual save slots**, **one dedicated rolling autosave slot**, and a **hidden previous-good backup for corruption recovery** (not an additional visible slot).
- Versioned save data, migrations, safe atomic writes, backups, and corruption handling.
- Manual saves are allowed anywhere the original game rules permit; verify those rules during source analysis rather than assuming them.

### 3.10 Platforms, performance, and validation workflow

- **Android minimum:** Android 10+ (API 29).
- **Windows:** x86_64. **Linux:** x86_64.
- **Performance target:** stable 60 FPS. Initial reference devices: **current CachyOS desktop** and **Redmi Note 15 5G**. Exact device configurations must be recorded before any 60 FPS success claim; measurable protocol is in section 15.1.
- Select latest stable Godot 4 when implementation begins and pin the exact version for reproducible builds. Currently installed and verified: `4.7.1.stable.fedora`.
- Dependency installation is authorized only after architecture/roadmap approval; keep toolchain minimal and document exact versions/install steps.
- Primary local workflow: Godot editor-invoked tests, Godot headless/CLI validation, local export, and real-device Android APK testing.
- A hosted CI service or automated CI pipeline is **not a V1 requirement**.
- Provide reproducible local test and export instructions; document platform-specific export requirements.
- Do not assume the Android toolchain is fully configured until actually verified.

## 4. Godot integration strategy

| Need | Godot facility | Custom layer, if any |
|---|---|---|
| App composition and screen routing | Main scene, child nodes, `PackedScene` | Thin `App` composition root, route/gate logic |
| ROM import UI and job orchestration | `Control` scenes, `FileAccess`, threading/worker facilities, progress UI | `ContentImportService`, validation/extraction pipeline, content store |
| UI layout and theming | `Control`, containers, anchors, `Theme`, `StyleBox` | Presentation profiles, responsive slots, focus/touch behavior |
| 2D rendering | `Sprite2D`, `TextureRect`, `SubViewport`, shaders | Asset resolution, scene-presentation effects |
| Animation | `AnimationPlayer`, `AnimationTree`, `AnimationLibrary`, `Tween` | Clip registry, semantic-effect adapters |
| Audio | `AudioStreamPlayer`, Audio Buses, effects | Music/voice/SFX routing, ducking, loop handling |
| Input | `InputMap`, input events, touch events | Context-sensitive action routing and device prompts |
| Content resources | `Resource`, `ResourceLoader`, imported assets, runtime media loaders | Pack manifests, local content store, validated launchers |
| Text and translation | `TranslationServer`, `Translation`, `TextServer` (bidi/shaping), font fallback | Locale-pack loader, fallback resolution, RTL layout policy |
| Persistence | `FileAccess`, `DirAccess`, JSON or validated binary formats | Save envelope, slots/autosave/backup, atomic writes, migrations |
| Platform APIs | `OS`, `DisplayServer`, Android lifecycle/navigation | Narrow `PlatformService` for file picking/import, lifecycle, paths, notifications |
| Local validation/tests | Godot editor run configurations, headless `--script` tests, export presets | GDScript test runner, content validators, documented local command sequence |

**Security constraint (PROPOSED implementation of CONFIRMED requirements):** both user-supplied ROMs and user-installed content/mods are untrusted data. Parsers must bounds-check, limit decompression/allocation, sanitize extracted names/paths, and never execute code or load executable Godot resources from imported or mod content.

**Validation workflow (CONFIRMED direction):** local Godot editor/headless tests and local exports; real-device Android APK checks; no hosted CI required for V1. Import performance, file-picking and export requirements must be tested on a real Android build, not assumed from desktop behavior.

## 5. Scene and node architecture

**CONFIRMED:** single-screen Unified Stage and mandatory import gate. Implementation below is [PROPOSED].

```text
App (Node, main scene)
├── Services (Node)                # lifecycle owners; includes ContentImportService, ContentStore
├── AudioHost (Node)               # AudioStreamPlayers and bus routing
├── PresentationHost (Control)     # layout profile, unified stage, overlays/drawers
│   ├── StageSlot                  # backgrounds, characters, effects
│   ├── DialogueBar                # adaptive dialogue and contextual actions
│   ├── OverlayLayer               # court record, evidence, profiles, menus, dialogs
│   └── FlowLayer                  # first-run import, progress, error, repair UI
└── ContentHost (Node)             # title / active case presentation scenes
```

- Startup flow (PROPOSED): `App` loads settings and checks the local content store. If no valid imported content exists, it routes to the import flow and gameplay routes are unavailable. After successful import it enters the title flow. Corrupt/incompatible content routes to a repair/re-import flow.
- One persistent main scene owns the app and swaps case/mode views beneath it. Autoloads are minimized; no gameplay autoloads by default.
- `ContentImportService` is non-visual and emits progress/result signals. Import UI is a presentation view under `FlowLayer`; it does not parse the ROM itself.
- `PresentationHost` implements the confirmed unified stage, adaptive UI regions, and overlay/drawer system. Its internal slot/profile details remain proposed.
- Runtime controllers are `RefCounted` objects and do not depend on presentation nodes. Modal UI uses `PresentationHost` layers, not gameplay-node reparenting.

**UNRESOLVED:** exact node tree, import-screen visual design, per-aspect layout details, and allocation of import work across threads/main loop (performance-dependent).

## 6. Game runtime design

[PROPOSED] Runtime is divided into application shell, one active `GameSession`, and mode controllers. Controllers are deterministic GDScript objects (`RefCounted`) testable in headless Godot runs.

```text
GameSession
├── CaseState             flags, evidence, profiles, penalties, progress, current position
├── ScenarioRunner        executes authored dialogue/cutscene command sequences
├── InvestigationController
├── CourtroomController   testimony/cross-examination state machine
├── EvidenceService       lookup, acquisition, presentation validation
└── PresentationPort      semantic presentation operations, implemented by UI or a test double
```

### Flow model

1. A view/input adapter translates input into a command such as `advance_dialogue`, `press_statement`, or `present_evidence`.
2. The active controller validates against current state and updates `CaseState`.
3. The controller emits state changes and semantic presentation effects.
4. `PresentationPort` animates, plays audio, shows text, and signals completion for gating operations.
5. The controller continues sequencing. Logic never reads screen dimensions, node positions, or animation durations.

### Dialogue and scenario execution

- Scenario programs are explicit, data-driven command lists with branches, flags, and conditions executed by a small `ScenarioRunner`; not a general-purpose programming language.
- Commands separate state operations (set flag, give evidence) from presentation operations (show character, play clip, show text, await input).
- Dialogue text is referenced by ID; speakers, expressions, clips, and audio are content references.
- Tests use a recording/auto-acknowledging `PresentationPort` to verify control flow without a renderer.
- Exact command set and branching semantics require source-format analysis; no schema is frozen before that evidence exists.

### Investigation mode

[PROPOSED] Location navigation, examine hotspots, talk topics, move, present evidence, conditional unlocks, and return to case flow. Runtime tracks discovered hotspots/topics and evidence state. Presentation exposes only available actions.

### Courtroom mode

[PROPOSED] Explicit state machine refined against observed source behavior. Candidate states: pre-testimony exchanges; testimony playback; cross-examination statement selection; press flow; evidence presentation/contradiction evaluation; objection/penalty/health update; testimony update/progression; recess/save/verdict transitions.

Penalty values, available actions, statement updates, and progression conditions come from case data and verified original behavior. Contradictions are evaluated against structured conditions attached to testimony data; dialogue text is never parsed to decide rules.

### Runtime boundaries

- Runtime code may depend on content schemas, state models, and interfaces.
- Runtime code must not import UI scenes, theme nodes, `AudioStreamPlayer`, or layout constants.
- Views read state and subscribe to controller signals; they never mutate `CaseState` directly.
- Only `PresentationPort` implementations touch animation, audio, and UI nodes.

## 7. System responsibilities and boundaries

[PROPOSED]

| System | Owns | Must not own |
|---|---|---|
| `App` / router | Startup, content-readiness gate, title/case/menu/import routing | Case rules, ROM parsing, layout dimensions |
| `ContentImportService` | Import job state machine, validation orchestration, staging, atomic commit, clear error results, repair/re-import | ROM-specific decoding logic, UI drawing, gameplay rules |
| `RomSourceParsers` | Supported-ROM identification and source container/resource parsing | UI, persistence policy, case rules |
| `ResourceExtractors` | Format-specific extraction for one resource class/family (scripts, text, images, audio, animation, metadata) into normalized data | Generic catch-all extraction, gameplay decisions |
| `ContentValidator` | Imported-content schema, referential integrity, media and manifest validation | Importing or runtime presentation |
| `ContentStore` | Installed local content location, manifest/integrity checks, staging-to-live promotion, repair bookkeeping | In-memory UI state, extraction codecs |
| `ContentRepository` | Loading validated local base content plus enabled overlays; stable ID lookup | Importing content, mutable case state |
| `AssetProvider` | Runtime asset key resolution across base imported content, language packs, visual mods/HD packs | Layout dimensions, pack parsing of untrusted input |
| `GameSession` / controllers | Progression, rules, testimony evaluation, penalties | Node positions, textures, text shaping |
| `ScenarioRunner` | Ordered flow execution, branching, waiting on presented operations | Rendering, audio playback |
| `PresentationPort` / views | Rendering, animation, text display, audio triggering, input affordances | Rule decisions, hidden state mutation |
| `PresentationHost` | Unified stage, adaptive regions, overlays/drawers, focus and safe areas | Case logic, pack parsing |
| `LocalizationService` | Locale selection, fallback, text resolution, direction metadata | Hardcoded screen strings |
| `AudioDirector` | Buses, music state, ducking, playback | Story-level cue decisions beyond effects |
| `SaveService` | Six manual slots, rolling autosave, hidden previous-good backups, envelope, atomic I/O, migrations, corruption recovery | Node-tree serialization |
| `ModManager` | Visual-only V1 mod/HD pack validation, staging, enable/disable, priority, conflicts | Audio/font/text mods in V1, code execution |
| `PlatformService` | ROM file access, lifecycle, writable paths, Android back, file import, safe areas, exit | Gameplay rules, ROM decoding |

## 8. Data-driven content architecture

**CONFIRMED:** gameplay code is separate from localized text; imported/extracted content remains local and out of public repo/releases; the base content is produced by the in-app importer, not a required external tool.

[PROPOSED] **Content layers:**

1. **Project-owned content** bundled with the app: schemas, UI theme assets, project-made placeholder/test data, and other legally distributable assets. Never copyrighted original game content.
2. **Locally imported base content**: produced by the in-app importer from the user's ROM, stored under `user://`. Read-only at runtime once committed.
3. **Language packs**: external locale text, associated fonts, optional later localized voice packs. (V1 mod restrictions do not apply to properly packaged language packs; same untrusted-data validation applies.)
4. **Visual mods / HD packs**: visual-only V1 overlays keyed by logical asset IDs, with priority/conflicts.

Mutable progress lives only in saves, never in content layers.

Conceptual normalized content layout (finalized after Phase 1 source analysis):

```text
<imported-base-content>/
├── manifest.json          # format/importer versions, source profile identity, content version, file hashes
├── cases/                 # case metadata, progression flow, investigation/courtroom definitions
├── scripts/               # normalized scenario command data
├── definitions/           # evidence, profiles, characters, locations, testimonies, conditions
├── assets/                # converted backgrounds, sprites/expressions, UI/evidence art, audio, fonts if applicable
└── locales/               # extracted/organized localized text tagged by locale
```

Rules (PROPOSED unless noted):

- Stable namespaced IDs (for example `case1.evidence.badge`); ID renames require content migrations.
- Logic data, presentation data, and localized text are separate; text is never duplicated inside logic for each language.
- Content, importer, and schema versions are explicit and validated at load; failures identify the file/record/field.
- Overlays never rewrite the imported base in place; runtime resolution reads immutable layers.
- The internal schema is finalized only after source formats and relationships are understood.

## 9. Import pipeline, content store, and asset loading

### 9.1 Confirmed boundaries

- The in-app ROM import is mandatory and must work on Android and desktop.
- No external content-pack builder is required for base game content.
- The ROM is read-only and never modified; original ROM and extracted copyrighted content are not redistributed.
- Gameplay is enabled only after successful import; subsequent launches do not re-import unless the user requests repair/re-import or content requires it.
- Parser, extraction methods, and internal schema must follow evidence from actual ROM formats.

### 9.2 Proposed in-app import pipeline

```text
User selects .nds via platform file picker/stream
  -> create isolated staging job (no live content touched)
  -> identify + validate source profile (format, supported title/revision, integrity criteria)
  -> parse source container/resources (read-only; source never modified)
  -> dispatch each resource family to its format-specific extractor
  -> normalize into internal data schema + runtime media encodings
  -> validate schema, references, media, completeness, limits, checksums
  -> write manifest + file hashes
  -> atomic promotion into local content store
  -> mark content ready; gameplay gate opens
```

- **Source profile:** initial supported profile is EU En/Fr `AGYP` v0. Exact identity/integrity checks (header fields, hashes, structure checks) are defined from Phase 1 evidence. Unsupported/damaged/revision-mismatched ROMs are rejected before extraction with clear messages.
- **Multi-method extraction:** resource families (for example metadata/container indexes, scripts/dialogue, text, images, audio, animations) may require different parsers/decoders and conversion rules. `ResourceExtractors` are selected by analyzed resource kind; no single generic decoder is assumed.
- **Staging and failure behavior:** every import runs into a separate staging area. Failed/cancelled imports are discarded and leave any previously valid install untouched. With no prior valid install, gameplay stays unavailable.
- **Atomic commit:** only fully validated output is promoted to the live local content store. There is no partially playable base content.
- **One-time storage and startup:** committed content includes a manifest with content/schema/importer versions, source identity, and per-file hashes. Startup verifies presence/validity/version; valid content opens gameplay directly. Missing/corrupt/incompatible content routes to repair/re-import.
- **Repair and re-import:** the same pipeline runs into staging, validates, and replaces the live content on success. Repair can be offered when integrity checks fail; re-import lets the user rebuild from their ROM (for example after an app/schema update).
- **Error reporting:** user-facing, categorised errors (unsupported ROM, wrong revision, damaged/truncated file, missing/corrupt resource, unsupported source feature, validation failure, insufficient storage, I/O interruption, cancelled) plus technical details in local logs. No silent partial success.
- **Progress and responsiveness:** import reports stages/progress and can be cancelled where safe. Whether parsing/extraction runs in a worker thread, incrementally across frames, or a hybrid is decided from measured desktop/Android performance. The UI must stay responsive and Android lifecycle changes (backgrounding) must not corrupt an install.
- **Security and resource limits:** bounds-checked reads, validated offsets/sizes, limited decompression ratios/allocations, sanitized generated names/paths, no extraction outside the app's staging/store directories, no execution of source data. Disk-space and file-count limits are checked before/while writing.
- **ROM access:** use a platform file-picker/stream abstraction. If Android content-URI access requires a temporary copy/staging file, copy only for the import, clean it up after success/failure, and never keep/store the ROM as part of the installed content.
- **Android access feasibility test (Phase 1, early):** before finalizing Android import design, use a minimal standalone Android feasibility probe (not the production game skeleton) to test actual native file picking, Storage Access Framework (SAF), `content://` URI handling, and reading a user-selected ROM from device storage on a real Android device. If real-device testing is unavailable, record the blocker explicitly; do not treat desktop success as Android verification. Exact file-access mechanism remains [UNRESOLVED] until this test passes.
- **Runtime independence:** after commit, the game runtime reads only the local content store, never the original ROM.

### 9.3 Runtime asset resolution

[PROPOSED] Resolution order, lowest to highest priority:

```text
locally imported base content
  -> active language pack (text/fonts/optional future voice)
  -> enabled V1 visual mods / HD packs, in priority order
  -> built-in project fallback/error asset where applicable
```

`AssetProvider` records which layer supplied each resolved key. Missing required base assets fail validation or show an explicit error; they must not crash unrelated systems.

### 9.4 Unresolved or evidence-dependent

- Actual ROM container/index/compression/resource formats and whether all resources can be fully extracted; no assumptions.
- Final supported-source validation rules and whether other revisions/regions are technically necessary.
- Final internal schema, text encoding, image/audio/animation conversion formats, and which data needs lossless preservation.
- Extraction performance/memory/disk usage on Android 10+ devices; worker/incremental strategy.
- Android ROM picker/persistent access, Storage Access Framework, `content://` URI reading, temporary-copy/cleanup, and export toolchain details — early Phase 1 real-device test required; record blockers if device testing is unavailable.
- Disk-space thresholds and import-time expectations.
- Policy for automatic versus user-triggered re-import after content schema upgrades.

## 10. Animation and presentation architecture

**CONFIRMED:** Unified Stage; original art aspect-preserving and fully visible; nearest-neighbor for original pixel art; integer scaling where practical; optional smoothing/CRT filters off by default; ambient/themed framing; HD packs may declare filter metadata; original timing/difficulty preserved.

[PROPOSED] Implementation:

- Presentation uses **semantic effects**: `show_character`, `set_expression`, `play_character_clip`, `move_character`, `show_background`, `shake`, `flash`, `fade`, `play_sfx`, `play_music`, `show_dialogue`, `await_advance`, etc., referencing stable IDs.
- A `ClipRegistry` maps clip/state IDs to animation resources/scenes. Character scenes expose a small presentation interface and do not own story state.
- Godot `AnimationPlayer`/`AnimationLibrary` or `AnimationTree` handle frame/clip playback where source timing maps cleanly. `Tween` handles simple fades/motion only when preserving original behavior.
- Dialogue timing, waits, skippable effects, and text reveal are coordinated by the presenter. Blocking operations signal completion so scenario execution can await them.
- Scene visuals stay inside the stage; dialogue/overlays never affect logical coordinates.
- Original pixel art defaults to nearest-neighbor, aspect-preserving contain, integer scaling where practical. Optional smoothing/CRT-style filters are opt-in and off by default. HD layers may declare linear filtering in metadata.
- Shaders/built-in CanvasItem effects handle visual effects; no bespoke rendering engine.
- Consistent timing across refresh rates is required while preserving original gameplay timing.

**UNRESOLVED / evidence-dependent:** original transition/timing mapping to the unified stage, interruptibility, frame-exact vs time-based timing policy, audio loop/restart semantics, and ambient framing visual details. These are resolved/validated in Phase 1 and Phase 3/4 fixtures, not guessed.

## 11. UI architecture

**CONFIRMED direction:** Unified Stage; adaptive dialogue/action regions; overlays/drawers for Court Record, evidence details, profiles, menus; 16:9/4:3/16:10; desktop/mobile responsiveness; direct-touch Android controls with no persistent virtual D-pad; full keyboard/mouse/gamepad navigation on Windows/Linux; no cropping/stretching of original art.

[PROPOSED] Implementation:

- `PresentationHost` is a full-rect Control that chooses a layout profile by aspect class and usable safe area. Profiles define regions/slots and support notches/cutouts/system bars.
- The primary stage displays original art aspect-preserving inside its region. Themed/ambient framing fills unused area. UI chrome occupies/overlays remaining space rather than distorting the stage.
- Dialogue, contextual action prompts, and court-record access adapt to viewport size. On small displays, secondary content moves to drawers/overlays while keeping readable touch targets.
- Base logical canvas/stretch configuration is chosen after a layout prototype. Game logic never reads layout dimensions.
- Input goes through semantic InputMap actions. Android: tap dialogue to advance, direct hotspot/object taps, contextual on-screen action buttons; no permanent virtual D-pad. Desktop: full keyboard/mouse and full gamepad navigation (gameplay and menus). Views show device-appropriate prompts.
- Theme tokens centralize colors, font sizes, spacing, nine-patch styles, and focus states. RTL is a native layout direction, not a hack.
- Import/repair flow uses the same themed UI and reports select ROM, validation, extraction progress, errors, and retry/repair clearly. The user experience is consistent across platforms even when OS file pickers differ.
- Menus/modals use the overlay stack with explicit focus ownership; underlying input is suspended.
- UI screens never contain dialogue script logic.

**UNRESOLVED / prototype-dependent:** exact layout per aspect ratio, overlay/drawer behavior/animations, base canvas resolution, button placement, and focus-navigation details.

## 12. Localization architecture

**CONFIRMED:** English initial development language; French if source analysis verifies required content; Arabic is a complete later language-pack release after verified translation and licensed fonts are supplied; Arabic RTL/shaping/bidi/font support implemented and tested early; original voice clips/audio default across languages; optional localized voice packs only later if properly supplied; all localization infrastructure requirements from section 3.5.

[PROPOSED] Implementation:

- Every authored string has a stable ID. Gameplay code contains IDs, never user-visible story text.
- External locale packs supply translations per language without gameplay-code changes. Locale packs are a separate validated content layer from V1 visual mods.
- Resolution: requested locale -> declared fallback chain -> English (`en`) -> visible missing-key marker + diagnostic log. Missing keys never crash progression.
- Locale metadata supplies BCP 47 tag, text direction (`ltr`/`rtl`), font stack, optional voice-clip references (future), and pack version.
- Locale tables are registered with Godot's translation facilities where practical so `TranslationServer` lookup/fallback stay native. Pack loading, direction, and font policy remain under `LocalizationService`.
- Arabic shaping, bidi reordering, and number handling use Godot `TextServer` (Advanced) and bidi-safe controls. Never manually reshape, reverse, or split strings.
- RTL affects `Control.layout_direction`, alignment, progress/health indicators, transitions, and menu flow where appropriate. Embedded names/evidence titles/numbers use bidi isolation or structured placeholders for mixed Arabic/Latin text.
- Fonts are locale-pack assets with explicit licenses and fallback chains; missing glyph coverage is caught in validation. Arabic fonts/text are supplied or properly licensed externally; no unlicensed or machine-translated story content.
- Original audio/voice clips are the default for every locale. A future language pack may optionally include extra localized voice clips; the audio layer chooses original clips unless an approved pack supplies replacements. Voice handling is not part of V1 mods.
- Localization infrastructure and an RTL/bidi/shaping proof are implemented and verified early using synthetic/test sample strings and licensed test fonts; the actual Arabic full pack follows later once supplied content is ready.

**UNRESOLVED / evidence-dependent:** confirmation that French content is complete in the source ROM, image-embedded text handling in original art, final external locale file format/validation, and the Arabic pack's delivery schedule/content supplier. No user decision is blocking approval; these are tracked through source analysis and the later language release.

## 13. Modding and HD pack architecture

**CONFIRMED V1 scope:** visual-only asset mods (images, UI artwork, and other visual assets); ZIP install; enable/disable; priority; conflict detection; validation; declarative only, no arbitrary scripts. Audio, fonts, and localized-text replacement are outside V1 mod scope. Custom layout/theme mods are deferred until after V1. HD packs reuse the same logical asset IDs and provide higher-resolution replacements with optional filtering metadata.

[PROPOSED] V1 visual mod / HD pack format:

```text
<visual-pack>.zip
└── mod.json               # ID, name, version, target content/runtime versions, priority, files/hashes, optional filter metadata
    └── visual/...         # higher-resolution or replacement images keyed to existing logical asset IDs
```

Import and lifecycle:

1. User selects a ZIP; import runs in a staging directory, never directly into live mod folders.
2. Validation rejects absolute/traversal paths, symlinks, duplicate canonical paths, unexpected file types, excessive file counts/dimensions/sizes, invalid manifests/hashes, and unsupported format versions.
3. Only declarative files and supported image types are accepted. Reject scripts, executables, native libraries, `.pck`, scenes, arbitrary Godot resources, audio, fonts, and locale text in V1 mods.
4. Valid packs move atomically into `user://mods/<mod_id>/<version>/` (or equivalent local visual-pack store) and are registered.
5. User can enable/disable, reorder priority, inspect effective asset source, and see conflicts. Disabling never deletes files.
6. `AssetProvider` resolves each logical key across enabled visual layers; conflicts list all claimants; ordering is deterministic.

- HD packs reuse logical keys from imported base content; no special second runtime path. At runtime, images load at their supplied resolution and layout/filter rules use pack metadata; missing keys fall back to the lower layer.
- V1 mods cannot alter saves, engine settings, import output/extraction, case logic, UI layout/theme structure, audio, fonts, or localized text.
- Manifests carry format/API versions for future expansion without redesigning resolution.
- Language packs (text/fonts/optional future voice) use a separate validated schema and are not classified as V1 mods.

**UNRESOLVED / to validate:** exact image dimensions/size limits, archive limits, HD filtering metadata schema, conflict UI details, checksum/signing expectations, and how HD asset dimensions interact with ± UI framing at extreme resolutions. These are implementation specifications resolved during Phase 2/5, not open product-scope questions.

## 14. Save/load architecture

**CONFIRMED:** new RePhoenix format; no initial DS save import required; **six manual slots**; **one dedicated rolling autosave slot**; **hidden previous-good backup for corruption recovery**; versioned data/migrations; safe atomic writes; corruption handling; manual saves allowed wherever original rules permit (verify rules in source analysis).

[PROPOSED] Implementation:

- `SaveService` stores semantic runtime state, not node trees. Presentation is rebuilt by re-entering the saved logical position.
- Visible slots: manual slots `1..6`, plus one autosave slot presented separately (for example "Continue"). A hidden previous-good snapshot (for example per managed slot or a dedicated recovery backup) is not shown as a playable slot and is used for corruption recovery.
- The rolling autosave is overwritten at verified safe checkpoints; the previous good autosave is retained in the hidden backup before replacement. Manual saves update their slot and hidden previous-good copy only after successful validation.
- Manual save availability/safe checkpoint list comes from verified original rules, not assumptions.
- Save envelope (JSON initially proposed; may be validated binary if profiling/requirements justify after approval): format marker, schema version, timestamps, content version, payload, integrity hash (for example SHA-256).
- Slot metadata shows case/chapter, context/location, and play time where available. Overwriting a populated manual slot requires confirmation.
- Writes use a temporary file in the same directory, flush/close, read-back validation, atomic rename, and retained previous-good backup. Failed writes leave the prior save intact.
- Loading validates envelope, hash, schema version, and content compatibility before applying state.
- Migrations run one schema version at a time and are tested with fixtures from older versions. Unsupported future versions are refused without overwriting.
- Corrupt primary saves are reported and preserved for diagnosis; recovery from the hidden previous-good backup is offered explicitly and never silently overwrites evidence of corruption.
- Saves capture everything needed to resume: case/location/mode, progression flags, evidence/profiles, discovered interactions, testimony/cross-examination position, penalties, and pending logical step. Exact payload is finalized per mode after source analysis.
- Settings and mod activation are stored separately from case saves.

**UNRESOLVED / evidence-dependent:** exact original save points/restrictions, safe checkpoint list, atomic-rename guarantees on Android storage locations, and final payload schema per mode.

## 15. Platform, performance, and local build architecture

**CONFIRMED:** Android 10+; Windows x86_64; Linux x86_64; stable 60 FPS target on the initial reference devices in §15.1; local Godot editor/CLI testing and local APK exports for real-device validation; no hosted CI/automated CI requirement for V1; document export requirements and verify toolchain.

[PROPOSED] Implementation:

- `PlatformService` is a thin facade for capabilities that differ: ROM picker/stream access, writable content/save paths, app lifecycle (pause/resume/background), Android back navigation, file import for mods/language packs, safe-area queries, and exit behavior. No gameplay rule contains platform branches.
- Android uses direct touch as first-class input plus contextual buttons; minimum API 29. Desktop uses windowed/fullscreen management with keyboard, mouse, and full gamepad navigation.
- Layout accounts for notches/cutouts/system bars via safe-area insets. Android backgrounding pauses audio and protects saves/imports; an interrupted import never commits partial content.
- Export presets/signing/package configuration are project infrastructure. Signing keys/credentials are never committed. Keep Godot version and matching export templates aligned exactly.
- Local validation workflow is documented: open project in Godot editor, run tests in editor/headless, build local desktop binaries, export Android APK, install/test on real device. No hosted CI pipeline is required.
- **CONFIRMED initial 60 FPS reference devices:** the current **CachyOS desktop** (desktop reference) and **Redmi Note 15 5G** (Android reference). Exact hardware/OS/display configurations are not yet recorded and must be recorded before any 60 FPS claim.
- For Android ROM import, verify actual export templates, JDK/SDK/adb, file-picker behavior, Storage Access Framework, `content://` URI handling, reading a selected ROM from device storage, APK install/signing, and real-device performance before declaring support. Current shell lacks Java/adb/SDK tools; do not assume configuration.
- Desktop Linux/Windows x86_64 builds require their corresponding local export environment; document exact local prerequisites and commands.

### 15.1 Performance verification protocol

**CONFIRMED:** 60 FPS success may not be claimed until measurable tests are run on the initial reference devices and actual configurations are recorded. **PROPOSED:** the following test design and pass thresholds.

**Reference devices and configuration record**

- **Desktop reference:** current CachyOS desktop.
- **Android reference:** Redmi Note 15 5G.
- Device identities are designated; actual configurations are **not yet recorded**. Before each accepted performance run, record: device/model and role; CPU, GPU, RAM; OS name/build/kernel; display resolution, refresh rate, and scaling; Godot version/build, renderer, export/build type; vsync/frame-cap setting; power/thermal mode; test build identifier; and active display profile/aspect ratio. For Android also record Android build and battery/thermal state.

**Measurable workloads**

Each FPS run uses a 5-second warm-up followed by a **60-second measured segment**, with per-frame timing and Godot performance monitors logged.

| ID | Workload | What is measured |
|---|---|---|
| P1 | Investigation/dialogue (Case 1 slice; later representative full-game scenes): room/dialogue progression with character animation and text | Frame times, FPS, 1% low, memory |
| P2 | Courtroom: testimony/cross-examination with press/present, objection/penalty effects, and scene transitions | Same |
| P3 | Overlays/transitions: Court Record, evidence details, profiles, drawers, menus, transitions, and the most effect-heavy approved sequence | Same |
| P4 | Import/repair (non-FPS): selected user ROM import and repair from device storage | Wall-clock duration per stage, peak memory, scratch/committed storage, cancellation/error behavior |
| P5 | Supported visual mod/HD stress combination under P1–P3, if 60 FPS is claimed for that configuration | Same as P1–P3; otherwise report separately as unclaimed |

**Pass criteria for a 60 FPS claim (PROPOSED):** for each of P1–P3 on each reference device, after warm-up:

- mean FPS **≥ 59.5** (within measurement tolerance of the 60 FPS target);
- **1% low ≥ 55 FPS**;
- no single frame stall **> 100 ms**;
- no sustained input/audio stutter in the manual check.

P4 has no 60 FPS criterion; its measured import time, memory, storage, and failure behavior are reported as actual results. Any workload not run, any reference device unavailable, or any failed criterion is recorded as TODO/BLOCKED instead of claimed. A desktop result never substitutes for Android device verification, and vice versa. Actual configs, builds, numbers, and pass/fail results are recorded in `STATUS.md`.

**UNRESOLVED / verification-dependent:** renderer choice (chosen against the pinned Godot version/performance after measurement), actual recorded hardware/OS configurations of the two reference devices, APK signing setup, Android file-picker/SAF/`content://` access approach, storage paths/atomic rename behavior on Android, and local export environment availability. These are Phase 1/2 verification items, not open scope questions.

## 16. Proposed project directory structure

**CONFIRMED:** public repo/releases exclude ROMs, extracted assets, generated copyrighted content, saves, and build artifacts. Current ROM stays at project root until the user approves moving/organizing source material. No project files have been created yet.

[PROPOSED] Structure (not yet created):

```text
/root/Codes/RePhoenix/
├── project.godot
├── docs/
│   ├── ARCHITECTURE.md
│   ├── STATUS.md
│   └── MEMORY.md
├── scenes/                  # app shell, presentation, reusable UI, import screens
├── src/
│   ├── app/                 # startup, composition, content gate, routing
│   ├── core/
│   │   ├── import/          # import service, source profiles, parsers, extractors, validator
│   │   ├── content/         # content store/repository, manifests, asset resolution
│   │   ├── loc/             # locale packs, fallback, direction/font policy
│   │   ├── mods/            # visual-pack validation/registry/resolution
│   │   └── saves/           # save envelope, slots, autosave, backups, migrations
│   ├── runtime/             # case state, scenario, investigation, courtroom
│   ├── presentation/        # presentation port implementations, animation/audio adapters
│   ├── ui/                  # layouts, widgets, themes
│   └── platform/            # platform facade and adapters
├── content/                 # schemas and project-owned non-copyright metadata/assets
├── assets/                  # project-owned art/audio/fonts; local generated output ignored
├── shaders/
├── tests/                   # local Godot tests, synthetic fixtures, integration scenes
├── tools/                   # optional developer analysis/validation utilities (not required by users to import)
├── addons/                  # only if a dependency is explicitly approved
└── source/                  # proposed ignored local workspace for analysis/temp extraction
```

- `.gitignore` will exclude ROMs, extracted/generated content, local imports, saves, APK/export artifacts, local tool caches, and signing material. It will be created only when implementation begins.
- Source analysis helpers in `tools/` may be used by developers, but users never run external tools to build base content; the app performs its own import.
- Tests use synthetic fixtures/project-owned data; do not commit extracted copyrighted assets as test fixtures.
- `user://` holds imported base content, saves, settings, visual mods, language packs, staging/temp import files, logs, and hidden previous-good backups.
- `user://` content is never committed or bundled in public release packages.

## 17. Important dependencies and relationships

[PROPOSED]

- `App` owns platform, settings, content, localization, save, audio, presentation, and import services. It routes to mandatory import when the content store is not ready.
- `ContentImportService` uses ROM source validation/parsing, format-specific extractors, content validator, and `ContentStore`. It has no dependency on gameplay controllers or presentation nodes; UI observes its signals.
- `ContentStore` validates/commits imported content; `ContentRepository` reads committed content plus overlay layers. `GameSession` depends only on validated content definitions and presentation interfaces.
- `GameSession` depends on state models and `PresentationPort`, not presentation scenes or import code.
- `PresentationPort` implementations depend on `PresentationHost`, resolved assets, localization, and audio; they report user intent/completion back through signals/commands.
- `AssetProvider` layers base imported content, locale packs, and enabled visual mods/HD packs; `ModManager` only changes enabled visual overlays. `LocalizationService` loads locale packs and fonts through the content layer.
- `SaveService` serializes runtime state via explicit serializers and screen/mode IDs; it never serializes nodes.
- `PlatformService` is consumed by app/infrastructure: ROM picker stream, lifecycle, storage paths, safe areas. Case rules never depend on it.
- `ContentValidator` and tests validate importer output before `ContentStore` promotion and during development.

## 18. Confirmed technical decisions register

### 18.1 Confirmed (Rounds 1 and 2 + brief)

| ID | Decision |
|---|---|
| D-01 | Godot 4 + GDScript + native Godot systems; no custom engine. Latest stable Godot 4 pinned at implementation start; current environment verified with Godot `4.7.1.stable.fedora`. |
| D-02 | Targets: Android (minimum Android 10+/API 29), Windows x86_64, Linux x86_64. |
| D-03 | Unified adaptive single-screen stage; no literal DS dual-screen; 16:9, 4:3, 16:10; responsive desktop/mobile. |
| D-04 | Original artwork preserves aspect, fully visible, never stretched/cropped for widescreen; themed/ambient framing or optional separate extended art. |
| D-05 | Original pixel art uses nearest-neighbor filtering, aspect-preserving containment, integer scaling where practical. Smoothing/CRT filters optional and off by default. HD packs reuse logical IDs and may declare filter metadata. |
| D-06 | Source baseline: existing EU En/Fr ROM (`AGYP`, v0), read-only; parsing/local analysis authorized; never modify/redistribute; no other region/revision without documented technical necessity. |
| D-07 | Public source code, no original assets/story content; users supply legally obtained content locally; original/extracted/generated copyrighted content excluded from repo/releases absent rights. |
| D-08 | Mandatory in-app ROM import on Android and desktop with consistent UX. User must import own `.nds` before playable. App validates ROM/revision, parses/extracts locally, organizes into internal content format, validates, reports errors clearly, stores locally, and gates gameplay on success. No external content-pack builder required. One-time import; subsequent launches use local content; repair/re-import supported. Investigate actual formats before finalizing parser/pipeline/schema; no single-generic-method assumption. |
| D-09 | Full scope: all five DS cases including *Rise from the Ashes*; Case 1 “The First Turnabout” is the initial vertical slice. |
| D-10 | Preserve original story/dialogue, mechanics, evidence/contradiction logic, penalties/progression, timing, intended difficulty. Modernize presentation/input/accessibility/layout/settings/saving. Gameplay-affecting QoL changes optional and never silent. |
| D-11 | Arabic is a complete later language-pack release once verified translation and licensed fonts are supplied; RTL/shaping/bidi/font-fallback implemented and tested early; all player-facing text covered. French supported if source analysis confirms content. English initial development language. Original voice clips/audio default across languages; optional localized voice packs later only if properly supplied. No machine-translated story or unlicensed fonts. |
| D-12 | V1 mods: visual assets only (images, UI artwork, other visual assets), ZIP, enable/disable, priority, conflicts, validation, declarative/no executable scripts. Audio/fonts/localized-text replacement outside V1 mod scope. Layout/theme mods deferred. HD packs reuse logical asset IDs with higher-res replacements. |
| D-13 | Saves: new RePhoenix format; no DS save import required; six manual slots; one dedicated rolling autosave slot; hidden previous-good backup for corruption recovery; versioned data/migrations; atomic writes/backups/corruption handling; manual saves wherever original rules permit (verify rules). |
| D-14 | Android: direct touch; tap dialogue to advance; direct hotspot/object taps; contextual on-screen buttons; no permanent virtual D-pad. Windows/Linux: full keyboard/mouse and full gamepad navigation for gameplay and menus. |
| D-15 | Performance target: stable 60 FPS with measurable verification (§15.1). Local Godot editor/CLI testing and local export workflow; Android APK real-device validation. Hosted CI/automated CI not required for V1. Document export requirements; do not assume Android toolchain configured. Dependencies install only after approval; keep toolchain minimal. |
| D-16 | Exactly three foundational docs in `docs/`; VERIFIED requires evidence; discovery precedes implementation. |
| D-17 | Initial 60 FPS reference devices: current CachyOS desktop and Redmi Note 15 5G. Actual configurations must be recorded for every accepted performance run; no 60 FPS claim without measurable tests meeting the recorded criteria on the relevant reference device(s). |
| D-18 | Approval boundary: explicit approval of architecture/roadmap authorizes Phase 1 only. Every later phase/sub-milestone requires its exit criteria to be met and separate explicit user authorization before proceeding. Phase 2 is split into 2A Foundation, 2B Content Store and Import, 2C Validation/Repair/Recovery, and 2D Desktop/Android Verification; desktop work must not be blocked unnecessarily by Android toolchain issues. |

### 18.2 Approval status

- **Approved for implementation:** nothing yet. This document and the roadmap are submitted for explicit user approval of **Phase 1 only**.
- **Confirmed requirements:** D-01 through D-18.
- **After approval:** Phase 1 is authorized; Phase 2A and all later phases remain unauthorized until their prerequisites/exit criteria are met and the user gives separate explicit authorization.
- **Not yet approved as implementation commitments:** every item labelled PROPOSED, including the directory structure, internal schemas, importer design specifics, and phase details not already confirmed above.
- **Unresolved:** all items in section 19; none changes a confirmed requirement.

## 19. Remaining unresolved technical questions, risks, and verification obligations

No further user-preference interview is required before reviewing this architecture. The following are evidence-dependent technical items to resolve in the approved phases, plus risks and mitigations.

### 19.1 Open technical questions (owner: approved source analysis / prototypes)

**Source and extraction**
- Can a practical, reproducible extraction proof be produced for representative Case 1 resources — scripts/dialogue, text, images/sprites, audio, and animations/timing — in Phase 1? A theoretical report alone is insufficient.
- What are the actual ROM container/index/compression/resource formats, and which resource families need separate extraction methods?
- What exact validation identifies a supported ROM/revision beyond header fields, and is any other region/revision technically necessary?
- Can all required data (scripts, dialogue, evidence, profiles, images, audio, animations, text, metadata) be extracted losslessly or converted without losing gameplay-relevant behavior?
- How are languages stored, and is complete French content present?
- Where is text embedded in images or non-text resources, and how will localization/HD replacement handle it?

**Internal content format**
- Final normalized schema for cases, scenarios, evidence, profiles, testimonies/conditions, presentation cues, and save-relevant progression.
- Final runtime encodings for images/audio/animations/text; conversion/timing/loop behavior.
- Schema/versioning and how upgrades trigger repair/re-import.

**In-app import on Android and desktop**
- GDScript extraction performance/memory on Android 10+; worker thread vs incremental scheduling; import duration and storage estimates.
- Early Phase 1 real-device test of Android native file picking, Storage Access Framework (SAF), `content://` URI handling, and reading a user-selected ROM from device storage; record blockers if real-device testing is unavailable.
- File-system guarantees for staging/atomic promotion and save rename/backups on Android.
- Export template/toolchain availability; current harness lacks Java/adb/SDK in PATH and no APK was found in workspace (user reports an APK is available for testing).
- Actual hardware/OS/display configurations of the two reference devices (current CachyOS desktop and Redmi Note 15 5G) before performance claims.

**Gameplay evidence**
- Original save restrictions and safe checkpoint locations.
- Original timing/frame semantics, transition/interruption rules, and audio loop/restart behavior.

### 19.2 Technical risks and mitigations

| Risk | Impact | Mitigation / when addressed |
|---|---|---|
| ROM formats more complex/heterogeneous than expected; not all data cleanly extractable | Blocks playable content or loses fidelity | Phase 1 must produce a practical, reproducible extraction proof for representative Case 1 scripts/dialogue, text, images/sprites, audio, and animations/timing; per-resource extractors; fixture/round-trip validation; document unsupported areas before proceeding; a report alone does not satisfy the gate |
| In-app extraction too slow, memory-heavy, or storage-heavy on Android | Poor first-run experience or failure on target devices | Phase 1 practical extraction proof/feasibility work plus Phase 2B measurements; 2D-Android real-build verification when toolchain/device available (record blockers); streaming/chunked/worker-thread evaluation; staging + progress + disk-space checks; measure before finalizing parser design |
| Android file picking/SAF/`content://` access or export toolchain not configured as assumed | Import/APK workflow blocked on device | Early Phase 1 real-device test for native file picking, SAF, `content://` URI handling and reading a selected ROM from device storage; Phase 2D-Android verification of JDK/SDK/adb, export templates, signing, and APK install; record blockers if device testing is unavailable; desktop results never count as Android verification |
| Internal schema changes during content expansion | Rework/extraction churn | Build schema from Phase 1 evidence; version early; validate with representative Case 1 fixtures; design format-specific adapters and migration/rebuild policy; keep importer/schema versioned |
| Extracting/committing copyrighted content or ROM | Legal/licensing violation | Ignore rules for ROMs/extracted/generated packs; synthetic/project-owned test fixtures only; manifest/cleanup; release audit; never ship user content |
| Save corruption/partial writes, especially on Android | Lost progress | Staging temp-write/read-back/atomic rename, six manual slots + rolling autosave, hidden previous-good backup, corruption report/recovery, migration fixtures; test on device |
| RTL/bidi/shaping/font issues with mixed Arabic/Latin text and embedded names/numbers | Broken Arabic UI/story | Early localization infrastructure + RTL/bidi proof using licensed test fonts/sample text; TextServer Advanced; bidi isolation helpers; actual Arabic pack gated on verified text/fonts |
| Fidelity drift in timing, loops, transitions, save rules, or extraction conversions | Alters original experience | Phase 1 evidence report; behavior-focused tests/fixtures; explicit optional QoL only; verify save rules/checkpoints; compare against source observations |
| Mod/HD pack conflicts, malformed archives, or unsafe files | Broken visuals/security | Declarative visual-only V1 schema; staged validation, path/type/size limits, deterministic priority/conflict reporting, no executable resources; document limits after validation tests |
| Godot/export-template/tool version mismatch | Non-reproducible builds | Pin exact Godot version and matching export templates; record versions/install steps; document clean local setup; verify local export before claiming BUILD PASSED |
| Performance target missed on low-end hardware or high-refresh displays | Not stable 60 FPS | Run the measurable protocol in §15.1 on the recorded CachyOS desktop and Redmi Note 15 5G configurations; frame-time profiling; cap effects/layout complexity; nearest/integer scaling; resolve timing strategy before content scale-up; no claim without recorded pass results |
| Real Android device testing unavailable when a phase needs it | Android import/performance claims lack evidence and could stall unrelated desktop work | Record the blocker in `STATUS.md`; desktop development/verification (2A–2C, 2D-Desktop) proceeds independently; Android-dependent exit criteria remain open and block Android claims/release, not desktop milestones |
| Scope pressure (five cases + importer + localization + mods) | Vertical slice never stabilizes | Case 1 vertical slice gate; import foundation early; expand content only after slice + hardening verified; defer Arabic pack and post-V1 features per confirmed roadmap |

### 19.3 Phase gates and verification obligations

**Approval boundary (CONFIRMED):** explicit user approval of this architecture and roadmap authorizes **Phase 1 only**. Phase 2 and every later phase/sub-milestone must independently satisfy its exit criteria and receive separate explicit user authorization before implementation begins. Phase 2D has independent desktop and Android verification tracks; Android toolchain/device issues must not block 2A–2C or 2D-Desktop. Open Android items remain recorded blockers and gate Android claims/sign-off.

- **Phase 1 — Source analysis and practical extraction proof:** produce a practical, reproducible extraction proof from representative **Case 1** resources: **scripts/dialogue, text, images/sprites, audio, and animations/timing**. Record inputs, commands, outputs, and results; a theoretical report alone is insufficient. Use analysis utilities/prototypes, not production game code. Also perform the early real-device test of Android native file picking, Storage Access Framework, `content://` URI handling, and reading a selected ROM from device storage using a minimal standalone Android feasibility probe; record blockers if real-device testing is unavailable. Also deliver: source-format report, supported-revision rules, French availability check, original save rules/checkpoints, timing/audio behavior, normalized schema proposal + validation strategy, import feasibility/performance/storage estimates, and risk updates. Phase 2 is not authorized by Phase 1 completion alone.
- **Phase 2A — Foundation:** project skeleton, pinned Godot version, local test runner, settings, input actions, presentation profiles, and basic shell. Verified by local Godot editor/headless tests on desktop; does not require the Android toolchain.
- **Phase 2B — Content Store and Import:** local content store and manifest, source profile validation, parser and format-specific extractors for Case 1 content, staging/atomic commit, import progress/cancel/error UI, and the gameplay readiness gate. Verified with desktop local tests before Android verification.
- **Phase 2C — Validation/Repair/Recovery:** imported-content validation, corrupt/incompatible-content detection, repair/re-import flow, interrupted/failed job recovery that preserves the prior valid install, and automated tests for error/repair/recovery cases. Desktop-verifiable independently of Android.
- **Phase 2D — Desktop/Android Verification:** two independently tracked verification results:
  - *2D-Desktop:* end-to-end import/cancel/error/repair/relaunch and reproducible local desktop test/export verified on the desktop environment. Completion of 2D-Desktop clears the desktop verification prerequisite for Phase 3, which still requires separate explicit user authorization; it is not blocked by Android toolchain issues.
  - *2D-Android:* real Android 10+ APK/device verification of picking a ROM from device storage (SAF/`content://`/read), in-app import/relaunch/repair/error behavior, storage/atomicity behavior, and reproducible local export. If toolchain/device testing is unavailable, record the blocker in `STATUS.md`; do not claim Android support. 2D-Android must be completed before any Android compatibility/performance claim and before Android sign-off in Phase 5/V1 release.
- **Phase 3/4 — Case 1 vertical slice:** investigation and courtroom flows verified with automated logic/flow tests and real presentation checks; RTL/bidi proof; each phase separately authorized after prior exit criteria are met.
- **Phase 5 — Slice hardening:** six-slot/autosave/hidden-backup/migration tests, input/device/display profile matrix, visual mod/HD validation tests, Android real-device import/repair/save tests, and the **§15.1 performance protocol** on the **CachyOS desktop** and **Redmi Note 15 5G** reference devices with actual configurations recorded before claims.
- **Phase 6/7 — Full game and V1 release:** all five cases completable; content/asset validation passes; release exports verified on all three platforms; legal/license audit completed.
- **Post-V1 Arabic release:** verified complete translation + licensed fonts; RTL/bidi/shaping/font-fallback checks; language pack validation; release on all platforms.

No unverified item may be marked VERIFIED; actual results, configurations, and blockers belong in `STATUS.md`.
