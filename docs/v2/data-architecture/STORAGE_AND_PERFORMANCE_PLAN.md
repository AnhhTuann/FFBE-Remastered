# Storage & Performance Plan

Measured: ~28 GB free (floor 20 GiB). Acquired ~47 GB + research
checkout ~908 MB + inventory DB ~119 MB.

## V2.07 normalized data estimate

- aEnigmatic GL+JP structured: ~295 MB source → normalized JSON
  est. 0.8–1.5 GB (field expansion, per-region separation).
- Elvlin staging (token-preserving): 591 ndjson → staged JSONL
  est. 2–4 GB (records already ~3M rows; keep compressed NDJSON).
- Canonical entity files: <500 MB projected for covered domains.
- Mitigation: gzip JSONL for staging; SQLite only if query
  patterns demand (decision point documented, not assumed).

## V2.08 processed assets estimate

- Sprite sheets/frames referenced subset: selective extraction —
  est. 5–15 GB depending on coverage scope; CPK/ACB/USM stay
  compressed until per-format decode.
- Content-addressed dedup: identical blobs stored once
  (hash-named), manifests reference hashes.

## Rules

- Streaming adapters: process source archives member-by-member;
  never load full datasets into memory.
- Incremental generation: hash_cache pattern from inventory
  reused; regenerate only changed inputs.
- No in-place modification of originals; derived trees separate.
- No deletions without owner authorization; recovery = re-run
  pipeline from immutable sources.
- `.backup-work/` stays local; canonical data files are
  project-owned and backup-eligible; content-local never uploads.

## Actionable recommendation

1. V2.07: normalize to `content-local/normalized/` (gitignored),
   canonical outputs to `data/canonical/records/` only for
   project-owned/synthetic content until rights gate.
2. V2.08: process assets to `content-local/runtime-assets/`;
   Godot consumes via manifest refs, not raw trees.
3. Re-evaluate SQLite vs JSON at V2.07 completion based on actual
   query workload — current choice JSON for diffability.
