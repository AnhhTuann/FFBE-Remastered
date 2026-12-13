#!/usr/bin/env python3
"""Read-only CRIWARE CPK container reader (FFBE variant).

FFBE CPK archives use CRILAYLA-compressed payloads and ``@UTF`` tables
whose bytes are masked with a rolling XOR key (``m = 0x5F``,
``m = m * 0x15`` per byte). Table fields are big-endian. This module
parses the CPK header table and TOC table, lists members with offsets
and sizes, and extracts members to a caller-chosen directory.

Format notes (verified against the local Elvlin rev39 dataset and
cross-checked with an independent reader):

- File magic: ``CPK `` (4 bytes).
- Tables live at absolute file offsets. At ``offset`` the layout is
  ``u32le marker(?) + u64le size + payload``; the reader seeks
  ``offset + 8`` and reads ``size`` bytes, then unmasks the payload.
- The header table (offset 0) yields one row with ``TocOffset``,
  ``ContentOffset`` and ``Files`` (member count).
- The TOC table yields one row per member: ``DirName``, ``FileName``,
  ``FileSize``, ``ExtractSize``, ``FileOffset``, ``ID``. Member data
  offset = ``min(TocOffset, ContentOffset) + FileOffset``.
- Member payloads may be raw or ``CRILAYLA``-compressed; decompression
  is implemented below (LZ-style back-references, little-endian bit
  reader walking the input backwards).

This tool never modifies source archives. Extraction output must stay
outside Git (``content-local/`` is git-ignored).

Usage:
  python3 -m tools.assets.cpk_reader list <file.cpk>
  python3 -m tools.assets.cpk_reader extract <file.cpk> <out_dir> [filter]
"""

import argparse
import os
import struct
import sys

_MASK_INIT = 0x5F
_MASK_STEP = 0x15


def _unmask(buf):
    """Undo the FFBE @UTF table mask (rolling XOR)."""
    if buf[:4] == b"@UTF":
        return bytes(buf)
    out = bytearray(len(buf))
    m = _MASK_INIT
    for i, b in enumerate(buf):
        out[i] = b ^ m
        m = (m * _MASK_STEP) & 0xFF
    return bytes(out)


def _read_value(body, pos, typ, str_off, data_off, cstr):
    """Read one @UTF column value; returns (value, new_pos)."""
    if typ in (0, 1):
        v = body[pos] if typ == 0 else struct.unpack(">b", body[pos:pos + 1])[0]
        return v, pos + 1
    if typ in (2, 3):
        fmt = ">H" if typ == 2 else ">h"
        return struct.unpack(fmt, body[pos:pos + 2])[0], pos + 2
    if typ in (4, 5):
        fmt = ">I" if typ == 4 else ">i"
        return struct.unpack(fmt, body[pos:pos + 4])[0], pos + 4
    if typ in (6, 7):
        fmt = ">Q" if typ == 6 else ">q"
        return struct.unpack(fmt, body[pos:pos + 8])[0], pos + 8
    if typ == 8:
        return struct.unpack(">f", body[pos:pos + 4])[0], pos + 4
    if typ == 0x0A:
        return cstr(struct.unpack(">I", body[pos:pos + 4])[0]), pos + 4
    if typ == 0x0B:
        off, size = struct.unpack(">II", body[pos:pos + 8])
        return (data_off + off, size), pos + 8
    raise ValueError(f"unsupported @UTF column type 0x{typ:x}")


def read_utf_table(chunk):
    """Parse one (unmasked-or-masked) @UTF chunk -> (table_name, rows)."""
    data = _unmask(chunk)
    if data[:4] != b"@UTF":
        raise ValueError("not a @UTF table")
    size = struct.unpack(">I", data[4:8])[0]
    if size + 8 > len(data):
        raise ValueError("truncated @UTF table")
    body = data[8:8 + size]
    (rows_off, str_off, data_off, name_off,
     ncol, rowlen, nrows) = struct.unpack(">IIIIHHI", body[:24])

    def cstr(offset):
        start = str_off + offset
        end = body.index(b"\x00", start)
        raw = body[start:end]
        try:
            return raw.decode("utf-8")
        except UnicodeDecodeError:
            return raw.decode("cp932", "replace")

    cols = []
    p = 24
    for _ in range(ncol):
        flags = body[p]
        p += 1
        name = cstr(struct.unpack(">I", body[p:p + 4])[0])
        p += 4
        typ, storage = flags & 0x0F, flags & 0xF0
        const = None
        if storage == 0x30:  # constant value stored inline in schema
            const, p = _read_value(body, p, typ, str_off, data_off, cstr)
        cols.append((name, typ, storage, const))

    rows = []
    for r in range(nrows):
        p = rows_off + r * rowlen
        row = {}
        for name, typ, storage, const in cols:
            if storage == 0x50:
                v, p = _read_value(body, p, typ, str_off, data_off, cstr)
            elif storage == 0x30:
                v = const
            else:
                v = None
            row[name] = v
        rows.append(row)
    return cstr(name_off), rows


