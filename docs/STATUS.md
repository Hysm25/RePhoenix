# Project Status

> Last updated: 2026-12-18
> Current phase: **Phase 0 — Discovery complete; refined architecture and roadmap submitted for approval.**
> Gate: **Implementation is NOT approved.** Explicit approval of the architecture and roadmap authorizes **Phase 1 only**. Every later phase/sub-milestone requires its exit criteria to be independently met and separate explicit user authorization before implementation begins. Until then, do not create the Godot project, write gameplay/runtime code, extract ROM content, or install dependencies.

## Overall progress

| Area | Status | Evidence / note |
|---|---|---|
| Workspace inspection | VERIFIED | One ROM plus the three discovery docs; no project/extraction code. |
| Source file identity metadata | VERIFIED | Size, SHA-256, and header fields read directly from ROM on 2026-12-18. |
| Documentation scaffold | VERIFIED | `docs/` contains exactly `ARCHITECTURE.md`, `STATUS.md`, `MEMORY.md`. |
| Interview Round 1 | VERIFIED | Answers received 2026-12-18 and recorded as CONFIRMED in all three docs. |
| Interview Round 2 | VERIFIED | Answers received 2026-12-18 and recorded as CONFIRMED in all three docs. |
| Godot availability check | VERIFIED | `godot --version` reports `4.7.1.stable.fedora.a13da4feb` at `/usr/sbin/godot`. |
| Final architecture/roadmap refinement | VERIFIED | Docs updated for extraction proof, Android access test, Phase 2A–2D split, reference devices/performance protocol, and approval boundary. |
| Architecture and roadmap approval | BLOCKED | User decision pending; approval will authorize Phase 1 only. |
| Initial reference devices | VERIFIED (identity only) | Current CachyOS desktop and Redmi Note 15 5G designated. Actual hardware/OS/display configurations are not yet recorded. |
| Phase 1 practical extraction proof | TODO | Not started; requires approval. Must be practical/reproducible, not a report only. |
| Phase 1 Android file-access test | BLOCKED | Not started; requires approval plus real Android device/export tooling. Test: native file picking, SAF, `content://` URI handling, reading a selected ROM from device storage. |
| Android toolchain / APK verification | BLOCKED | No JDK/adb/sdkmanager/gradle in current shell PATH; export templates/signing not verified; no APK found in workspace, though user reports one is available for testing. |
| Godot project setup / later phases | TODO | Phase 2A onward; not authorized until Phase 1 exit criteria are met and user separately authorizes. |

## Completed tasks

- Inspected `/root/Codes/RePhoenix`; found only the source ROM before docs were created. `docs/` now contains exactly the three required Markdown files.
- Recorded ROM identity without modifying the file:
  - Size 67,108,864 bytes; SHA-256 `dd29f09fa7ea8aa1f5e40dc5498c9e2b0b42ed1f71f882ac64b454e56dc68182`.
  - Header `PHOENIX WRIG`, game code `AGYP`, maker `08`, version `0`, capacity `0x09` = 64 MiB, region `0x00`, unit/device `0x00`.
  - Recomputed logo CRC16 `0xCF56` and header CRC16 `0x0744` match stored fields (internal consistency only).
