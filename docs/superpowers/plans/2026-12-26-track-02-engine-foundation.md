# Track 2 — Engine Foundation, Settings Matrix v2, Asset & Save Architecture

Spec: `../specs/2026-12-25-grand-upgrade-design.md` §8 (Track 2), §9, §6.4.

**Goal:** foundations for Tracks 3–12 without changing gameplay.

**Architecture:** logic lives in pure scripts (no autoload references) so headless
`--script` tests can load them; autoloads and scenes are thin appliers.

## Global constraints
- snake_case, past-tense signals, explicit types on Variant returns.
- v5 saves keep loading; no user file is deleted by the upgrade.
- smoke_test.gd and test_systems.gd stay unchanged.
- No new external dependencies (expanded headless runner instead of GUT).
- No APK build / CI run.

## Tasks (each: failing test → code → green → commit)
1. **Test runner** — `tools/run_tests.sh`: suites in parallel, each with its own
   `XDG_DATA_HOME` so `user://` is never shared or the developer's real one.
2. **Settings Matrix v2** — `scripts/core/settings_matrix.gd` (20 settings, 6 presets,
   sanitize, v1 migration, `derive()` to consumer keys, fixed MSAA mapping),
   `scripts/core/frame_governor.gd` (dynamic resolution, thermal guard, benchmark verdict).
3. **Apply + UI** — `graphics_settings.gd` autoload applies cap/AA/scale/audio/renderer
   override; panel is generated from the matrix; fix the one-argument
   `graphics_changed` connections; DebugOverlay stops forcing Potato.
4. **Save v6** — `scripts/core/save_codec.gd` (gzip `.kingdom`, plain-JSON read, `.bak`),
   `SAVE_VERSION = 6`, `terrain_version`, building instance fields, slots/import/export.
5. **Asset Registry** — `data/catalog/assets.json`, `scripts/core/asset_registry.gd`,
   <50 MB file-size check.
6. **SoA stores** — `scripts/sim/{agent,flora,transport}_store.gd`, `influence_field_grid.gd`.
7. **Engine flags** — Jolt, `scripts/world/jolt_bridge.gd` (Sim→Jolt only), ShaderBaker
   export option; CI test steps; release job installs the Android build template.

## Scope decisions
- Settings whose system does not exist yet (water, sky, textures, terrain detail, glass
  blur, sim depth, offline depth) are stored and shown with the track that will use them.
- Thermal guard is frame-rate based: Godot exposes no Android thermal API.
- Table value "On" for Thermal Auto-Guard = `aggressive`.
- The influence grid is not serialized; it is rebuilt after `Game.state_restored`.

## Outcome and deviations

All seven tasks done; nine headless suites pass. No APK build or CI run.

Fixed along the way: 4× MSAA was applied as 8×; three nodes connected one-argument
handlers to the two-argument `graphics_changed`; the release CI job did not install
the Android build template; DebugOverlay permanently forced Potato on slow frames.

Deviations from the spec:
- Upgraded players keep renderer `auto`, even on Potato. New installs follow the preset.
- The governor's frame goal is what the cap can reach with VSync (40 on 60 Hz is judged as 30).
- Headless export bakes no shaders (pack size identical with the option on or off), so
  ShaderBaker only takes effect when exporting with a Mobile-renderer editor.
- No GUT; `tools/run_tests.sh` instead. The SoA stores, asset registry and Jolt bridge
  are scaffolds that no gameplay reads yet.

Not verified: any Android device (frame rate, DebugOverlay numbers, renderer switch,
Jolt, thermal behaviour) and the edited CI workflow (parsed, never run).
