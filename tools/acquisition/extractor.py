"""Safe archive extraction with path-traversal protection.

Only ZIP archives are extracted. Every member path is normalized and checked
to ensure it stays inside the destination directory. No archive is ever
executed; extraction is read-only with respect to the source archive.
"""

from __future__ import annotations

import os
import zipfile
from typing import Optional, Tuple


class ExtractionError(Exception):
    """Raised when an archive cannot be safely extracted."""


def _is_within_directory(directory: str, target: str) -> bool:
    """Return True if ``target`` resolves inside ``directory``."""
    directory = os.path.realpath(directory)
    target = os.path.realpath(target)
    return os.path.commonpath([directory, target]) == directory


def extract_zip(archive_path: str, destination: str) -> Tuple[bool, Optional[str]]:
    """Extract a ZIP archive to ``destination`` safely.

    Returns ``(True, None)`` on success or ``(False, error_message)``. Members
    that would escape ``destination`` (path traversal, absolute paths,
    drive-letter paths) are skipped and reported as errors.
    """
    if not zipfile.is_zipfile(archive_path):
        return False, f"not a valid ZIP archive: {archive_path}"

    error = os.makedirs(destination, exist_ok=True) if not os.path.isdir(destination) else None
    if error is not None:
        return False, f"{type(error).__name__}: {error}"

    try:
        with zipfile.ZipFile(archive_path, "r") as archive:
            bad_members: list[str] = []
            for member in archive.infolist():
                target_path = os.path.normpath(os.path.join(destination, member.filename))
                if not _is_within_directory(destination, target_path):
                    bad_members.append(member.filename)
                    continue
                # Skip directory entries that would escape; extract files.
                if member.filename.endswith("/"):
                    os.makedirs(target_path, exist_ok=True)
                    continue
                os.makedirs(os.path.dirname(target_path), exist_ok=True)
                with archive.open(member) as source, open(target_path, "wb") as out:
                    while True:
                        chunk = source.read(1024 * 1024)
                        if not chunk:
                            break
                        out.write(chunk)
    except (zipfile.BadZipFile, OSError, RuntimeError) as exc:
        return False, f"{type(exc).__name__}: {exc}"

    if bad_members:
        return False, (
            f"path-traversal members skipped: {bad_members}"
        )
    return True, None