- Verified `/usr/sbin/godot` reports `4.7.1.stable.fedora.a13da4feb`.
- Created and updated exactly three foundational docs in `docs/`.
- **Round 1 decisions recorded as CONFIRMED:** EU En/Fr source baseline/read-only analysis; public code/no assets; all five cases with Case 1 slice; Arabic full future target with early localization infrastructure; fidelity-first modernization; latest stable Godot 4 pinned at implementation start; Unified Stage and uncropped aspect-preserving art; new save format with slots/autosave/atomic writes/migrations.
- **Round 2 decisions recorded as CONFIRMED:**
  - Mandatory in-app `.nds` import on Android and desktop with consistent UX. Validate ROM/revision, parse/extract locally, organize internal content, validate, report errors clearly, store locally, gate gameplay on success. No external content-pack builder. One-time import with repair/re-import; ROM unchanged and not redistributed; formats investigated before parser/schema finalization; no generic-extraction assumption.
  - Arabic delivered later as a complete language pack after verified translation + licensed fonts; RTL/shaping tested early; French if source analysis confirms; original voice/audio default across languages; optional localized voice packs later if supplied.
  - Android direct touch (tap dialogue/hotspots, contextual buttons, no permanent virtual D-pad); Windows/Linux full keyboard/mouse and full gamepad navigation for gameplay and menus.
  - Visual defaults: nearest-neighbor original pixel art, aspect-preserving containment, integer scaling where practical, optional smoothing/CRT off by default, themed/ambient framing, HD filter metadata.
  - V1 mods visual-only; audio/fonts/localized text outside V1 mod scope; layout/theme mods deferred; HD packs reuse logical IDs at higher resolution; declarative/validated/no scripts.
  - Saves: six manual slots, one dedicated rolling autosave slot, hidden previous-good backup for corruption recovery, versioned/atomic/migratable, manual save anywhere original rules permit (verify).
  - Android 10+ minimum; Windows/Linux x86_64; stable 60 FPS target. Godot editor/local test/export workflow primary; no hosted CI required for V1; local reproducible instructions; Android APK real-device testing; verify toolchain before assuming support.
  - Reference devices: current CachyOS desktop (desktop) and Redmi Note 15 5G (Android); configurations to be recorded before any FPS claim.
- **Refinement applied without changing confirmed scope/architecture:**
  - Phase 1 requires a practical, reproducible extraction proof for representative Case 1 resources: scripts/dialogue, text, images/sprites, audio, and animations/timing. A theoretical report alone is insufficient.
  - Phase 1 includes an early real-device Android test for native file picking, Storage Access Framework, `content://` URI handling, and reading a selected ROM from device storage; blockers are recorded if unavailable.
  - Phase 2 split into independently verifiable **2A Foundation**, **2B Content Store and Import**, **2C Validation/Repair/Recovery**, and **2D Desktop/Android Verification**; desktop work is not blocked by Android toolchain issues.
  - 60 FPS performance protocol defined with measurable workloads/criteria; CachyOS desktop and Redmi Note 15 5G are initial reference devices; actual configurations must be recorded before claiming success.
  - Approval boundary: approval authorizes Phase 1 only; later phases need their exit criteria met and separate explicit user authorization.
- Finalized `ARCHITECTURE.md` and roadmap for approval, with unresolved technical items/risks assigned to phases.
- No ROM bytes modified; no extraction performed; no Godot project created; no dependencies installed; no gameplay code written.

## In-progress tasks

- **Architecture/roadmap approval:** refined final draft presented; awaiting explicit user decision.
- **Pre-implementation planning only:** Phase 1 tasks and gates are defined, not started.

## Pending tasks

- Receive explicit approval (or revision requests) for the refined architecture and roadmap. Approval authorizes **Phase 1 only**.
- **Phase 1 (only after approval):**
  - Produce practical, reproducible extraction proof for representative Case 1 scripts/dialogue, text, images/sprites, audio, and animations/timing, recording inputs, commands, outputs, results.
  - Run early Android test for native file picking, SAF, `content://` URI handling, and reading a selected ROM from device storage using a minimal standalone feasibility probe (not production game code); record blockers if real-device testing is unavailable.
  - Investigate actual ROM formats/relationships, revision validation, original save rules, French content, timing/audio behavior; deliver source-format report, schema proposal, import feasibility/performance/storage estimates, and updated risks.
