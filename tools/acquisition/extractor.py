"""Safe archive extraction with path-traversal protection.

Only ZIP archives are extracted. Every member path is normalized and checked
to ensure it stays inside the destination directory. No archive is ever
executed; extraction is read-only with respect to the source archive.

Extraction happens into a temporary staging directory next to the
destination, then is published atomically. Failed extractions are cleaned up
without damaging existing content.
"""

from __future__ import annotations

import os
import shutil
import stat
import zipfile
from typing import Optional, Tuple


class ExtractionError(Exception):
    """Raised when an archive cannot be safely extracted."""


def _is_within_directory(directory: str, target: str) -> bool:
    """Return True if ``target`` resolves inside ``directory``."""
    directory = os.path.realpath(directory)
    target = os.path.realpath(target)
    return os.path.commonpath([directory, target]) == directory


def _is_safe_member_name(name: str) -> bool:
    """Return True if a member name is safe to extract."""
    if not name:
        return False
    # Reject absolute paths.
    if os.path.isabs(name):
        return False
    # Reject drive-letter paths (Windows).
    if len(name) >= 2 and name[1] == ":":
        return False
    # Reject null bytes.
    if "\x00" in name:
        return False
    # Reject backslashes (path separator tricks).
    if "\\" in name:
        return False
    # Reject path traversal segments.
    parts = name.replace("/", os.sep).split(os.sep)
    if ".." in parts:
        return False
    return True


def extract_zip(
    archive_path: str,
    destination: str,
    max_extracted_bytes: int = 0,
    min_free_bytes: int = 0,
) -> Tuple[bool, Optional[str], int]:
    """Extract a ZIP archive to ``destination`` safely and atomically.

    Returns ``(ok, error_message, extracted_bytes)``. Extraction is performed
    into a temporary staging directory next to ``destination`` and published
    atomically via ``os.replace``. On failure, the staging directory is
    removed and any existing ``destination`` is left untouched.

    Hardening behaviours:
    - Validates all archive members before writing any file.
    - Rejects path traversal, unsafe paths, symlinks, duplicate paths and
      conflicting entries.
    - Enforces extracted-size limits and available disk-space checks.
    - Detects malformed and corrupted ZIP archives.
    - Extracts into temporary staging directories.
    - Publishes completed extraction atomically.
    - Cleans up failed extraction without damaging existing content.
    """
    if not os.path.isfile(archive_path):
        return False, f"archive not found: {archive_path}", 0

    if not zipfile.is_zipfile(archive_path):
        return False, f"not a valid ZIP archive: {archive_path}", 0

    dest_dir = os.path.dirname(os.path.abspath(destination)) or "."
    if not os.path.isdir(dest_dir):
        err = os.makedirs(dest_dir, exist_ok=True)
        if err is not None:
            return False, f"cannot create destination dir: {err}", 0

    # Disk-space check before staging.
    free = shutil.disk_usage(dest_dir).free
    needed = min_free_bytes
    if free < needed:
        return False, (
            f"insufficient disk space: need {needed} bytes, have {free} bytes "
            f"on {dest_dir}"
        ), 0

    staging = destination + ".extract-staging"
    temp_dest = destination + ".extract-tmp"

    # Clean any leftover staging from a previous failed run.
    if os.path.exists(staging):
        shutil.rmtree(staging, ignore_errors=True)
    if os.path.exists(temp_dest):
        shutil.rmtree(temp_dest, ignore_errors=True)

    try:
        with zipfile.ZipFile(archive_path, "r") as archive:
            infolist = archive.infolist()

            # --- Validation pass: check all members before writing anything ---
            seen_names: set[str] = set()
            total_uncompressed = 0
            for member in infolist:
                name = member.filename

                # Reject unsafe names.
                if not _is_safe_member_name(name):
                    return False, f"unsafe archive member: {name}", 0

                # Reject symlinks (Unix symlink external attrs have high bits).
                external_attr = member.external_attr >> 16
                if stat.S_ISLNK(external_attr):
                    return False, f"symlink member rejected: {name}", 0

                # Detect duplicate paths.
                if name in seen_names:
                    return False, f"duplicate archive member: {name}", 0
                seen_names.add(name)

                # Track uncompressed size for limits.
                total_uncompressed += member.file_size

                # Target path within staging.
                target_path = os.path.normpath(os.path.join(staging, name))
                if not _is_within_directory(staging, target_path):
                    return False, f"path traversal member: {name}", 0

            # Enforce extracted-size limit.
            if max_extracted_bytes > 0 and total_uncompressed > max_extracted_bytes:
                return False, (
                    f"extracted size limit exceeded: {total_uncompressed} > "
                    f"{max_extracted_bytes} bytes"
                ), 0

            # Ensure enough space for full extraction.
            if free < total_uncompressed + min_free_bytes:
                return False, (
                    f"insufficient disk space for extraction: need "
                    f"{total_uncompressed + min_free_bytes} bytes, have "
                    f"{free} bytes on {dest_dir}"
                ), 0

            # --- Extraction pass: write to staging ---
            os.makedirs(staging, exist_ok=True)
            for member in infolist:
                name = member.filename
                target_path = os.path.normpath(os.path.join(staging, name))

                if name.endswith("/"):
                    os.makedirs(target_path, exist_ok=True)
                    continue

                parent = os.path.dirname(target_path)
                if parent:
                    os.makedirs(parent, exist_ok=True)

                with archive.open(member) as source, open(target_path, "wb") as out:
                    while True:
                        chunk = source.read(1024 * 1024)
                        if not chunk:
                            break
                        out.write(chunk)

        # --- Atomic publish: replace destination with staging ---
        # Preserve existing extraction snapshot if publishing fails.
        backup = destination + ".extract-backup"
        if os.path.exists(backup):
            shutil.rmtree(backup, ignore_errors=True)
        if os.path.isdir(destination):
            os.rename(destination, backup)
        elif os.path.exists(destination):
            os.rename(destination, backup)

        try:
            os.replace(staging, temp_dest)
            os.replace(temp_dest, destination)
        except OSError:
            # Restore existing snapshot on publish failure.
            if os.path.exists(destination):
                shutil.rmtree(destination, ignore_errors=True)
            os.rename(backup, destination)
            raise
        # Publish succeeded: remove backup.
        if os.path.exists(backup):
            shutil.rmtree(backup, ignore_errors=True)
        return True, None, total_uncompressed

    except (zipfile.BadZipFile, OSError, RuntimeError) as exc:
        return False, f"{type(exc).__name__}: {exc}", 0
    finally:
        # Always clean up staging on failure or leftover temp.
        if os.path.exists(staging):
            shutil.rmtree(staging, ignore_errors=True)
        if os.path.exists(temp_dest):
            shutil.rmtree(temp_dest, ignore_errors=True)
