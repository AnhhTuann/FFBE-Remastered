"""Resumable download with SHA-256 verification and disk-space guard.

Downloads archives to ``content-local/archives/<provider>/<revision>/``.
Supports HTTP Range resumes, verifies SHA-256 and exact file size on
completion, and refuses to start when free disk space is insufficient. No
archive is ever executed.
"""

from __future__ import annotations

import hashlib
import os
import shutil
import time
import urllib.error
import urllib.request
from typing import Optional, Tuple

CHUNK = 1024 * 1024
DEFAULT_MAX_RETRIES = 3
DEFAULT_BACKOFF_BASE = 1.0  # seconds
DEFAULT_MAX_SIZE_BYTES = 0  # 0 means no limit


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


def _sha256_of_file(path: str, chunk_size: int = CHUNK) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        while True:
            chunk = handle.read(chunk_size)
            if not chunk:
                break
            digest.update(chunk)
    return digest.hexdigest().lower()


def _parse_content_range(value: Optional[str]) -> Optional[Tuple[int, int, int]]:
    """Parse a ``Content-Range`` header into ``(start, end, total)``.

    Returns ``None`` if the header is absent or malformed. A star total
    (``bytes start-end/*``) is reported with ``total = -1``.
    """
    if not value:
        return None
    try:
        units, spec = value.strip().split(" ", 1)
        if units.lower() != "bytes":
            return None
        if spec == "*":
            return None
        if "/" not in spec:
            return None
        range_part, total_part = spec.rsplit("/", 1)
        start_str, end_str = range_part.split("-", 1)
        start = int(start_str)
        end = int(end_str)
        total = int(total_part) if total_part != "*" else -1
        return (start, end, total)
    except (ValueError, AttributeError):
        return None


def _is_verified(
    destination: str, expected_sha256: str, expected_size: int
) -> bool:
    """Return True if ``destination`` exists, matches size and SHA-256."""
    try:
        if os.path.getsize(destination) != expected_size:
            return False
    except OSError:
        return False
    return _sha256_of_file(destination) == expected_sha256.lower()


def resume_download(
    url: str,
    destination: str,
    expected_sha256: str,
    expected_size: int,
    min_free_bytes: int = 0,
    max_size_bytes: int = DEFAULT_MAX_SIZE_BYTES,
    max_retries: int = DEFAULT_MAX_RETRIES,
    backoff_base: float = DEFAULT_BACKOFF_BASE,
) -> Tuple[bool, Optional[str], bool]:
    """Download ``url`` to ``destination`` with resume and SHA-256 verification.

    Returns ``(ok, error_message, skipped)`` where ``skipped`` is True when
    the destination was already verified and no network request was made.

    Hardening behaviours:
    - Never silently overwrites a verified snapshot.
    - Handles HTTP 200 when a Range request was sent (server ignored Range;
      restarts from 0).
    - Validates HTTP 206 Content-Range against the requested offset.
    - Verifies exact final file size and SHA-256 before publishing.
    - Recovers safely from corrupted or complete partial files.
    - Fixes disk-space checks when destination directories do not exist.
    - Implements bounded retry with exponential backoff.
    - Enforces a download size limit.
    """
    expected_sha256 = expected_sha256.lower()

    # Idempotent skip: if destination exists and already matches, do nothing.
    if os.path.exists(destination):
        if _is_verified(destination, expected_sha256, expected_size):
            return True, None, True

    # Enforce download size limit before touching the network or disk.
    if max_size_bytes > 0 and expected_size > max_size_bytes:
        return False, (
            f"download size limit exceeded: {expected_size} bytes > "
            f"{max_size_bytes} bytes"
        ), False

    # Disk-space guard: ensure the parent directory exists first, then check.
    dest_dir = os.path.dirname(os.path.abspath(destination)) or "."
    dir_error = ensure_directory(dest_dir)
    if dir_error is not None:
        return False, dir_error, False
    free = free_disk_bytes(dest_dir)
    needed = expected_size + min_free_bytes
    if free < needed:
        return False, (
            f"insufficient disk space: need {needed} bytes, have {free} bytes "
            f"on {dest_dir}"
        ), False

    tmp_path = destination + ".part"
    last_error: Optional[str] = None

    for attempt in range(max_retries):
        try:
            result = _download_once(
                url,
                destination,
                tmp_path,
                expected_sha256,
                expected_size,
            )
            if result[0]:
                return True, None, False
            last_error = result[1]
            # If the error is non-retriable (e.g. size limit, auth, size
            # mismatch, checksum mismatch), stop retrying.
            if last_error and (
                "size limit" in last_error
                or "size mismatch" in last_error
                or "authorization" in last_error.lower()
            ):
                return False, last_error, False
        except Exception as exc:  # pragma: no cover - defensive
            last_error = f"{type(exc).__name__}: {exc}"

        if attempt < max_retries - 1:
            delay = backoff_base * (2 ** attempt)
            time.sleep(delay)

    return False, last_error or "download failed after retries", False


