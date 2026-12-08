# V2.11.2 — Native Container Format Research

Scope: CPK (7,544 files / ~16.3 GB), ACB (757 / ~2.26 GB), USM, WAV,
TGA inside `content-local/extracted/elvlin/39/`.

## CPK findings (new, V2.11.2)

- Header: `"CPK "` magic + reserved + a size field (e.g. 0x340) —
  matches CRIWARE CPK container layout.
- **TOC `@UTF` tables use a non-standard header variant.** Standard
  little-endian `@UTF` parsing (magic, table_size, strings_size,
  data_offset, num_strings, column_count, row_count, string_buffer_
  offset, column offsets/types) yields implausible values on this
  dataset; big-endian interpretation yields sane table/string sizes
  but inconsistent row fields. The string buffers ARE recoverable by
  scanning for NUL-terminated names (used by `cpk_inventory.py`).
- Member OFFSETS and SIZES are therefore not yet recoverable with the
  current parser — filename-level inventory only. Next step: port a
  known CPK TOC decoder (e.g. from CriFs/utf specifications or an
  established open-source CPK reader) and validate endianness per
  table. No decryption was attempted; no DRN/CRILAYLA bypass.
- 6 `@UTF` markers per LBMovie CPK — some belong to embedded USM/ACB
  payloads (`CRIUSF_DIR_STREAM` magic observed inside USM regions),
  not the CPK TOC.

## USM (CRI USF video)

- `.usm` = CRI Middleware USF video container (headers + stream
  chunks). Observed member names: `LBM.usm`, `rain*.usm`,
  `8thRain.usm`, `faisaris4th.usm`, `sopie*.usm`, `testN.usm`,
  `*_kouhan`/`*_zenhan` segment variants, one `*_ADX_*.usm`.
- Decoding requires CRI USM tooling (e.g. UsmTool/Valkyrie-class
  utilities or ffmpeg with CRI demuxer support). **Not present in
  repo; no decoder run yet.** Blocker: tool availability + license
  review before use. Bounded PoC planned: extract one small USM once
  TOC offsets are decoded, decode first frames, display in dev viewer.

## ACB / audio

- 757 `.acb` (CRI ADX/HCA audio cue tables) + referenced `.awb`/
  `.hca`/`.adx` — AWB count in extracted tree: **0 standalone .awb
  found** (audio waves may be embedded or in packs not yet extracted).
- ACB semantic decode also blocked on CRI format tooling (same
  class as CPK/USM). Category-level inventory only.
- `.wav` files inside LBMovie CPKs are plain PCM — directly usable
  for cinematic voice once extraction offsets are known.

## TGA

- `.tga` thumbnails inside CPKs are standard TGA — PIL reads them;
  usable immediately for cinematic preview thumbnails post-extraction.

## Authorization posture

- All content remains `rights_status=BLOCKED` (runtime+redistribution);
  research is local-only, no bulk extraction performed, no protected
  payloads committed. Any future decode PoC uses project-local output
  under `content-local/` (never Git).
