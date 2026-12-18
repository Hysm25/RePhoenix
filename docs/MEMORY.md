# Project Memory

> Persistent handoff notes for future sessions. Last updated: 2026-12-18.
> Read `docs/ARCHITECTURE.md` for the full design/decision register and `docs/STATUS.md` for evidence/progress/roadmap. Do not duplicate them here.

## Identity, goal, and gates

- **Project:** RePhoenix — full single-screen reimplementation of *Phoenix Wright: Ace Attorney* (Nintendo DS original) in Godot 4 + GDScript using native Godot systems. Targets Android (10+), Windows x86_64, Linux x86_64.
- **Current state:** Discovery Rounds 1 and 2 complete. Architecture and roadmap refined and submitted for approval. **Implementation is NOT approved.**
- **Approval boundary (CONFIRMED):** explicit user approval of architecture/roadmap authorizes **Phase 1 only**. Every later phase/sub-milestone (2A, 2B, 2C, 2D, 3–8) requires its exit criteria to be independently met **and separate explicit user authorization** before implementation begins.
- **Hard gate now:** Do not create the Godot project, write gameplay/runtime code, begin ROM extraction, or install dependencies. After approval, only Phase 1 is authorized.
- **Docs rule:** `docs/` contains exactly `ARCHITECTURE.md`, `STATUS.md`, `MEMORY.md`. VERIFIED requires evidence. Do not treat PROPOSED details as approved.

## Source and environment facts

- Root: `/root/Codes/RePhoenix`; source ROM untouched in root: `Phoenix Wright - Ace Attorney (Europe) (En,Fr).nds`.
- Size 67,108,864 bytes; SHA-256 `dd29f09fa7ea8aa1f5e40dc5498c9e2b0b42ed1f71f882ac64b454e56dc68182`.
- Header: title `PHOENIX WRIG`; game code `AGYP`; maker `08`; unit/device `0x00`; capacity `0x09` = 64 MiB; region `0x00`; ROM version `0`; autostart/flags `0x00`. Logo CRC16 `0xCF56` and header CRC16 `0x0744` match recomputed values (internal consistency only).
- No formats/languages/scripts/audio/images/save rules/timing inspected. Filename says Europe (En,Fr); French completeness unverified.
- **Godot verified:** `/usr/sbin/godot` → `4.7.1.stable.fedora.a13da4feb`.
- Java/JDK, adb, sdkmanager, gradle, Android env vars not found in current shell PATH; Android export templates/signing unverified. User reports an Android APK is available for practical testing; no APK found in project workspace. No project/code/extraction/tests/Git repo yet. Python 3.15.2, Git 2.56.1, ffmpeg available.
- **Initial 60 FPS reference devices (CONFIRMED identities):** current **CachyOS desktop** and **Redmi Note 15 5G**. Actual hardware/OS/display configs are not yet recorded and must be recorded before any performance claim.

## Confirmed decisions

**Round 1**
- Source baseline: EU En/Fr ROM (`AGYP`, v0); read-only parsing/local extraction/analysis authorized; never modify/redistribute; no other region/revision unless source analysis shows concrete technical necessity, documented first.
- Public source code, no copyrighted original assets/story content; users supply legally obtained content locally; extracted/generated copyrighted content excluded from repo/releases absent rights.
- All five DS cases incl. *Rise from the Ashes* in full scope; Case 1 “The First Turnabout” is the vertical slice.
- Preserve original story/dialogue, mechanics, evidence/contradiction logic, penalties/progression, timing, intended difficulty. Modernize presentation/input/accessibility/layout/settings/saving. Gameplay-affecting QoL optional only, never silent.
- Godot 4 + GDScript + native systems; latest stable Godot 4 at implementation start, pinned exact version. Dependency install only after approval; minimal toolchain, document versions/steps.
- Unified Stage; original art aspect-preserved/fully visible/never stretched or cropped; new RePhoenix saves (no DS import requirement), multiple manual slots, safe-checkpoint autosave, manual save where original permits (verify), versioned/atomic/migrations.

