# Storage Lifecycle Plan

Current: ~29 GB free; floor 20 GiB. ~47 GB acquired + ~908 MB
Exvius checkout + ~119 MB inventory DB.

## Classes & lifecycle

| Class | Location | Policy |
|---|---|---|
| Original archives | content-local/ | immutable, keep; re-acquirable from pinned sources |
| Extracted research | content-local/research/ | keep while referenced; review at V2.08+ |
| Inventory DB | content-local/inventory/ | regenerate via `inventory_cli.py build`; gitignored |
| GIF previews | content-local | keep (asset QA evidence) |
| Normalized datasets (V2.07) | content-local/normalized/ | NEW — derived; regenerable |
| Processed runtime assets (V2.08+) | content-local/runtime/ | NEW — derived; selective extraction only |
| Temp files | /tmp, .backup-work | auto-clean; never committed |

## Rules for V2.07/V2.08

- NO duplicate full-size trees: normalize in place or stream-
  convert; content-addressed dedup for identical blobs.
- Selective extraction: only tables/assets referenced by runtime
  packs; archive members stay compressed until needed.
- Streaming conversion for CPK/ACB/USM where format allows.
- GIF previews: candidate for future compression review —
  RECOMMENDATION ONLY, no deletion without owner approval.
- Elvlin checkout (908 MB): needed for server-module reference;
  review retention after V2.07 decode work.

## Recovery requirements

- Derived data must be regenerable from originals + scripts.
- Any deletion candidate list → owner approval first.
- Remote backup unchanged: project files only; no content-local.
