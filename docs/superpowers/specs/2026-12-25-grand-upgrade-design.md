# Kingdoms Unfolded — Grand Upgrade Master Design

> **Status:** In progress. Track 1 accepted ([plan](../plans/2026-12-25-track-01-touch-camera.md)); Track 2 implemented ([plan](../plans/2026-12-26-track-02-engine-foundation.md)), awaiting user sign-off; Tracks 3–12 not started  
> **Date:** 2026-12-25  
> **Approach:** Pure Godot 4.7.2 + Built-in Jolt Physics 3D + Data-Oriented GDScript + Grounded Semi-Realistic Medieval PBR Ecosystem (Approach 1)  
> **Supersedes (for upgrade scope):** Upgrades beyond v1.1.0 described in [docs/GRAND_PLAN.md](../../GRAND_PLAN.md) (keeps historical ADR/CI context valid).

---

## 1. Intent & Why

Turn **Kingdoms Unfolded** from a lightweight, low-poly aggregate kingdom sim (~14 MB assets, capsule NPCs, flat vertex-colored terrain, template offline prose, emoji UI, jittery touch camera) into a **deep, living, visually rich 3D world simulation** where:

- Every landscape feature, building, road, cart, ship, citizen, and **even a single tree** visibly exists in 3D **and** measurably influences surrounding systems (shade, fertility, beauty, noise, smoke, traffic, land value, crime, fire risk, health, wages, happiness, politics).
- Every macro mechanic (economy through governance, law, logistics, health, religion, warfare) operates as a grounded, real-world **real-time** causal system rather than isolated stat counters or magic base production.
- The **offline in-game AI** feels genuinely smart — strategic rival kingdoms on neighboring islands, reactive citizens, diagnostic advisors, and causally grounded storytelling with zero cloud dependency.
- The **UI** feels sleek, modern, aesthetic, tactile, and uncluttered; **touch camera controls** feel effortless on phones and tablets.
- Visuals, models, physics, and simulation depth scale far beyond the old 80 MB ceiling while **remaining smooth (30–40 FPS, decent-high quality) on mid and mid-low Android devices**, and reaching 60 FPS / ultra fidelity on flagship devices through granular user-controllable settings.
- The world starts **strictly Medieval**, but all data schemas, asset hooks, and district simulation fields are designed from day one so a future **gradual, organic era-progression system** can evolve individual buildings, roads, clothing, tools, and vehicles slowly over time instead of snapping eras globally.

We will execute this program **one topic/track at a time**, keeping the game playable and testable after every track.

---

## 2. Locked Decisions & Builder's Calls