def crilayla_decompress(data):
    """Decompress a CRILAYLA payload; returns input unchanged if absent."""
    if data[:8] != b"CRILAYLA":
        return data
    usize, hoff = struct.unpack("<II", data[8:16])
    prefix = data[0x10 + hoff:0x10 + hoff + 0x100]
    out = bytearray(usize + 0x100)
    out[:0x100] = prefix
    in_off = 0x10 + hoff - 1
    pool = 0
    left = 0
    produced = 0
    out_end = 0x100 + usize - 1

    def bits(n):
        nonlocal in_off, pool, left
        v = 0
        got = 0
        while got < n:
            if left == 0:
                pool = data[in_off]
                left = 8
                in_off -= 1
            take = min(left, n - got)
            v = (v << take) | ((pool >> (left - take)) & ((1 << take) - 1))
            left -= take
            got += take
        return v

    while produced < usize:
        if bits(1):
            ref = out_end - produced + bits(13) + 3
            length = 3
            lvl = 0
            for l in (2, 3, 5, 8):
                this = bits(l)
                length += this
                if this != (1 << l) - 1:
                    break
                lvl += 1
            if lvl == 4:
                while True:
                    this = bits(8)
                    length += this
                    if this != 255:
                        break
            for _ in range(length):
                out[out_end - produced] = out[ref]
                ref -= 1
                produced += 1
        else:
            out[out_end - produced] = bits(8)
            produced += 1
    return bytes(out)


class CpkError(Exception):
    pass


class Cpk:
    """Minimal read-only CPK reader for the FFBE masked-@UTF variant."""

    def __init__(self, path):
        self.path = path
        self._f = open(path, "rb")
        try:
            if self._f.read(4) != b"CPK ":
                raise CpkError("not a CPK file")
            _name, rows = read_utf_table(self._table(0))
            header = rows[0]
            self.toc_offset = header.get("TocOffset")
            self.content_offset = header.get("ContentOffset")
            self.file_count = header.get("Files")
            self.entries = []
            if self.toc_offset:
                _name, trows = read_utf_table(self._table(self.toc_offset))
                base = self.toc_offset
                if self.content_offset:
                    base = min(self.toc_offset, self.content_offset)
                for r in trows:
                    self.entries.append({
                        "dir": r.get("DirName") or "",
                        "name": r.get("FileName"),
                        "size": r.get("FileSize"),
                        "extract_size": r.get("ExtractSize"),
                        "offset": base + (r.get("FileOffset") or 0),
                        "id": r.get("ID"),
                    })
            if self.file_count is not None and len(self.entries) != self.file_count:
                raise CpkError(
                    f"incomplete CPK index: {len(self.entries)}/{self.file_count}")
        except Exception:
            self._f.close()
            raise

    def _table(self, offset):
        self._f.seek(offset + 8)
        size = struct.unpack("<Q", self._f.read(8))[0]
        if size > 256 * 1024 * 1024:
            raise CpkError("implausible CPK table size")
        chunk = self._f.read(size)
        if len(chunk) != size:
            raise CpkError("truncated CPK table")
        return _unmask(chunk)

    def read_member(self, entry):
        self._f.seek(entry["offset"])
        raw = self._f.read(entry["size"])
        if len(raw) != entry["size"]:
            raise CpkError("truncated CPK member")
        return crilayla_decompress(raw)

    def close(self):
        self._f.close()

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.close()

    def member_path(self, entry):
        return (entry["dir"] + "/" + entry["name"]) if entry["dir"] else entry["name"]


def main(argv=None):
    ap = argparse.ArgumentParser(prog="cpk_reader")
    sub = ap.add_subparsers(dest="cmd", required=True)
    p_list = sub.add_parser("list")
    p_list.add_argument("cpk")
    p_ext = sub.add_parser("extract")
    p_ext.add_argument("cpk")
    p_ext.add_argument("out_dir")
    p_ext.add_argument("filter", nargs="?", default="")
    args = ap.parse_args(argv)

    with Cpk(args.cpk) as cpk:
        if args.cmd == "list":
            for e in cpk.entries:
                print(f"{e['size']:>12} {e['extract_size']:>12} "
                      f"{cpk.member_path(e)}")
            print(f"{len(cpk.entries)} files "
                  f"(header declares {cpk.file_count})")
            return 0
        n = 0
        for e in cpk.entries:
            if args.filter and args.filter.lower() not in \
                    cpk.member_path(e).lower():
                continue
            rel = cpk.member_path(e).lstrip("/")
            dst = os.path.join(args.out_dir, rel)
            real = os.path.realpath(dst)
            if not real.startswith(os.path.realpath(args.out_dir) + os.sep):
                raise CpkError("member path escapes output directory")
            os.makedirs(os.path.dirname(real), exist_ok=True)
            with open(real, "wb") as fh:
                fh.write(cpk.read_member(e))
            n += 1
        print(f"extracted {n} files to {args.out_dir}")
        return 0


if __name__ == "__main__":
    sys.exit(main())