- Request separate explicit user authorization for **Phase 2A** after Phase 1 exit criteria are met and verified; then proceed only through the remaining gated sub-milestones.
- **Phase 2A–2D:** Foundation; Content Store and Import; Validation/Repair/Recovery; Desktop/Android verification (two independent tracks).
- **Phases 3–7:** Case 1 investigation slice; Case 1 courtroom slice; slice hardening; full-game content across all five cases; V1 release hardening.
- **Post-V1 (Phase 8):** Arabic complete language pack once verified text and licensed fonts are supplied; optional localized voice packs later if supplied.

## Blocked tasks

| Task | Blocker |
|---|---|
| Any implementation (project, code, extraction, dependency install) | Refined architecture and roadmap approval outstanding. |
| Phase 1 implementation | User approval of architecture/roadmap (authorizes Phase 1 only). |
| Phase 1 Android file-access test | Approval plus real Android device and working build/export path; toolchain unverified. If unavailable, record blocker; desktop cannot substitute. |
| Phase 2A+ (including 2A–2D and later phases) | Phase 1 exit criteria met + separate explicit user authorization; each later phase also needs its own prior exit criteria met + authorization. |
| Pinned engine/export verification | Phase 2A; Godot is installed, but matching Android export templates and local JDK/SDK/adb setup are unverified. |
| In-app ROM import implementation | Phase 2B; requires approved design + Phase 1 format/extraction evidence; no parser assumptions permitted. |
| Performance verification | Performance tests are Phase 5 (and relevant slice hardening); gate closed, reference device configurations not yet recorded. |
| Case 1 vertical slice and later milestones | Approval boundary + prior phase exit criteria + separate authorization. |

## Build and test results

- **Build:** none run — no project exists. Only `godot --version` was executed on the installed engine.
- **Automated tests:** none run — no code or test harness exists.
- **Content validation / extraction proof:** none run. Phase 1 proof is required and not yet started.
- **Android file-access test:** none run; real-device toolchain/device availability unverified.
- **Android APK:** user reports an APK is available for practical testing; not independently verified in this session and no APK found in the project workspace.
- **Performance:** none run. No 60 FPS claim is made. Reference device configurations are not yet recorded.
- **Test status:** no product functionality is claimed VERIFIED. VERIFIED above covers only inspection, documentation presence, recorded user decisions, engine version check, and reference-device designation.

## Known bugs and limitations

- No implementation exists; intentional gate.
- Actual ROM container/resource formats, extraction methods, internal schema, timing/audio behavior, original save restrictions, French completeness, and Android import feasibility are unknown until Phase 1. No practical extraction proof exists yet.
- ROM authenticity/exact revision is not independently validated; header CRCs are internal-consistency checks only.
- Android toolchain is not verified in the current environment; JDK/adb/SDK/gradle were not found in shell PATH. Android file picking/SAF/`content://` reading and import are untested on device.
- User-reported test APK location/setup is undocumented; export templates and signing setup need verification.
- Reference devices are designated, but their actual hardware/OS/display configurations have not been recorded; no performance claim can be made yet.
- No Git repository or `.gitignore` exists yet; will be added only after approval.
- Architecture/roadmap are refined final drafts awaiting approval; no later phase is authorized.

## Performance verification plan (not yet run)

Protocol details and thresholds are in `ARCHITECTURE.md` §15.1. Reference devices: **current CachyOS desktop** and **Redmi Note 15 5G**.

| Test | Workload | Measurements | Acceptance / use | Status |
|---|---|---|---|---|
| P1 | Investigation/dialogue (Case 1 slice; later representative full-game scenes) | 60s measured after 5s warm-up: mean FPS, 1% low, frame-time percentiles, max stall, memory | Mean FPS ≥ 59.5; 1% low ≥ 55 FPS; no frame stall > 100 ms; no sustained input/audio stutter | TODO |
| P2 | Courtroom testimony/cross-examination with press/present, objection/penalty effects, transitions | Same | Same | TODO |
| P3 | Court Record/evidence/profiles drawers, menus, transitions, most effect-heavy approved sequence | Same | Same | TODO |
| P4 | Import/repair of selected user ROM (non-FPS) | Per-stage wall-clock time, peak RAM, scratch/committed storage, cancel/error behavior | Report actual results; no 60 FPS criterion | TODO |
| P5 | Heaviest supported V1 visual mod/HD combination under P1–P3 (if 60 FPS is claimed for that configuration) | Same as P1–P3 | Same as P1–P3; otherwise report as unclaimed | TODO |