def _download_once(
    url: str,
    destination: str,
    tmp_path: str,
    expected_sha256: str,
    expected_size: int,
) -> Tuple[bool, Optional[str]]:
    """Perform a single download attempt. Returns (ok, error)."""
    start_byte = 0
    mode = "wb"
    digest = hashlib.sha256()

    # Determine resume point from existing partial file.
    if os.path.exists(tmp_path):
        try:
            partial_size = os.path.getsize(tmp_path)
            if partial_size > expected_size:
                # Corrupt partial: discard and restart.
                os.remove(tmp_path)
                partial_size = 0
            elif partial_size == expected_size:
                # Complete-sized partial: verify it directly.
                if _sha256_of_file(tmp_path) == expected_sha256:
                    os.replace(tmp_path, destination)
                    return True, None
                os.remove(tmp_path)
                partial_size = 0
            else:
                start_byte = partial_size
                mode = "ab"
                with open(tmp_path, "rb") as handle:
                    while True:
                        chunk = handle.read(CHUNK)
                        if not chunk:
                            break
                        digest.update(chunk)
        except OSError:
            start_byte = 0
            mode = "wb"
            digest = hashlib.sha256()

    headers: dict[str, str] = {}
    if start_byte > 0:
        headers["Range"] = f"bytes={start_byte}-"

    # True when the server delivered a partial range (connection dropped
    # mid-transfer). In that case we skip final size/hash verification and
    # let resume_download retry from the bytes received.
    transfer_incomplete = False

    try:
        request = urllib.request.Request(url, headers=headers)
        with urllib.request.urlopen(request, timeout=60) as response:
            status = response.status
            # file:// URLs report status None; treat as OK.
            if status is not None and status not in (200, 206):
                return False, f"unexpected HTTP status {status} for {url}"

            content_range = _parse_content_range(response.headers.get("Content-Range"))

            if status == 206:
                # Validate Content-Range against requested offset.
                if content_range is not None:
                    cr_start, cr_end, cr_total = content_range
                    if cr_start != start_byte:
                        return False, (
                            f"Content-Range start {cr_start} does not match "
                            f"requested offset {start_byte} for {url}"
                        )
                    # Detect an incomplete (interrupted) range transfer.
                    if cr_total != -1 and cr_end < cr_total - 1:
                        transfer_incomplete = True
                else:
                    # Server returned 206 without Content-Range; cannot
                    # validate resume. Restart from 0 to be safe.
                    start_byte = 0
                    mode = "wb"
                    digest = hashlib.sha256()
                    if os.path.exists(tmp_path):
                        os.remove(tmp_path)
            else:
                # HTTP 200 in response to a Range request: server ignored
                # Range and sent the full body. Restart from 0.
                if start_byte > 0:
                    start_byte = 0
                    mode = "wb"
                    digest = hashlib.sha256()
                    if os.path.exists(tmp_path):
                        os.remove(tmp_path)

            # Stream to temp file, updating digest.
            try:
                with open(tmp_path, mode) as out:
                    while True:
                        chunk = response.read(CHUNK)
                        if not chunk:
                            break
                        out.write(chunk)
                        digest.update(chunk)
            except OSError as exc:
                return False, f"{type(exc).__name__}: {exc}"

    except (urllib.error.URLError, OSError, TimeoutError) as exc:
        return False, f"{type(exc).__name__}: {exc}"

    # Verify exact final file size and SHA-256 before publishing, unless the
    # transfer was interrupted mid-range. In that case, keep the partial file
    # and return an incomplete status so resume_download retries from it.
    if transfer_incomplete:
        return False, "incomplete transfer, resuming from partial file"

    actual_digest = digest.hexdigest().lower()
    try:
        actual_size = os.path.getsize(tmp_path)
    except OSError:
        return False, f"cannot determine size of partial file {tmp_path}"

    if actual_size != expected_size:
        return False, (
            f"size mismatch for {url}: expected {expected_size}, "
            f"got {actual_size}"
        )

    if actual_digest != expected_sha256:
        return False, (
            f"SHA-256 mismatch for {url}: expected {expected_sha256}, "
            f"got {actual_digest}"
        )

    try:
        os.replace(tmp_path, destination)
    except OSError as exc:
        return False, f"{type(exc).__name__}: {exc}"

    return True, None