**Round 2**
1. **Mandatory in-app ROM import/extraction:** original `.nds` mandatory; user imports own ROM before playable. Works on Android + desktop with consistent UX. Validate ROM format/supported revision; parse/extract locally; organize internal content; validate + clear errors; store locally; gate gameplay on success. No external content-pack builder. One-time import; later launches use stored content; repair/re-import supported. ROM unchanged; no redistribution. Investigate actual formats before finalizing parser/pipeline/schema; no single-generic-method assumption.
2. **Languages/voice:** Arabic = complete language pack in a later release once verified translation + licensed fonts supplied; RTL/shaping/bidi/font support implemented/tested early across all player-facing text. French if source analysis verifies content. Original voice/audio default across languages; optional localized voice packs later only if properly supplied. No machine translation/unlicensed fonts.
3. **Input:** Android direct touch — tap dialogue to advance, direct hotspot/object taps, contextual on-screen buttons, no permanently visible virtual D-pad. Windows/Linux full keyboard/mouse + full gamepad navigation (gameplay and menus).
4. **Visual defaults:** nearest-neighbor original pixel art, aspect-preserving containment, integer scaling where practical; smoothing/CRT optional and off by default; themed/ambient framing; HD packs reuse logical IDs and may declare filter metadata.
5. **Mods/HD:** V1 visual-only mods (images/UI artwork/other visual assets), ZIP, enable/disable, priority, conflicts, validation, declarative/no scripts. Audio/fonts/localized text outside V1 mod scope; layout/theme mods deferred. HD packs higher-res same logical IDs. Language packs are separate, not V1 mods.
6. **Saves:** six manual slots; one dedicated rolling autosave; hidden previous-good backup for corruption recovery; versioned/atomic/migratable; manual saves wherever original rules permit (verify).
7. **Platforms/performance/testing:** Android 10+; Windows/Linux x86_64; stable 60 FPS on reference devices (CachyOS desktop, Redmi Note 15 5G). Godot editor + local tests/exports primary; real-device APK testing; no hosted CI/automated pipeline required for V1. Document reproducible local test/export steps and platform export requirements; do not assume Android toolchain configured.

**Refinement decisions added during review**
- Phase 1 must include a **practical, reproducible extraction proof** for representative Case 1 resources: scripts/dialogue, text, images/sprites, audio, animations/timing. Theoretical report alone is insufficient.
- Phase 1 must include an **early real-device Android test** for native file picking, Storage Access Framework (SAF), `content://` URI handling, and reading a user-selected ROM from device storage. If real-device testing is unavailable, record blockers explicitly; desktop success does not count.
- Phase 2 split into independent sub-milestones: **2A Foundation, 2B Content Store and Import, 2C Validation/Repair/Recovery, 2D Desktop/Android Verification**. 2D-Desktop and 2D-Android are separate tracks; Android toolchain issues must not block 2A–2C or 2D-Desktop. 2D-Android is still required before Android claims/sign-off and V1 release.
- Performance: initial 60 FPS reference devices are current **CachyOS desktop** + **Redmi Note 15 5G**. Measurable protocol in `ARCHITECTURE.md` §15.1, tracked in `STATUS.md`: record full config first; 5s warm-up + 60s runs for P1 investigation/dialogue, P2 courtroom/effects, P3 overlays/transitions, P4 import/repair (non-FPS), optional P5 mod/HD; pass = mean FPS ≥59.5, 1% low ≥55 FPS, no frame stall >100 ms, no sustained input/audio stutter per workload/device. No 60 FPS claim without recorded pass results.

## Architecture snapshot (PROPOSED details unless confirmed)

