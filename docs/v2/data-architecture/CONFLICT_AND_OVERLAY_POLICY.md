# Conflict & Overlay Policy

Deterministic rules; NO last-write-wins without documented evidence.

## Resolution order (staging → canonical candidate)

1. **Identical content hashes** → deduplicate, keep one record +
   provenance list of all sources.
2. **Duplicate source records (same provider/revision)** → keep
   first by stable sort (provider, dataset, native key); log dup.
3. **Different regional definitions (GL vs JP)** → NEVER merge;
   separate canonical identities; collision_key links for audit.
4. **Different historical revisions** → versioned records;
   `version` field; newest is default view, history retained.
5. **Conflicting field values, same identity** → quarantine:
   record goes to `quarantine/` with both candidates + sources;
   human/owner resolves; NEVER silent pick.
6. **Community-reconstructed rows** → `class:
   community_interpretation`, provenance flagged; cannot satisfy
   `original_verified` requirements alone.
7. **Elvlin replacement/overlay tables** → precedence UNVERIFIED
   (V2.03); all variants preserved as separate staging records;
   canonical selection deferred to V2.07 evidence or owner call.
8. **Overlay variants (multi-instance tables)** → each physical
   instance staged separately with instance id; merge rules
   per-field, conflicts → quarantine.
9. **Missing fields** → absent or `$unresolved`; no defaults
   invented (except schema-documented ones).
10. **Malformed records** → rejected to quarantine with parse
    error; count reported (V2.02: 2 files/17 lines known).
11. **Unresolved native IDs** → `$unresolved` marker; reference
    check reports them; never fabricated.

## Audit

Every resolution/quarantine writes a resolution-history entry:
`{record_id, rule_applied, candidates[], decision, sources[], ts}`.
History is append-only JSONL — replayable.

## Implementation hooks (V2.07)

- `tools/data_architecture/` gains `resolve.py` implementing rules
  1–11 above.
- Quarantine dir: `data/canonical/quarantine/` (gitignored if it
  may contain restricted extracts — decision at implementation).
