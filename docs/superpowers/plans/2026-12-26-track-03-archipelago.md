# Track 3 — A World Worth Ruling

Spec: `../specs/2026-12-25-grand-upgrade-design.md` §8 (Track 3). This plan goes
further than the spec (AGENTS.md, "Creative latitude"): the terrain should not
just be bigger, it should change how the player builds.

**Architecture:** world generation is pure data (`scripts/world/gen/`, no scene or
autoload references, deterministic per seed). Scene scripts only draw it.

## Stages (each: failing test → code → green → commit; one push at the end)
1. **Generator** — `HeightField` (heights, water surface, moisture); legacy v1
   reproduced exactly; v2 island by `territory_size` with mountains, cliffs,
   beaches, rivers from springs, lakes, waterfalls.
2. **World rendering** — chunked LOD terrain, sea/river/lake water, collision,
   camera bounds and building/agent rules that follow the field.
3. **Textured ground** — CC0 PBR texture array splatting, triplanar rock,
   anti-tiling, rain wetness, seasonal snow; biome-aware vegetation.
4. **Archipelago** — rival islands on the horizon with keeps and docks; sea lanes.
5. **Roads** — organic desire paths, manual road drawing, bridges, terrace pads
   under buildings on slopes.
6. **Verify** — suites, real-renderer screenshots, docs.

## Added beyond the spec
| Addition | Why |
|---|---|
| Resource deposits tied to geography (fertile soil, stone, iron, clay, salt, fish, timber) with site bonuses shown while placing | Makes *where* you build a decision |
| Procedural names for the island, rivers, lakes, peaks and rival realms | Places you can talk and care about |
| Parchment world map with tap-to-travel | A kilometre-wide island needs navigation |
| Island preview and re-roll on the founding screen | Choose your land before ruling it |
| Discoverable sites (ruins, standing stones, wrecks) with one-time rewards | A reason to explore |

## Constraints carried over
Old saves keep their exact terrain (`terrain_version` 1). 30 FPS floor on mid-low
devices. Every download is logged in `INSTALL_LOG.md` first; CC0 only for assets.
No APK build or CI run.