- **Mandatory import pipeline (Phase 2B):** platform picker -> isolated staging job -> source profile validation (format/revision) -> source parser -> format-specific `ResourceExtractors` -> normalized internal content -> validation/manifest/hashes -> atomic promotion to local content store -> ready. Startup checks stored content; gameplay gate closed unless valid. Repair/re-import uses staging and preserves prior valid install on failure. Errors categorized clearly + logs. ROM read-only; temp copy only if Android access needs it, cleaned after. Runtime reads local store only.
- In-app importer lives in GDScript/Godot project; users never need an external tool. `tools/` may hold optional developer analysis utilities. Android extraction performance/worker-vs-incremental strategy decided from measurement.
- **Phase 1 practical work (after approval):** analysis utilities/proof scripts and a minimal Android feasibility probe are acceptable Phase 1 deliverables, not production game code. No project exists yet. Phase 1 output = extraction proof artifacts/commands/results, Android access test/blocker, source-format/feasibility/schema reports.
- **Phase 2A–2D:** 2A project skeleton/tests/settings/input/presentation profiles; 2B content store + validation/parser/extractors for Case 1 + staging/commit/progress/cancel/errors/gate; 2C validation/repair/recovery tests; 2D-Desktop end-to-end desktop proof/export; 2D-Android real-device APK verification (file picking/SAF/content://, import/relaunch/repair, storage).
- **Content layers:** project-owned UI/schema/test data -> locally imported base content (user://) -> language packs (text/fonts/optional future voice) -> enabled visual mods/HD packs by priority. V1 visual mods reject audio/fonts/locale text/scripts/scenes/`.pck`/native resources.
- **App/runtime:** `App` routes startup through content-readiness gate + import/repair UI; `PresentationHost` implements Unified Stage (stage, dialogue bar, overlays/drawers); `GameSession` = pure `RefCounted` controllers (`CaseState`, `ScenarioRunner`, investigation/courtroom, evidence) + `PresentationPort`; no UI nodes in logic.
- **Content schema/import details unresolved until Phase 1:** actual container/index/compression/resource formats; separate extractors; normalized schema; text encodings; image/audio/animation conversion & timing/loops; supported revision validation; French completeness; original save rules/checkpoints; embedded-image text.
- **Localization:** stable IDs, external locale packs, fallback chain -> English, locale metadata (BCP 47/direction/fonts/optional voice), Godot translation/TextServer Advanced, bidi isolation for mixed text, `Control.layout_direction`, licensed font fallback. Early RTL/bidi proof with test strings/fonts; actual Arabic pack post-V1 when supplied.
- **Saves:** semantic state only; six manual slots + rolling autosave + hidden previous-good backup; proposed JSON envelope/hash, temp-write/read-back/atomic rename, corruption report/recovery, one-step migrations; original save points verified in Phase 1.
- **Platform/tests:** thin `PlatformService` for ROM picker/stream, paths, lifecycle, Android back/SAF, imports; local Godot editor/headless tests + exports + real Android APK; no hosted CI required. Reference devices/configs for performance tests as above.
- Directory proposal: `src/core/import/` for importer/parser/extractors/validator; `src/core/{content,loc,mods,saves}`; tests use synthetic/project-owned fixtures only; local analysis/extracted/ROM/save/build/signing material ignored in `.gitignore` once created.

## Files and references

- `docs/ARCHITECTURE.md` — final draft for approval; confirmed requirements, proposed systems, D-01..D-18, §15.1 performance protocol, §19 open questions/risks/phase gates.
- `docs/STATUS.md` — evidence log, blockers, performance plan, Phase 0–8 roadmap incl. Phase 2A–2D, next actions.
- `docs/MEMORY.md` — this handoff.
- ROM stays untouched in project root.

## Milestones / status

- Discovery, Rounds 1–2, environment/Godot check, doc refinement: done and recorded.
- No implementation milestones started. Next gate: approval of refined architecture/roadmap, which authorizes **Phase 1 only**.
- After Phase 1 exit criteria met + separate authorization: Phase 2A; then 2B, 2C, 2D-Desktop/2D-Android independently gated; then Phases 3–7, each separately authorized; Phase 8 Arabic post-V1.

## Open technical questions / blockers

- ROM formats/compression/resource families; supported-revision validation; any necessity for another region/revision; French completeness; embedded text; original save rules/checkpoints/timing/loops/interruption.
- Practical extraction proof for Case 1 scripts/dialogue, text, images/sprites, audio, animations/timing must be produced; unproven.
- Android native file picking/SAF/`content://` URI reading/test on real device must be run in Phase 1; current shell has no JDK/adb/SDK in PATH; user-reported APK not located/verified. If real-device testing unavailable, record blocker.
- Android GDScript extraction performance/memory/storage; worker vs incremental design; Android filesystem atomic rename/backup behavior; export templates/signing.
- Actual hardware/OS/display configs of CachyOS desktop and Redmi Note 15 5G not recorded; no performance claims yet.
- Schema/versioning/repair triggers; final media conversions; HD/mod limits/filter metadata; aspect layouts/base canvas; save payload; locale file format.
- Risks/mitigations in `ARCHITECTURE.md` §19.2. Main risks: extraction complexity, Android import performance/access/toolchain, schema churn, copyright leakage, save corruption, RTL/bidi, fidelity drift, malformed mods, version mismatch, performance, scope pressure.

## Immediate next steps

1. Await explicit user approval of refined architecture and roadmap (Phase 1 only) or revisions. Do not implement.
2. After approval: record approval and begin **Phase 1 only** — practical reproducible Case 1 extraction proof + early real-device Android file-access test + source-format/schema/feasibility reports. Record blockers if real-device testing unavailable.
3. After Phase 1 exit criteria are independently verified in `STATUS.md`, request separate explicit authorization for Phase 2A. Do not start 2A–2D or later phases without it.
