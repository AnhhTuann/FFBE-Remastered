# V2.11.2 — Milestone Audit Matrix (V2.00 → V2.11.1d)

Independent review basis: milestone reports in `docs/v2/`, tracker,
decision log, actual repo state (HEAD `fdb28de`), test re-runs this
milestone, and spot checks. "Verified" = evidence re-checked this
milestone; "Reported" = accepted from prior report without full
re-execution; "Blocked" = could not verify.

| Milestone | Scope | Verdict | Evidence / notes |
|-----------|-------|---------|------------------|
| V2.00 Project Reboot | native PC-first, offline, Win+Linux, V1 isolation | PASS (reported+spot) — **CORRECTED at promotion gate** | AGENTS.md active-milestone block consistent; V1 tag `archive/v1-prototype` exists. **Correction:** earlier claim "autoloads are V2 services only" was WRONG — committed project.godot still registered 4 legacy V1 autoloads (ContentRepository/SaveManager/LocaleManager/PlayerState) alongside V2. They initialized on every launch (~5 MB, ~100 ms, legacy user:// save reads) but did not functionally interfere (V2 uses only `V2*` services; verified zero references in `v2/` and `dev/`). **Fixed at gate:** legacy autoloads commented out in committed project.godot; V2-only boot verified (`v2_smoke` full PASS); restoration lines kept as comments; owner's local project.godot edit preserved uncommitted |
| V2.01 Source Acquisition | archives, revisions, SHA-256 manifests | PASS (verified) | `data/manifests/*-inventory.json`, `content-local/sources/*/latest.json` + sha256 files present; inventory.db 174k files classified; no re-download performed |
| V2.02 Asset Inventory | inventory DB integrity | PASS (verified) | `content-local/inventory/inventory.db` queried live: category counts sane (53,450 unit-animation-metadata, 37,968 gifs, 7,544 cpk, 757 acb); schema has sha256/rights fields |
| V2.03 Implementation Research | exvius-offline vs retail distinction | PASS (reported) | docs distinguish community-server vs original; no new claims added this milestone |
| V2.04 Game Mechanics | damage/chain/LB/etc evidence classes | PARTIAL (reported) | mechanics registry exists (`tools/research/mechanics_registry.py`); classifications preserved; nothing promoted to "verified" without evidence |
| V2.05 Game Design | design docs completeness | PASS (reported) | docs/game-design/* present incl. new CG_LIMIT_BURST_SYSTEM.md (V2.11.1d) |
| V2.06 Data Architecture | canonical IDs, regions, provenance | PASS (verified) | schemas + authorizations + mappings present; subject keys unique (manifest rebuild: 0 collisions, 10,692 subjects) |
| V2.07/7.5 Normalization | normalized datasets integrity | PARTIAL (reported) | validation reports exist under data/validation/; full re-normalization NOT re-run this milestone (bounded scope) — broken-reference spot check deferred to phase E continuation |
| V2.08 Asset Reconstruction | sprites/anims/effects/cinematics | **REPAIRED THIS MILESTONE** | 53 GIF-fallback clips + 886 strip-1→strip-2 rebakes; fidelity audit 53,385 clips; CKR root-caused; cinematic/audio decode documented-blocked |
| V2.09 Godot Architecture | services, routing, save isolation | PASS (reported+spot) | headless boots show V2 services init cleanly; project.godot owner change preserved uncommitted |
| V2.10 Character System | identities, forms, GL/JP conflicts | PASS (reported) | `_cref_votes` conflict fix (V2.11.1c) held; manifest identity_status fields consistent; 884 oid conflicts flagged by design |
| V2.11 Runtime Animation | playback, worker, cache, perf | PASS (verified) | Python **427 + 57 subtests** re-run PASS (incl. new `test_v2112_audit_tools.py` 9 behavioral); GDScript suites re-run: v2111c 29/0, v2111b 28/0, bake_regression 24/0, asset_manager 19/0 (isolated env), effect-overlay 12/0, v2112 rendered QA 25/0 (110 subjects), perf 3-res fails=0 |
| V2.11.1a–c Viewer/Manager polish | filters, labels, batch manager | PASS (verified) | covered by re-run suites above |
| V2.11.1d Finalization | queue closeout, cache audit, CG LB doc | PASS (verified) | cache_audit basis re-confirmed via manifest path reconciliation (53,385 exact); 27 failed re-classified into documented source gaps |

## Cross-cutting checks this milestone

- **Authorization/rights**: unchanged — BLOCKED statuses preserved;
  no restricted assets added to Git; backup plan re-verified (1,274
  eligible files, restricted excluded).
- **Offline**: no network dependency introduced; all new tools read
  local archives only.
- **Git**: commits `e37d810..fdb28de` pushed; backup snapshot
  `dc0ac455` verified (final backup pending at milestone close).
- **Windows**: NOT TESTED (no Windows environment) — reported as
  BLOCKED per §21, not claimed.

## Promotion-gate addendum (data limitations re-check)

- `cli.py check-references` on `data/canonical/fixtures/synthetic_records.json`:
  **0 unresolved references** (22 known ids).
- `data/validation/missing-references.json` (651 entries): already classified
  `validator_assumption_false_positive` — declared-type catalogs
  (equip/materia/item) resolve all 651; `unresolved_after_declared_catalog_check: 0`.
  Not defects; no source records modified.
- `data/validation/source-conflicts.json`: conflicts carry explicit evidence
  classes (COMMUNITY_RECOVERED/COMMUNITY_MODIFIED/ORIGINAL_SOURCE/UNVERIFIED);
  UNVERIFIED mechanics remain classified, none promoted.
- `data/normalized/` is intentionally empty in-repo (normalized datasets are
  restricted content-local artifacts); full re-normalization remains a
  bounded, non-blocking gap — no demonstrated blocking defect found.
