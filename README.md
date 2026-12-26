# Kingdoms Unfolded

A living medieval kingdom simulation for Android — deep strategy sim + individual NPC lives,
rendered as a 3D world in **Godot 4.7.2 (GDScript)**, with a hybrid AI narrative layer
(local-first, optional cloud LLM providers).

**Status: Phase 6 (Launch — 1.0.0 sideload-ready)** — full Content Bible (40 buildings, 60 tech, ~120 events, 48 missions, 24 traits), Kenney 3D + CC0 adaptive music/SFX, perf gate verified (Mobile + etc2_astc + 4 presets auto-detect, WorkerThreadPool 200/32, MultiMesh <400DC, 30FPS floor, debug_overlay F1). APK ~60MB (<80MB). CI manual-only.

## Folder layout

```
├── project.godot          Engine config (Mobile renderer, Android presets)
├── export_presets.cfg     Android export preset ("Android" → APK)
├── scenes/                Scenes (.tscn, minimal — world is built in code)
├── scripts/
│   ├── core/game.gd       Autoload "Game" — Coordination Engine + save/load
│   ├── world/             main.gd, terrain.gd (seeded worldgen), camera_controller.gd
│   ├── ui/hud.gd          HUD overlay (resource bar, events, next-turn)
│   ├── net/               Narrative provider adapters (Phase 5)
│   └── tests/smoke_test.gd  Headless CE test (runs in CI)
├── assets/                CC0 art packs (tracked in INSTALL_LOG.md)
├── data/saves/            Save files (user:// at runtime; exports go here if saved manually)
├── .github/workflows/     CI: manual-only build + smoke-test (no auto-build on push)
└── INSTALL_LOG.md         Download/install ledger (reversible setup)
```

## Dev workflow (no PC needed)

1. **Edit code on this phone** (Termux: `nano scripts/...`).
2. **Commit locally, batch work** — do NOT push until a whole task is done.
3. **Only build when needed:** Actions tab → "Run workflow", or push a `v...` tag.
4. **Download the artifact** from the Actions run page on your phone browser.
5. Install: `adb install` or open the APK file.

```
phone: write code → git push → GitHub Actions (godot in Docker) → APK artifact → install on phone
```

To trigger a build: push a `v...` tag, or use the **"Run workflow"** button
(Actions tab) — pushes to `main` never trigger a build (cost-saving).

## First-time GitHub setup (one-time)

```bash
git remote add origin https://github.com/YOUR_USER/Kingdoms-Unfolded.git
git branch -M main
git push -u origin main
```

Then open the **Actions** tab → run the workflow → grab the APK from the run page.

## Running tests (headless, anywhere Godot 4.7.2 exists)

`tools/run_tests.sh` runs every suite in parallel, each with a private `user://`.
A single suite: `tools/run_tests.sh test_save`, or directly:

```bash
godot --headless --path . --script res://scripts/tests/smoke_test.gd
```

## Settings and saves

- **Graphics & Performance** (GFX button): 20 settings, six presets (Potato to Max),
  auto-detect and a 3 s benchmark. Settings not yet used name the track that will.
  A renderer change applies after a restart.
- **Saves** are gzip-compressed JSON `.kingdom` files. Older `.json` saves still load
  and are left in place; import accepts both formats.

## Controls

| Action | Touch | Mouse / trackpad |
|---|---|---|
| Move | One-finger drag | Left-drag, WASD, two-finger scroll |
| Zoom | Pinch | Wheel, trackpad pinch |
| Turn | Two-finger twist | Right-drag |
| Tilt | Two fingers up/down | Right-drag |
| Select / place | Tap | Click |
| Position a building | Drag, let go to place | Move, click to place |
| Focus | Double-tap | Double-click |
| Cancel placing | Cancel button | Right-click, Esc |

Tap the compass to face north. Sensitivity and invert options are under the sliders button on the right.

## House rules

- Every download/install is logged in `INSTALL_LOG.md` *before* it happens.
- Build artifacts, keystores and caches are git-ignored; code is the single source of truth.
- No API keys are ever committed (LLM provider keys are enter-the-device settings later).

## Roadmap

Phase 0 Foundations → Living World → The People → Systems → AI Soul → Launch.
Monetization is deferred; this is a personal, polished-hobby project first.