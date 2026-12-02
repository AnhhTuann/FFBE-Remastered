"""Resumable download with SHA-256 verification and disk-space guard.

Downloads archives to ``content-local/archives/<provider>/<revision>/``.
Supports HTTP Range resumes, verifies SHA-256 on completion, and refuses to
start when free disk space is insufficient. No archive is ever executed.
"""

from __future__ import annotations

import os
import shutil
import urllib.request
from typing import Optional, Tuple

CHUNK = 1024 * 1024


class DownloadError(Exception):
    """Raised when a download fails or verification does not match."""


def free_disk_bytes(path: str) -> int:
    """Return free bytes on the filesystem containing ``path``."""
    try:
        usage = shutil.disk_usage(path)
        return usage.free
    except OSError:
        return 0


def ensure_directory(path: str) -> Optional[str]:
    """Create ``path`` (parents included) if missing. Returns error or None."""
    try:
        os.makedirs(path, exist_ok=True)
        return None
    except OSError as exc:
        return f"{type(exc).__name__}: {exc}"


def resume_download(
    url: str,
    destination: str,
    expected_sha256: str,
    expected_size: int,
    min_free_bytes: int = 0,
) -> Tuple[bool, Optional[str]]:
    """Download ``url`` to ``destination`` with resume and SHA-256 verification.

    Returns ``(True, None)`` on success or ``(False, error_message)`` on
    failure. A partially downloaded file is resumed via the ``Range`` header;
    an already-complete, verified file is skipped (idempotent).
    """
    # Idempotent skip: if destination exists and already matches, do nothing.
    if os.path.exists(destination):
        try:
            current_size = os.path.getsize(destination)
            if current_size == expected_size:
                import hashlib

                digest = hashlib.sha256()
                with open(destination, "rb") as handle:
                    while True:
                        chunk = handle.read(CHUNK)
                        if not chunk:
                            break
                        digest.update(chunk)
                if digest.hexdigest().lower() == expected_sha256.lower():
                    return True, None
        except OSError:
            pass  # fall through and re-download

    # Disk-space guard before starting.
    dest_dir = os.path.dirname(os.path.abspath(destination)) or "."
    free = free_disk_bytes(dest_dir)
    needed = expected_size + min_free_bytes
    if free < needed:
        return False, (
            f"insufficient disk space: need {needed} bytes, have {free} bytes "
            f"on {dest_dir}"
        )

    error = ensure_directory(dest_dir)
    if error is not None:
        return False, error

    tmp_path = destination + ".part"
    headers = {}
    start_byte = 0
    if os.path.exists(tmp_path):
        try:
            start_byte = os.path.getsize(tmp_path)
            if start_byte > expected_size:
                start_byte = 0  # corrupt partial, restart
            elif start_byte == expected_size:
                start_byte = 0
            else:
                headers["Range"] = f"bytes={start_byte}-"
        except OSError:
            start_byte = 0

    try:
        request = urllib.request.Request(url, headers=headers)
        with urllib.request.urlopen(request, timeout=60) as response:
            status = response.status
            if status is not None and status not in (200, 206):
                return False, f"unexpected HTTP status {status} for {url}"
            mode = "ab" if start_byte > 0 else "wb"
            imported = __import__("hashlib")
            digest = imported.sha256()
            if start_byte > 0:
                # Recompute digest of existing partial so far.
                with open(tmp_path, "rb") as handle:
                    while True:
                        chunk = handle.read(CHUNK)
                        if not chunk:
                            break
                        digest.update(chunk)
            with open(tmp_path, mode) as out:
                while True:
                    chunk = response.read(CHUNK)
                    if not chunk:
                        break
                    out.write(chunk)
                    digest.update(chunk)
    except (OSError, urllib.error.URLError, TimeoutError) as exc:
        return False, f"{type(exc).__name__}: {exc}"

    actual_digest = digest.hexdigest().lower()
    if actual_digest != expected_sha256.lower():
        return False, (
            f"SHA-256 mismatch for {url}: expected {expected_sha256}, "
            f"got {actual_digest}"
        )

    try:
        os.replace(tmp_path, destination)
    except OSError as exc:
        return False, f"{type(exc).__name__}: {exc}"

    return True, None