- **Configuration record required before any accepted run:** CPU, GPU, RAM; OS/build/kernel; display resolution/refresh/scaling; Godot version/build, renderer, export/build type; vsync/frame cap; power/thermal mode; build identity; display profile/aspect. For Redmi Note 15 5G also record Android build and battery/thermal state.
- A result on one device never substitutes for the other; unavailable device/toolchain is recorded as BLOCKED, not inferred.

## Finalized development roadmap (for approval)

**Approval boundary:** explicit approval of the architecture and this roadmap authorizes **Phase 1 only**. Every subsequent phase/sub-milestone (2A, 2B, 2C, 2D, 3–8) must independently satisfy its exit criteria and receive separate explicit user authorization before implementation begins. Local Godot editor/CLI tests and local exports remain the primary workflow; no hosted CI is required for V1.

**Phase 2D note:** 2D-Desktop and 2D-Android are separate verification tracks. 2A–2C and 2D-Desktop must not be blocked by Android toolchain issues. 2D-Desktop completion clears the desktop verification prerequisite for Phase 3; Phase 3 still requires separate explicit user authorization. 2D-Android runs when tooling/device are available, is recorded as a blocker if not, and must be completed before Android claims/sign-off and V1 release.

| Phase | Scope | Exit criteria | Status |
|---|---|---|---|
| 0. Discovery and approval | Two interview rounds complete; refined final architecture and roadmap | User explicitly approves architecture + roadmap (authorizes Phase 1 only) | BLOCKED (awaiting approval) |
| 1. Source analysis and practical extraction proof | Read-only analysis of user-supplied EU ROM: formats/relationships, revision validation, French check, original save rules/timing; draft schema; extraction proof for representative Case 1 resources; early real-device Android file-access test via a minimal standalone feasibility probe (not production game code); feasibility/performance/storage estimates | **Practical reproducible proof** (not report only): representative Case 1 scripts/dialogue, text, images/sprites, audio, and animations/timing extracted with recorded inputs/commands/outputs; **real Android test** of native file picking, SAF, `content://` URI handling, and reading a selected ROM from device storage, or documented blocker if unavailable; source-format report; supported revision profile; save rules/checkpoints; schema proposal/validation strategy; import estimates; risks updated | TODO (blocked by approval) |
| 2A. Foundation | Pin Godot version; project skeleton; local editor/headless test runner; settings; input actions; presentation profile skeleton/basic shell | Godot project opens/runs; local tests pass in editor/headless; basic settings/input profiles verified on desktop; reproducible local steps documented. No Android toolchain required | TODO |
| 2B. Content Store and Import | Local content store + manifests; source validator/parser; format-specific extractors for Case 1 content; staging/atomic commit; import UI progress/cancel/errors; gameplay readiness gate | Local desktop tests pass; valid user ROM imports/extracts/validates/commits locally; invalid/wrong-revision ROM rejected clearly; relaunch skips re-import; cancel/failure leaves no partial live content; reproducible commands documented. No Android toolchain required | TODO |
| 2C. Validation/Repair/Recovery | Imported-content validation; corrupt/incompatible detection; repair/re-import; interrupted-job recovery preserving prior valid install; validation tests/fixtures | Automated tests cover corrupt/incompatible/missing content, failed/cancelled jobs, repair/re-import, and preservation of prior valid install; desktop verification passes. No Android toolchain required | TODO |
| 2D. Desktop / Android Verification | Two independent tracks. **2D-Desktop:** end-to-end import/cancel/error/repair/relaunch + reproducible local desktop test/export. **2D-Android:** real Android 10+ APK/device test of ROM selection via picker/SAF/`content://`, import/relaunch/repair/error behaviour, storage/atomicity, local export | **2D-Desktop:** all end-to-end desktop checks and export pass and are recorded. **2D-Android:** same flow verified on real Android 10+ device with build/config recorded; if unavailable, record blocker. 2D-Android must finish before Android claims/sign-off; desktop work is not blocked by it | TODO |
| 3. Case 1 vertical slice — investigation | Scenario/dialogue runner; investigation (examine/talk/move/present); evidence acquisition; court-record UI; localization infrastructure from start; save/load base; RTL/bidi proof with synthetic/test content + licensed test fonts | Prior gate met + separate authorization. Case 1 opening investigation playable from in-app imported content; automated logic/flow tests pass; save round-trip and source-ordered text verified; RTL proof verified | TODO |
| 4. Case 1 vertical slice — courtroom | Testimony playback; cross-examination; press; present evidence; structured contradiction/penalty logic; court-record presentation; verdict flow | Prior gate met + separate authorization. Case 1 trial playable through verdict; penalty/retry, press, present, contradiction paths covered by tests and manual checks | TODO |
| 5. Slice hardening | Six manual slots + rolling autosave + hidden backup + atomic-write/corruption tests; migration fixtures; keyboard/mouse/gamepad/touch; 16:9/16:10/4:3 layouts; visual defaults/ambient framing; visual-only mod/HD pack validation + conflict tests; audio settings; Android real-device import/repair/save tests; **§15.1 performance protocol** | Prior gate met + separate authorization. Case 1 passes agreed desktop/Android/display-profile/input matrix; save/import/repair/mod/HD/localization/content validations pass; P1–P3 pass on **both CachyOS desktop and Redmi Note 15 5G** with actual configurations recorded; P4 metrics recorded; local builds reproducible; 2D-Android complete | TODO |
| 6. Full-game content and systems | Remaining cases incl. *Rise from the Ashes*; full in-app extraction for all required assets/formats; complete dialogue/scripts, art, audio, animations, menus/extras; English + French when source verified; full V1 visual mod/HD support; content validation/regression coverage | Prior gate met + separate authorization. All five cases completable from a single user import; all required extracted content validated; English/French (if verified) complete; no release-blocking gameplay/system defects | TODO |
| 7. V1 release hardening | Performance/accessibility/polish; complete save migration/corruption recovery checks; HD/mod compatibility; local export/signing documentation and builds for Windows x86_64, Linux x86_64, Android 10+ APK; license/asset hygiene audit; all docs current | Prior gate met + separate authorization. Release checklist passes on all three platforms with real builds and recorded configs; reproducible local test/export steps documented; licensing audit passes; no release-blocking defects | TODO |
| 8. Arabic language pack release (post-V1) | Complete Arabic text supplied/verified; licensed fonts; optional localized voice packs only if properly supplied/approved; language pack packaging/validation/installation; RTL/bidi/shaping/font-fallback QA across all cases/UI | Prior gate met + separate authorization. Complete Arabic pack installed/validated across all player-facing text; RTL/bidi/shaping compliance verified on desktop and Android; original audio default intact; released for all platforms | TODO |

## Next concrete actions

1. User reviews the refined `ARCHITECTURE.md` and roadmap above and gives explicit approval or revision requests. Approval authorizes **Phase 1 only**.
2. After approval: record approval in docs and begin Phase 1 in small verifiable steps — practical Case 1 extraction proof and early Android file-access test; record blockers if real-device testing is unavailable.
3. After Phase 1 exit criteria are met, report actual evidence/results here and request separate explicit authorization for Phase 2A. Do not proceed to Phase 2A or later phases before authorization.
