# AGENTS.md — Cost-saving rules (user-mandated)

## CI / APK builds cost money — manual only
- `.github/workflows/build.yml` triggers ONLY on `workflow_dispatch` + `v*` tags. Never re-add `push: branches: [main]`.
- Pushing to `main` must NEVER trigger a build.

## Agent commit/push behavior
1. Work locally, batch all edits for a whole task into minimal commits.
2. Do NOT `git push` until the whole task is finished.
3. Only trigger a build if essential (user asked to test on device, release requested). Do NOT ask every time — run yourself only when essential.
4. If no build needed: commit locally, push with `[skip ci]` when pushing docs/config.
6. NEVER auto-push after every small edit.

## Creative latitude (user-mandated, 2026-12-26)
- The plan and design specs are a floor, not a ceiling. You do not have to follow them only as written.
- Impose your own plan going forward: add far better and much broader things to the plans.
- Deviating from a plan or spec is allowed when it serves the game better.
- Record what you added or changed, and why, in the track plan, and tell the user.
- This does not relax the cost rules above.
