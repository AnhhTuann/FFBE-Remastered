# Content Pack Format

Manifest: `data/canonical/packs/<pack_id>.pack.json`
(validated by `tools/data_architecture/packs.py` + `cli.py pack`).

## Required fields

```
pack_id          slug, e.g. "synthetic_demo"
schema_version   e.g. "canonical-entities/v1"
region           GL | JP | SHARED | CUSTOM
contents[]       {ref, entity} — refs must be canonical ids or
                 custom_* for CUSTOM packs
checksums        {method, entries{path:sha256}} — may be sparse
                 during authoring, required for release packs
provenance       {source, original:bool, providers[], revisions[]}
rights           {granted:[local_research|runtime_usage|
                 remote_backup|redistribution], notes}
```

## Rights model — fail closed

- `local_research`: may exist locally for study.
- `runtime_usage`: may ship in game builds — requires
  local_research AND explicit grant; default DENY.
- `remote_backup`: may upload to backup remote — default DENY
  for third-party content (Elvlin stays un-backed-up).
- `redistribution`: may redistribute — default DENY.
- Missing rights block → content cannot enter distributable
  builds (validator + build gate).
- Local storage alone NEVER establishes runtime authorization.

## Rules

- CUSTOM packs: every content ref must start `custom_` —
  cannot shadow GL/JP identities (validator enforced).
- Packs are versioned; save pins `content_version`.
- Dependencies: `depends_on[]` optional list of pack_ids +
  schema versions (validator extension point).
- Synthetic packs (`synthetic_demo.pack.json`) are the only
  packs authorized for tests — project-owned fixtures.