### Decisions Confirmed by User
| Area | Locked Decision |
|---|---|
| **Era scope** | Medieval visuals now; schemas/assets/district fields carry gradual era-evolution hooks (`era_tag`, `modernization_progress`, `upgrade_chain`) — never snap-switching eras globally. |
| **Asset & APK size** | No `<80 MB` cap; much larger, richer assets allowed, paired with granular device controls so mid/mid-low devices sustain **30–40 FPS** at decent-high quality (60 FPS on flagship). |
| **Underlying approach** | **Approach 1:** Pure Godot 4.7.2 + Built-in Jolt Physics 3D + Data-Oriented GDScript + CC0 PBR ecosystem (clean seams for optional future Rust `gdext` / local-LLM GDExtension). |
| **Clock authority** | **Real-time simulation is authoritative.** Remove instant `End Turn` button and magic `base_production`; players fast-forward with speed controls (`Pause`, `1×`, `4×`, `12×`, `32×` / skip-to-event). Headless tests step simulated `dt` deterministically. |
| **Rival kingdoms** | **Physically placed rival kingdoms** with their own islands, cities, borders, docks, and armies on the expanded sea map, sending visible trade ships, caravans, and raiding parties toward our island. **Perf rule:** rival islands simulate stat-only / low-detail (no full NPC/field sim) and render lightweight representative LOD visuals only when observed. |
| **Asset hosting & delivery** | **Commit assets directly into git** (no Git LFS / no external CDN fetch in CI; keep every individual file `<50 MB` to stay well under GitHub's 100 MB per-file limit) and ship a **single large debug APK** (`preset.0`). Play Asset Delivery splits remain optional later only for `preset.1` Play Store AABs if base module limits require them. |
| **Battles & sieges** | **Tactical spectator + doctrine/reinforce commands** (keeps touch gestures clean for city-building, no RTS drag-box conflict), with **live-map persistent damage & repair** on the player's actual buildings and walls. |
| **Roads, bridges, walls & props UX** | **Hybrid:** organic desire-paths and auto street-dressing grow around buildings by default, **plus an optional manual draw tool** for major roads, bridges, walls, gates, and plazas. |
| **Canonical art-style lane** | **Grounded semi-realistic medieval PBR** (*Manor Lords*-lite feel). Anchor on **Quaternius + ambientCG / Poly Haven PBR**; **gradually retire** flat Kenney/KayKit tabletop shapes rather than mixing styles. |

### Builder's Calls (Check While Reading — Easy to Override)
- **Hardware floor & renderer fallback:** `Low` (mid-low, 30 FPS) targets ~Snapdragon 680 / Helio G85 + 4 GB RAM; `Balanced` (mid, 30–40 FPS) targets ~Snapdragon 6 Gen 1 / Dimensity 7020 + 6 GB RAM. `min_sdk 24` devices lacking Vulkan 1.1 auto-fall back to `gl_compatibility` (with restart prompt when switched manually). `ShaderBaker` targets Vulkan Mobile.
- **Jolt Physics 3D role:** Strictly **one-way (`Sim → Jolt`) visual/secondary feedback** — deterministic sim math decides hits, timber yield, erosion, and road blockage so `Potato` and `Ultra` play identically and headless CI tests stay deterministic.
- **Save v6 & v5 migration:** Gzipped-JSON `.kingdom` format (with plain-JSON import fallback and recomputed `InfluenceFieldGrid` on load) so saves stay compact on mobile flash while preserving portability. v5 saves load with a `terrain_version: 1` legacy heightmap flag so existing villages never end up underwater.
- **Peak scale & `territory_size`:** `territory_size` (`small`/`medium`/`large`/`huge`) drives **both** physical main-island scale (`768 m` / `1,024 m` / `1,280 m` / `1,536 m`) and starting cap/land. Active LOD-tiered visual agents target `~1,500–3,000` (preset-capped), with smooth district aggregation supporting towns up to `10,000+` logical population.
- **Missing buildings & starter village:** Expand `data/catalog/buildings.json` from 40 → **~58 entries** (adding `tannery`, `smelter`, `kiln`, `slaughterhouse`, `mine`, `quarry`, `weaver`, `tailor`, `carpenter`, `well`, `aqueduct`, `prison`, `university`, `apothecary`, `chandler`, `bank`, `mint`, `ferry_pier`) and convert Royal Keep courtyard cottages, farm, windmill, and market stalls from decorative props into **real simulated, staffed buildings from turn 0**.
- **Existing `Ancient`/`Renaissance`/`Custom` eras & `Autocracy`:** Keep start-screen options and existing scenarios selectable using Medieval visuals + mechanical/starting-tech modifiers (labeled with a subtle note that era-specific models arrive in future Era Progression updates), and retain **`Autocracy`** as a **6th government form** alongside Feudal Monarchy, Merchant Republic, Theocracy, Oligarchy, and Tribal Council.
- **Real-time calendar pacing:** Retune `scripts/core/time_clock.gd` from 90 real s/day (45 min/month!) to a playable default (e.g., `1× = 12 s/day`, `4× = 3 s/day`, `12× = 1 s/day`, `32× = 0.375 s/day`, plus skip-to-event fast-step) configurable in settings, with monthly macro settlement snapshots (taxes, interest, rents, ledger reports, era progress) firing automatically as each simulated month completes.

---

## 3. Goals, Non-Goals & Anti-Goals

### Goals
- **Cohesive semi-realistic PBR 3D medieval world:** Modular PBR buildings, articulated animated NPCs, carts/boats/livestock, multi-species wind-animated flora, expanded archipelago sea map with player main island + rival islands + rivers/lakes/beaches/cliffs, dynamic sky & layered clouds, realistic water, roads/bridges/walls, and dense ambient particles.
- **Physicalized secondary realism:** Built-in **Jolt Physics 3D** powering carts/wagons, falling timber, siege/projectiles, rubble, water bobbing, and dynamic clutter scaled by a physics fidelity setting.
- **Spatial causality ("everything affects everything"):** Multi-layer grid influence fields + adjacency/radius rules + road/path routing linking micro entities to macro kingdom state.
- **Real-time grounded mechanics:** Real starter village economy (no magic `base_production`), local stockpiles, hauling logistics, markets/prices/wages/inflation/banking/guilds, taxes/edicts/courts/corruption/crime/policing, sanitation/health/disease, faith/education, and live-map supply/siege warfare.
- **Deep individual NPCs:** All ~58 building types staffed with real needs, wallets, households, ownership, schedules, pathing, gossip, mood, illness, protest, crime, migration, aging, and memory.
- **Smart offline AI:** Rival kingdom HTN/GOAP + utility planners (lightweight stat-only simulation for rival islands), municipal advisor diagnostics, NPC social/rumor inference, and entity-grounded causal chronicle generation replacing flat templates in `scripts/net/local_engine.gd`.
- **Sleek modern UI + effortless touch camera:** Vector iconography, custom typography, frosted glassmorphic styling (with fast mobile fallback), bottom sheets, live heatmap overlays, inspector breakdowns, and a rock-solid gesture state machine for touch & mouse.
- **Scalable performance & asset budget:** ~250–600 MB+ total committed asset target (all individual files `<50 MB`), 18+ independent graphics/sim/physics/AI settings, targeting **30–40 FPS at decent-high look on mid/mid-low Android** and 60 FPS on flagship hardware.
- **Era-evolution readiness:** Every buildable, road segment, vehicle, tool, prop, and NPC outfit supports `era_tag`, `modernization_tier`, `transition_months`, and `upgrade_chain` hooks for gradual future modernization.

### Non-Goals (for this Grand Upgrade cycle)
- **No modern-era content yet** (cars, asphalt, skyscrapers, factories) — architecture hooks only; visible content remains Medieval.
- **No global "snap to next era" button** — future era transitions must be gradual/local.
- **No player-commanded RTS box-select combat** — battles use tactical spectator + doctrine/reinforce commands.
- **No full-detail NPC/field simulation on rival islands** — rivals stay stat-only / lightweight except for dispatched ships/caravans/raiders and lazy visual previews when observed.
- **No bundled on-device LLM weights** in the core app (clean adapter seam left for optional user-downloaded GGUF/llama.cpp GDExtension later).
- **No multiplayer / live-service backend** — single-player offline-first remains canonical.
- **No auto-triggered CI builds on push** — `.github/workflows/build.yml` stays manual-only per `AGENTS.md`.

### Anti-Goals (failures even if code technically works)
- Pretty screenshots that drop mid-range Android devices below 30 FPS, stutter on camera pan, or overheat in 5 minutes.
- Rival island simulation stealing CPU/memory budget from the player's main island.
- Two diverging economies (real-time carts vs. disconnected magic monthly numbers).
- "Deep simulation" that is invisible to players or disconnected from the 3D scene.
- Sliders that only tweak labels without real GPU/CPU/memory savings on low/mid devices.
- Mixing flat tabletop toys with semi-realistic PBR assets in the same frame.
- Unlicensed assets or breaking existing `SAVE_VERSION = 5` saves without migration.

---

## 4. Constraints

- **Engine:** Godot **4.7.2** (GDScript), keeping `barichello/godot-ci:4.7.2` headless tests and Android export working.
- **Rendering API:** `mobile` (Vulkan Mobile) default; `gl_compatibility` fallback for older/non-Vulkan `min_sdk 24` devices; optional `forward_plus` deferred only for showcase/desktop builds.
- **Physics:** Built-in **Jolt Physics 3D** (native in Godot 4.7, thread-safe), strictly `Sim → Jolt` secondary feedback.
- **Texture compression & shader prep:** `etc2_astc` + mipmaps; Godot **ShaderBaker** enabled for Vulkan Mobile export.
- **Git & APK size:** Assets committed directly to git — **every individual asset file must be `<50 MB`** (compressed OGG/ASTC-friendly PNG/KTX/GLB) so GitHub never rejects a push. Single debug APK in `preset.0` (`use_gradle_build=false` unless APK limits require Gradle packaging; verify Android APK install limit & zip64 behavior when crossing ~1 GB). Optional Play Asset Delivery splits reserved for `preset.1` Play Store AAB only.
- **Code conventions:** `snake_case`, past-tense signals, explicit types on `Variant` returns (CI enforces warnings-as-errors for `INFERENCE_ON_VARIANT`).
- **Asset/package tracking:** Every external pack, font, addon, or tool must be **CC0 / MIT / SIL OFL / Apache-2.0** (or CC-BY with credit) and logged in `INSTALL_LOG.md` *before* downloading/installing.
- **CI cost saving:** Manual-only (`workflow_dispatch` + `v*` tags); commit locally in clean batches; never push until a track finishes.
- **CI test contract updates:** Existing `smoke_test.gd` (which previously asserted `20× advance()` with 0 buildings & magic `food: 120`) and `test_systems.gd` (`tax_rate() == 0.0`) remain intact through Track 7 and are explicitly updated in **Track 8** to instantiate the real starter village and fast-forward real-time `sim_step(dt)` deterministically.
- **Offline-first:** Zero required internet connectivity; cloud narrative adapters (`Gemini`, `OpenAI`, `Ollama`) remain strictly optional.

---

## 5. Approaches Considered

| Approach | Summary | Trade-offs | Decision |
|---|---|---|---|
| **1. Pure Godot 4.7.2 + Built-in Jolt + Data-Oriented GDScript + Grounded CC0 PBR Ecosystem** | Godot 4.7.2 (`Mobile` Vulkan default + `Compatibility` fallback). Built-in Jolt 3D (`Sim → Jolt`). Chunked procedural archipelago terrain, PBR texture-array splat/water/cloud/wind shaders, MultiMesh/VAT/HLOD instancing, SoA packed-array simulation + spatial influence grids on `WorkerThreadPool`, Quaternius + ambientCG/Poly Haven semi-realistic PBR assets (gradually retiring Kenney), custom SVG/font modern UI, and HTN/GOAP + causal narrative offline AI. | Fastest iteration, zero Android NDK cross-compile risk in `barichello/godot-ci:4.7.2`, full headless CI compatibility, easily hits 30–40 FPS on mid/mid-low Android at strong visual quality with ~250–600 MB assets. Peak raw active entity count lower than compiled Rust/C++ (~1,500–3,000 active visual agents + district aggregation to 10k+). | **Picked by user** |
| **2. Hybrid Godot 4.7.2 + Rust (`gdext`) / C++ Sim Core + Optional Local LLM GDExtension** | Same visual layer as #1, plus native Rust/C++ extension for influence grids, flow fields, traffic, economics, and 10k+ NPCs, plus optional GGUF/llama.cpp plugin. | 10×–30× raw sim throughput and on-device LLM prose, *but* requires cross-compiling `.so` binaries for `arm64-v8a`, `x86_64`, and `linux` in CI. Held as a **clean escape hatch** if profiling shows GDScript bottlenecking. | Deferred (escape hatch) |
| **3. Desktop `Forward+`-First + `Terrain3D` + Full Per-Entity Physics** | Re-target around `Forward+` lighting, volumetric fog/clouds, pre-sculpted `Terrain3D` maps, and full rigid/skeletal physics. | Strongest top-end desktop screenshots, *but* punishes mobile tile GPUs and weakens seeded procedural archipelago generation. | Rejected |

---

## 6. Target Architecture

```text
┌────────────────────────────────────────────────────────────────────────────┐
│  PRESENTATION LAYER (GPU-driven, scalable by Settings Matrix)              │
│  • Sleek Modern UI (SVG icons, custom fonts, frosted panels, heatmaps)     │
│  • Gesture Camera Controller (RTS pan, pinch-anchor zoom, twist, inertia)  │
│  • Terrain Splat + Water + Layered Cloud Dome + Dynamic Sky + Particles    │
│  • Player Island: LOD0/1/2 Buildings · VAT/Skeletal NPCs · Wind Flora      │
│  • Rival Islands: Lazy low-detail proxy meshes/banners when camera nears   │
├────────────────────────────────────────────────────────────────────────────┤
│  WORLD & CAUSALITY LAYER (main island only; dirty-rect updates, threaded)  │
│  • ArchipelagoMap (main island + distant rival islands + sea lanes)        │
│  • InfluenceFieldGrid (SoA PackedFloat32Array layers, 64²–256² res)        │
│  • TransportGraph (dirt/cobble/bridge/dock splines, congestion, sea lanes) │
│  • EcologyStore (trees, regrowth, crops, soil fertility, wildlife herds)   │
├────────────────────────────────────────────────────────────────────────────┤
│  REAL-TIME SIMULATION LAYER (single authoritative real-time clock)         │
│  • Macro CE Settlement (monthly snapshots of ledger, interest, era tick)   │
│  • Micro WC (SoA AgentStore, households, hauling carts/boats, schedules)   │
│  • Rival Kingdom LiteSim (stat-only macro pools, fleet/raid dispatches)    │
│  • Physics Bridge (Sim → Jolt 3D visual/secondary only, camera-cullable)   │
│  • Era & Modernization Tracker (per-tile/building/outfit transition state) │
├────────────────────────────────────────────────────────────────────────────┤
│  OFFLINE AI & NARRATIVE LAYER (never blocks, 0 cloud requirement)          │
│  • Rival Kingdom AI (Utility + HTN/GOAP planner + memory graph)            │
│  • Advisor & Municipal AI (causal bottleneck diagnosis + recommendations)  │
│  • NPC Social AI (gossip propagation, opinion shifts, protests, crime)     │
│  • Causal Chronicle Engine (grounded grammar citing real entities/places)  │
│  • Optional Cloud / Future Local-LLM Provider Seam (Gemini/OpenAI/Ollama)  │
├────────────────────────────────────────────────────────────────────────────┤
│  PERSISTENCE & ASSET LAYER                                                 │
│  • Save v6 (gzipped-JSON .kingdom + plain-JSON fallback + v5 legacy flag)  │
│  • Asset Registry (logical IDs → LOD0/1/2, ORM PBR maps, era variants)     │
│  • Telemetry & Perf Guard (FPS, draw calls, VRAM, sim ms, thermal cap)     │
└────────────────────────────────────────────────────────────────────────────┘
```

### Key Architectural Patterns
1. **Single Authoritative Real-Time Clock:** `TimeClock` advances `sim_dt` scaled by speed (`Pause`, `1×`, `4×`, `12×`, `32×`). Hauling carts, builders, crop growth, births/deaths, illness, fire spread, and rival fleets execute continuously in real time. Monthly boundary hooks run **ledger settlement** (taxes, interest, rents, chronicle digest, rival macro step) — zero teleporting goods and zero magic `base_production`. Headless tests call `sim_step(dt)` in a tight deterministic loop.
2. **Asymmetric Main-vs-Rival Budgeting:** Only the **player's main island** allocates an `InfluenceFieldGrid`, `FloraStore`, and individual `AgentStore` NPCs. Rival islands occupy real coordinates across the surrounding sea with lightweight height/silhouette meshes (generated lazily / ultra-low-poly when within camera view or clicked to observe) and run **O(1) stat-only macro dicts** (`power`, `treasury`, `food`, `army`, `relations`, `active_fleets`), keeping total CPU overhead `<0.1 ms/frame` per rival.
3. **Structure-of-Arrays (SoA) Core:** Agents, trees, road edges, and carts live in flat `Packed*Array` pools indexed by integer handles inside pure GDScript stores (`AgentStore`, `FloraStore`, `TransportStore`), with zero `Node3D` overhead per entity. Scene nodes / `MultiMesh` instances are pure visual projections synced within camera/LOD range.
4. **Gradual Era-Progression Data Contract (built now, expanded later):**
   Every catalog item (`buildings.json`, `roads`, `units.json`, `vehicles`, `props`, `outfits`) carries safe defaults:
   ```json
   {
     "era_tag": "medieval_early",
     "modernization_tier": 1,
     "style_variants": ["timber_thatch", "plaster_slate", "stone_gable"],
     "upgrade_chain": { "next_id": "", "min_district_modernity": 0.0, "wealth_req": 0.0, "road_tier_req": 0 },
     "transition_months": 12
   }
   ```
   Every placed entity stores `modernization_progress: float` (0..1), `visual_variant: int`, `damage_ratio: float` (0..1), and `wear_condition: float` (0..1).
5. **Clean Escape Hatch for Native Core / Local LLM:**
   `InfluenceFieldGrid`, `TransportGraph`, and `AgentStore` expose narrow APIs (`step(dt)`, `query(x, z, layer)`, `find_path(a, b)`) so a Rust `gdext` backend can drop in later without rewriting UI/gameplay. `NarrativeProvider` stays the single seam for optional cloud APIs or a future user-downloaded GGUF/llama.cpp GDExtension.

---

## 7. Ecosystem, Packages & Asset Strategy

Every external addition must be **CC0 / MIT / SIL OFL / Apache-2.0** (or CC-BY credited) and logged in `INSTALL_LOG.md` before fetching. All assets are **committed directly to git** with every single file kept `<50 MB`:

| Domain | Choice / Ecosystem | License | Role |
|---|---|---|---|
| **3D Physics** | Built-in **Godot 4.7 Jolt Physics 3D** | MIT (bundled) | One-way secondary visuals: carts tilting, falling timber, siege arcs, rubble, banners |
| **Shader Stutter** | Built-in **Godot ShaderBaker** | MIT (bundled) | Pre-compile Vulkan Mobile shaders at export for stutter-free Android launch |
| **Modular Buildings & Props** | **Quaternius Medieval Village MegaKit** (300+ pieces) + **Quaternius Medieval / Nature / Props** + Blender-kitbashed semi-realistic variants *(gradually retire flat Kenney GLBs once replaced; keep only neutral props temporarily during transition)* | CC0 | Cohesive grounded semi-realistic medieval architecture across all ~58 buildings |
| **Characters & Animations** | **Quaternius Ultimate Modular Characters** (swappable body/head/outfit/hair + 24 anims) + Godot `BoneMap` retargeted CC0 anims | CC0 | Articulated medieval citizens replacing capsules & billboards |
| **Flora & Nature** | **Quaternius Stylized/Ultimate Nature** re-textured with PBR bark/leaf atlases + custom Blender-scripted tree/bush/reed/flower LODs + **vertex-wind shader** | CC0 / custom | Diverse island biomes (oak, pine, birch, willow, cypress, orchard, shrubs, ferns, reeds, grass, wildflowers, crops) |
| **PBR Surface Textures** | **ambientCG** & **Poly Haven** 1K/2K seamless packs (packed ORM: AO/Roughness/Metallic + Normal + Albedo into `Texture2DArray` sets, ETC2/ASTC compressed) | CC0 | Loam, grass, forest floor, steppe, sand, wet shore, granite cliff, snow, dirt/cobble road, plaster, thatch, timber, slate, dressed stone |
| **Audio** | Existing Kenney RPG Audio + OGA CC0 music/rain + expanded CC0 **Freesound/Kenney** medieval foley (birds, waves, wind, bells, market chatter, carts, smith hammer, axe chop, river, fire, storms) | CC0 | Diegetic positional `AudioStreamPlayer3D` + adaptive score layers |
| **Typography & Icons** | **Cinzel** / **Cormorant Garamond** (display), **Inter** (tabular UI sans), **JetBrains Mono** (ledger/debug); **Lucide / Game-Icons.net** SVG icons | SIL OFL / MIT / CC-BY or CC0 | Sleek modern UI replacing emojis & default font |
| **Optional Dev Tooling** | Headless **Blender** CLI (offline LOD1/2, octahedral impostors, ORM atlases, VAT textures) | GPL tool (outputs owned) | Build-time mesh & texture optimization |
| **Optional Addons (vet per track)** | `Terrain3D` (only if clipmap benchmark beats custom chunked mesh on seeded islands), **GUT** (Godot Unit Test) for richer headless tests | MIT | Adopt only where it clearly beats lean custom GDScript |

*(Note: No external packs, Blender, or GUT are installed yet — each lands only in its owning track after logging in `INSTALL_LOG.md`.)*

---

## 8. Topic-by-Topic Upgrade Tracks (12 Tracks in Order)

Each track runs its own refinement → `writing-plans` plan → local commit batch → test/perf gate, leaving the game playable and CI green.

### Track 1 — Touch Camera, Input & Ergonomics Overhaul
*Fixes the worst immediate pain point first so every later upgrade is effortless to explore.*
- Replace current jittery logic in `scripts/world/camera_controller.gd`, `scripts/world/building_manager.gd`, and `scripts/ui/kingdom_drawer.gd`:
  - **1-finger drag = smooth ground-plane pan** (RTS standard; optional setting to swap to 1-finger orbit).
  - Dedicated **gesture state machine** (`IDLE`, `TAP_CANDIDATE`, `PAN_1F`, `PINCH_ZOOM_2F`, `TWIST_ROTATE`, `TILT_2F`, `PLACEMENT_DRAG`) fixing today's double-fired per-finger `sd.relative` bug.
  - **Pinch-center anchoring**: keeps the exact world point under the fingers pinned during zoom.
  - **Two-finger twist** = orbit yaw; **two-finger vertical drag** = pitch tilt (clean angle-separation thresholds).
  - **Inertia / momentum coasting** with exponential damping + soft island/sea-map boundary bounce.
  - **Touch slop / dead zone** (10–14 px) cleanly separating tap-select vs. drag-pan.
  - **Reliable UI touch blocking**: explicit touch-ID ownership + `MOUSE_FILTER` discipline + `_unhandled_input` routing (replacing `gui_get_hovered_control()`); fix `kingdom_drawer.gd` backdrop close for `InputEventScreenTouch`.
  - **Terrain & building clearance**, camera modes (`Free RTS`, `Observe Rival`, `Follow Selected`, `Photo/Cinematic`), compass North reset, sensitivity & invert toggles, crisp mouse/trackpad parity.

### Track 2 — Engine Foundation, Jolt 3D, Settings Matrix v2 & Asset/Save Architecture
- Enable Godot 4.7 built-in **Jolt Physics 3D** (`Sim → Jolt` bridge stub) and **ShaderBaker** (Vulkan Mobile).
- Upgrade `scripts/core/graphics_settings.gd` to **Settings Matrix v2** (§9 — 20 independent settings, fixing existing MSAA enum mapping, adding `Target FPS 30/40/60/Uncapped`, dynamic resolution, and thermal auto-guard) + optional 3-second **Auto-Benchmark** probe.
- Create **Asset Registry** (`data/catalog/assets.json` mapping logical IDs → LOD0/1/2 meshes, PBR texture arrays, `era_tag`, `style_variants`) and verify git-committed `<50 MB` file discipline.
- Upgrade `SaveSlots` & `game.gd` to **`SAVE_VERSION = 6`** gzipped-JSON `.kingdom` (plain-JSON import fallback, `terrain_version: 1` legacy heightmap loader for v5 saves, dirty-recomputed grids on load).
- Fix `build-release-aab` CI template unzip if touched, add **GUT** (or expanded headless test runner), scaffold pure `SoA` stores (`AgentStore`, `FloraStore`, `TransportStore`, `InfluenceFieldGrid`).

### Track 3 — Expanded Archipelago, Hydrology, PBR Terrain & Hybrid Roads
- Expand playable main island driven by `territory_size` (`small` `768 m`, `medium` `1,024 m`, `large` `1,280 m`, `huge` `1,536 m`) inside a **wider sea map (`~3–4 km` ocean horizon)** containing **physically placed rival kingdom islands** (lightweight low-poly terrain silhouettes, coastal docks, walls, keeps, banners generated lazily/low-LOD when observed — zero main-island simulation cost!).
- Seeded **hydrology** on the main island: high-elevation springs → downhill flow-accumulation rivers, lakes, deltas, cliff waterfalls, sandy beaches, coastal cliffs, rocky scree ridges, fertile alluvial valleys.
- **Dynamic terrain sculpting**: auto-leveled terrace pads + stone retaining walls beneath sloped buildings; dirt/mud wear decals under footpaths and active build sites.
- **PBR `terrain.gdshader` overhaul**: `Texture2DArray` splatting (Albedo + Normal + packed ORM for grass, forest floor, fertile loam, steppe, sand, wet shore, granite cliff, snow, dirt/cobble road), **triplanar rock on steep slopes**, macro noise anti-tiling, **rain wetness darkening/gloss**, **seasonal snow accumulation** (north faces & ridges first), and dirty-region **road/path wear mask**.
- **Hybrid Infrastructure Network**:
  - Automatic organic **desire-paths** connecting doors, farms, wells, and markets + auto-placed bridges/culverts where paths cross streams.
  - Optional **manual spline draw tool** (using `PLACEMENT_DRAG` with preview + snap + cancel/undo) for major curved roads (`dirt → gravel → cobble`), arched stone/timber bridges, harbor piers/quays, curtain walls/gates/towers conforming to terrain slope, aqueducts, and plazas.
  - Sea-lane splines connecting player harbors to rival kingdom island docks for trade ships & raiders.

### Track 4 — Atmosphere, Dynamic Sky, Layered Clouds, Water & Particle Ecology
- **Dynamic Sky Shader**: Rayleigh/Mie-inspired scattering (dawn, golden hour, noon, dusk, twilight, moonlit night), moving sun disc + halo, moon phases, twinkling stars, humidity/season/smoke haze tint.
- **Layered Clouds**: dual-layer scrolling billowy **cloud dome + sunlit silver-lining shading** driven by wind/weather, plus **scrolling cloud shadows** projected across terrain.
- **Realistic Water Shader**: depth-buffer absorption (turquoise shallows → deep indigo), animated multi-wave normals / Gerstner-lite vertex motion, animated **shoreline foam** & wet-sand tide band, specular sun glints, river UV flow scrolling + waterfall mist. (`Potato`/`Low` gracefully disable depth reads for tile-GPU headroom.)
- **Upgraded Weather & Wind Field**: shared global wind vector steering clouds, trees, grass, crops, banners, smoke, rain slant, and sails across clear, breezy, overcast, fog/mist, drizzle, rainstorm (lightning flashes + thunder), hail, light snow, blizzard, heatwave haze, and drought dust.
- **Dense Pooled Particle Ecology** (distance-culled & capped by Settings Matrix): chimney smoke, smithy sparks, torch/lantern glow pools near camera, autumn leaves / spring petals / summer pollen, sunlit dust motes, rain ripples, circling bird flocks, dusk fireflies, construction dust/woodchips, siege smoke/embers/arrows.

### Track 5 — High-Detail Grounded PBR Buildings, Living Greenery & Dressing
- **Unified Asset Pipeline**: replace flat Kenney building pickups with curated **Quaternius Medieval Village MegaKit** + Blender-kitbashed semi-realistic PBR assemblies for **all ~58 building types** (adding the 18 missing causal/industrial buildings: `tannery`, `smelter`, `kiln`, `slaughterhouse`, `mine`, `quarry`, `weaver`, `tailor`, `carpenter`, `well`, `aqueduct`, `prison`, `university`, `apothecary`, `chandler`, `bank`, `mint`, `ferry_pier`).
- **Starter village becomes real**: Royal Keep courtyard cottages, farm, windmill, and market stalls become live, simulated, staffed entities from turn 0 (eliminating decorative-only dead props and grounding the real-time economy!).
- **Building Lifecycle Visuals**:
  - Staged **construction scaffolding** rising from footing → framing → roofing → finished (driven by real builder hauling & progress).
  - **Persistent live-map damage, soot, fire & rubble states** (`damage_ratio` from sieges/fires/neglect) with visible **repair scaffolding** when rebuilt.
  - Prosperity/modernization visual variants (`thatch → tile`, dormers, banners, flowerboxes, yard clutter) ready for future era swaps.
  - **LOD0 / LOD1 / LOD2 + baked HLOD/impostors** keeping sprawling cities low draw-call.
- **Detailed Island Greenery & Living Flora** (`FloraStore`):
  - Multi-species ecosystem placed by elevation, moisture, slope, soil fertility, and Poisson noise: oaks, pines/spruces, birches, riverside willows, highland cypresses, blossoming orchards, berry bushes, hedges, ferns, riverside reeds, mossy boulders, wildflowers, fallen logs, and dense **tufted grass clumps**.
  - **Shared GPU vertex-wind + seasonal foliage shader** (blossoms, summer lushness, autumn reds/ambers, winter snow caps & bare deciduous canopies).
  - **Individual tree lifecycle**: woodcutters visibly fell trees (one-way Jolt timber topple → log pile → stump → natural sapling regrowth or farmland), measurably altering shade, windbreak, erosion, moisture, timber supply, and nearby land value.
- **Auto + Manual Street Dressing**: market awnings, crates/sacks, street lanterns (auto-light at dusk!), hanging tavern signs, wells, fountains, benches, notice boards, shrines, stone walls/fences, hay bales, woodpiles, moored boats, drying racks, gravestones.

### Track 6 — Articulated 3D People, Vehicles, Watercraft, Wildlife & Jolt Visuals
- **Modular Grounded Medieval People** (retiring Capsule+Sphere+Plane in `agent_manager.gd`):
  - **Quaternius Ultimate Modular Characters** with swappable garments/hair/hats/cloaks tinted by **class, wealth, job, culture, mood, and age lifecycle**.
  - **Handheld props & visual cues**: hoes, grain sacks, axes, logs, picks, hammers, bread trays, merchant packs, spears/shields, prayer staffs, coughing/limping sick villagers, torch-bearing protesters, mounted nobles.
  - **3-Tier Rendering LOD**: near (**Tier A**) skeletal animation blending; mid (**Tier B**) GPU **Vertex Animation Textures (VAT)** in `MultiMeshInstance3D`; far (**Tier C**) octahedral/billboard crowd dots + district heat.
- **Vehicles & Watercraft**:
  - Real **handcarts, ox-carts, horse wagons, trade caravans** carrying visible cargo meshes along `TransportGraph` roads!
  - **Fishing boats, river barges, coastal merchant cogs, and rival raiding galleys** sailing along sea lanes between player harbors and rival islands with buoyancy bobbing & wake trails.
- **Animals & Wildlife**: sheep/cattle/pig pastures, cottage chickens, plow oxen, pack horses, forest deer/boars, soaring hawks/gulls, crows over plague/battle sites.
- **One-Way Jolt Physics 3D Feedback** (toggleable fidelity tiers): falling trees rolling down slopes, carts tilting over road bumps, ballistic siege/arrow arcs & impact dust, collapsing burning roofs/walls spawning pooled rubble, wind-swaying banners/lanterns (`SoftBody3D` near camera only).

### Track 7 — Spatial Causality Engine ("Everything Affects Everything")
- Pure data-oriented **`InfluenceFieldGrid`** on the main island (`PackedFloat32Array` layers, `64×64` / `128×128` / `256×256`, dirty-region diffused on `WorkerThreadPool`):
  1. `soil_fertility` · 2. `moisture` · 3. `shade_windbreak` · 4. `beauty_prestige` · 5. `pollution_smoke` *(drifts downwind!)* · 6. `noise_odor` · 7. `fire_risk` · 8. `water_access` · 9. `sanitation` · 10. `disease_risk` · 11. `road_access` · 12. `traffic_congestion` · 13. `safety_patrol` · 14. `crime_risk` · 15. `faith_aura` · 16. `education_aura` · 17. `land_value` *(composite driving rent, upgrades & property tax)* · 18. `modernization_pressure` *(seeds future gradual era shifts!)*.
- **Every entity registers causal emitters/blockers**: a single tree (shade, moisture, beauty, windbreak, smoke filter, erosion guard), a single cart (noise, road wear/mud in rain, traffic, real cargo delivery), a tannery (downwind smoke/odor hitting villa land value & orchard yields), streetlamps (night safety, lower crime, lamp oil/wax demand).

### Track 8 — Deep Real-World Mechanics (Real-Time Economy → Governance)
*Retires `End Turn` button & magic `base_production`; updates `smoke_test.gd` & `test_systems.gd` to run real-time `sim_step(dt)` over the live starter village!*
- **Time Controls**: `Pause`, `1×`, `4×`, `12×`, `32×`, plus `Skip to Next Event` fast-step. Monthly clock boundaries settle recurring ledgers (taxes, rents, interest, reports) automatically.
- **Economy, Logistics & Finance**: local building/warehouse inventories, **physicalized supply chains** hauled by real carts/barges (`grain→flour→bread`, `timber→planks→furniture/build`, `ore→ingot→tools/weapons`, `wool/flax→cloth→garments`, `hides→leather`, `herbs→medicine`, `wax/oil→lamps`, `stone→dressed masonry`), dynamic local pricing, wages/rents/household budgets, guilds/monopolies, inflation & coinage debasement, loans/debt/interest, port customs & rival sea/land trade treaties.
- **Taxation & Fiscal Policy**: class/sector tax sliders (head, land-value property, market tariff, port customs, tithe, luxury/salt excise) × real collection efficiency (roads, literacy/bureaucracy, loyalty, corruption).
- **Governance, Law & Politics**: **6 government forms** (Feudal Monarchy, Merchant Republic, Theocracy, Oligarchy, Tribal Council, **Autocracy**) + **6 Estates/Factions** (Nobility, Clergy, Merchants, Artisans/Guilds, Peasantry, Military), edicts/laws (guild charters, land reform, curfews, price controls, serfdom/free labor, tolerance, sumptuary, sanitation, conscription), courthouses/constables/prisons/bailiffs, corruption & distance-based oversight, banditry on unpatrolled roads.
- **Health, Environment & Culture**: wells/aqueducts/bathhouses/hospitals/cemeteries/quarantine, **SEIR-lite epidemic spread** via households, markets & incoming ships/caravans, soil exhaustion/crop rotation/overfishing/drought/flood/winter livestock mortality, apprenticeships→schools→libraries→universities, pilgrimage/relics/heresy/festivals/tournaments.
- **Military, Logistics & Live-Map Siege**: troops drawn from real population + forged weapons/armor/horses, fed by supply wagons from granaries (attrition when cut off). **Tactical spectator + doctrine/reinforce commands** (Aggressive/Defensive/Flank/Hold/Retreat + reserve dispatch) resolve on the **live map** with **persistent building/wall damage (`damage_ratio`) and post-battle repair jobs** (plus instant auto-resolve option).

### Track 9 — Deep Individual NPC Simulation & Small-Detail Life
- Full `AgentStore` SoA rewrite expanding `JobSystem` to **all ~58 buildings** (fixing today's 4-building limit).
- Every active citizen tracks: name/culture/age/health/injury/immunity/stamina/appearance/`era_tag`; wallet/wage/household treasury/home ownership/rent/debt/pantry/tools/skill XP; expanded needs (hunger, thirst, rest, warmth, safety, sanitation, social, faith, entertainment, wealth), mood/stress, traits, political grievance, interpersonal opinions, marriage/children/inheritance, bounded ring-buffer memory of real witnessed events.
- Road-preferred A* / flow-field routing + local crowd steering, weather sheltering & night torches, gossip distortion at wells/taverns/markets, churchyard funerals, emigration, strikes, riots, crime.
- **Universal Tap Inspector**: tap *any* building, NPC, cart, ship, road tile, or tree to view live status, inventories/needs, route, and **top 3 causal influences** ("−12% land value: tannery smoke downwind").

### Track 10 — Upgraded Offline In-Game AI (Zero Cloud Required)
Replaces the 149-line template engine in `scripts/net/local_engine.gd`:
1. **Strategic Rival Kingdom AI** (upgrades `diplomacy.gd` — runs **stat-only/low-detail** for rival islands): personality archetypes (Expansionist, Merchant, Pious, Defensive, Opportunist, Scholar), Utility + **HTN/GOAP goal planner**, real casus belli, grudge decay, trade dependencies, espionage rings, embargo/alliance/marriage/vassal/raid/fleet dispatches.
2. **Advisor & Municipal AI**: reads `InfluenceFieldGrid`, local supply stalls, ledger deficits, and citizen grievances to produce **grounded causal explanations & concrete recommendations**, plus optional delegated bailiff auto-govern toggles whose competence reflects the official's traits & corruption.
3. **NPC Social & Rumor AI**: context-aware citizen dialogue driven by real memory, mood, class, and district events; multi-hop gossip rumors.
4. **Causal Chronicle & Narrative Engine**: compositional **grammar + tone-weighted planner** grounding prose in exact named citizens, households, buildings, districts, rival leaders, seasons, weather, and causal chains — **100% offline, deterministic, `<2 ms`**. Clean `NarrativeProvider` seam remains for optional cloud APIs and future downloadable local LLMs.

### Track 11 — Sleek Modern Aesthetic UI & Visual Data Systems
- **Design Language**: *Modern Regal Obsidian & Frosted Brass* — translucent dark panels, hairline champagne-brass borders, generous spacing, high sunlight contrast.
- **Icons & Typography**: replace all HUD/drawer emojis with crisp tintable **SVG vector icons**; **Cinzel** display + **Inter** tabular sans + **JetBrains Mono** ledger/debug fonts.
- **Frosted Glass & Motion**: lightweight screen-space blur shader on `Balanced+` (clean solid-tinted panel fallback on `Potato`/`Low`, downgradable automatically by Thermal Auto-Guard), spring slide/fade/scale micro-animations, haptic press feedback.
- **Mobile Ergonomics**: slim **Top Pill Bar** (crest, date/season/weather icon, condensed deltas with trend arrows, alert pill), **Bottom Right-Thumb Action Dock** (Build/Road Tool, Heatmap Lenses, Time Speeds `Pause/1×/4×/12×/32×`, Menu — **no End Turn button**), **Contextual Bottom Sheet** for tapping any world entity (with causal waterfall breakdown), **Unified Drawers** (touch-fixed!) featuring real Canvas `_draw()` charts (treasury, inflation, prices, demographics, faction power, rival comparisons).
- **Live 3D Heatmap Overlay Lenses** fed straight from `InfluenceFieldGrid`: *Fertility · Moisture · Land Value · Smoke/Pollution · Noise · Fire Risk · Sanitation/Disease · Crime/Safety · Traffic · Beauty · Modernization*.
- **Redesigned Start Screen & Accessibility**: atmospheric live orbiting main island + translucent title card; keep `Ancient`/`Renaissance`/`Custom` options (Medieval visuals + mechanical modifiers, clear tooltip) and `Autocracy` gov; dynamic text scaling (`0.8×–1.6×`), Okabe-Ito colorblind-safe heatmaps, reduced-motion toggle, ≥48 dp touch targets, left/right-handed HUD dock mirror.

### Track 12 — Gradual Era-Progression Verification, Diegetic Audio & Release Gate
- **Era-Progression Headless Gate**: verify bumping `modernization_pressure` in one district upgrades individual houses/roads/outfits smoothly over simulated months while poorer rural districts remain visually/mechanically earlier-era (zero global snap).
- **Diegetic 3D Audio Ecology**: distance-culled, voice-capped `AudioStreamPlayer3D` emitters tied to real density (forest canopy/birds, rivers/waves, cart wheels on cobble, smithies, markets, chapel bells for prayer/funerals/fire alarms, wind & thunder), plus layered adaptive music reacting to peace/prosperity/tension/war/mourning.
- **Full Perf & Release Gate**: verify all 6 presets, `gl_compatibility` fallback, Save v5→v6 migration & round-trip, rival-island CPU overhead `<0.1 ms/frame` each, `<50 MB` per-file git check, `DebugOverlay` telemetry, and manual Android APK/AAB export when user requests device testing.

---

## 9. Granular Device Settings Matrix (Accessible High Quality on Every Device)

All 20 controls persist independently in `user://settings/graphics.json` (presets populate defaults; any slider overrides individually).

| Setting | Range / Options | Potato | Low (Mid-Low 30 FPS) | Balanced (Mid 30–40 FPS) | High (40–60 FPS) | Ultra (Flagship 60 FPS) | Max / Showcase |
|---|---|---|---|---|---|---|---|
| **Renderer** | Auto / Vulkan Mobile / GLES3 Compat | Compat | Mobile | Mobile | Mobile | Mobile | Mobile (opt. Forward+) |
| **Target FPS Cap** | 30 / 40 / 60 / Uncapped | 30 | 30 | 40 | 60 | 60 | Uncapped |
| **Dynamic Resolution** | Off / Auto / 0.55–1.0 scale | 0.65 Auto | 0.78 Auto | 0.88 Auto | 0.95 | 1.0 | 1.0 |
| **Anti-Aliasing** | Off / FXAA / MSAA 2× / 4× | Off | FXAA | FXAA / 2×* | MSAA 2× | MSAA 4× | MSAA 4× |
| **Texture Quality (PBR)** | Quarter / Half / Full / HD Pack | Quarter | Half | Half+Norm | Full (1K) | Full (2K) | Full (2K+) |
| **Shadows** | Off / Hard / Soft 1024 / 2048 / 4096 | Off | Hard 1024 | Soft 2048 | Soft 2048 | Soft 4096 | Soft 4096 PCSS |
| **Terrain Mesh / LOD** | Coarse / Medium / Fine / Ultra | Coarse | Medium | Fine | Fine | Ultra | Ultra |
| **Water Quality** | Flat / Simple Waves / Foam+Depth / Full | Flat | Simple | Foam+Depth | Foam+Depth | Full | Full |
| **Sky & Clouds** | Gradient / Soft 2D / Layered / Parallax+Shadows | Gradient | Soft 2D | Layered | Layered+Shadows | Parallax+Shadows | Parallax+Shadows |
| **Flora / Grass Density** | 15% / 40% / 70% / 100% / 150% | 15% | 40% | 70% | 100% | 125% | 150% |
| **Tree/Building LOD & Draw Dist** | Near / Med / Far / Very Far | Near | Med | Med-Far | Far | Very Far | Max |
| **Particles & Ambient FX** | Off / Minimal / Balanced / Rich / Full | Minimal | Minimal | Balanced | Rich | Full | Full |
| **UI Glass Blur** | Off / Low / High | Off | Off | Low* | High | High | High |
| **Physics Fidelity (Jolt, Visual)** | Minimal / Lite / Balanced / Full | Minimal | Lite | Balanced | Balanced | Full | Full |
| **NPC Visual Tier A / Cap** | 50 / 150 / 350 / 700 / 1200 / 2000 | 50 | 150 | 350 | 700 | 1200 | 2000 |
| **Influence Grid Res** | 64×64 / 128×128 / 256×256 | 64 | 64 | 128 | 128 | 256 | 256 |
| **Sim Update Depth** | Lite / Standard / Detailed / Deep | Lite | Standard | Standard | Detailed | Deep | Deep |
| **Offline AI Depth** | Fast / Standard / Deep | Fast | Fast | Standard | Standard | Deep | Deep |
| **Thermal Auto-Guard** | Off / Gentle / Aggressive | On | On | On | Gentle | Off | Off |
| **Diegetic Audio Voices** | 8 / 16 / 32 / 64 | 8 | 16 | 32 | 48 | 64 | 64 |

*\*If profiling on Snapdragon 6 Gen 1 / Dimensity 7020 shows `MSAA 2×` or `UI Glass Blur` pushing `Balanced` below 30–40 FPS, Auto-Benchmark defaults `Balanced` to `FXAA` and tinted-translucent glass while keeping both manually selectable.*

---

## 10. What's Left to the Builder (Decided Per Track)

- Exact shader math, noise octaves, uniform names, and LOD thresholds (verified via frame-time benchmarks).
- Exact Quaternius / ambientCG / Poly Haven file selections & Blender optimization scripts per archetype (logged in `INSTALL_LOG.md` before fetching, keeping every file `<50 MB`).
- Exact numerical tuning constants inside `data/catalog/balance.json`.
- Whether `Terrain3D` beats our custom chunked procedural mesh after Track 3 benchmarking.
- Exact UI layout wireframes/mockups (visual review before coding Track 11).

---

## 11. Recommended Track Order & Exit Gates

**Sequence:**  
**1 · Touch Camera & Input** → **2 · Jolt + Settings v2 + Asset/Save Foundation** → **3 · Expanded Archipelago, Hydrology, PBR Terrain & Hybrid Roads** → **4 · Sky, Clouds, Water & Particles** → **5 · Grounded PBR Buildings (~58) & Living Greenery** → **6 · Articulated NPCs, Vehicles/Boats & Jolt Visuals** → **7 · Spatial Causality Engine** → **8 · Real-Time Economy→Governance & Live-Map Siege** → **9 · Deep Individual NPCs** → **10 · Upgraded Offline AI** → **11 · Sleek Modern UI & Heatmaps** → **12 · Era-Progression Gate & Diegetic Audio/Polish**.

**Per-track gate:** track design refined → `writing-plans` plan → focused local commits (no push until track completes; CI manual-only) → headless tests pass (`smoke_test.gd`, `test_catalogs.gd`, `test_systems.gd` + new track tests) → `DebugOverlay` perf check → user sign-off before next track.
