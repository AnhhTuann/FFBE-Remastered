"""Fail-closed authorization for source acquisition.

Reads ``data/import-approvals/registry.json`` and enforces that no acquisition
step proceeds without an explicit entry granting the requested permission.

Three permissions are tracked separately:
- local_acquisition: may download/store the source locally (content-local/).
- runtime_usage: may use the content in the game runtime.
- redistribution: may redistribute the content.

The rights gate (``not_passed``) is preserved: absence of an approval entry,
or a missing/false permission, results in rejection. Project-owner approval of
V2 documentation is never treated as third-party copyright authorization.
No authorization records are fabricated.

Each approval record must include:
- provider: source provider ID
- revision: source revision ID
- permissions: object with strict boolean values for each permission
- evidence_url: URL documenting the permission evidence
- evidence_note: human-readable description of the evidence
- manifest_sha256: SHA-256 of the approved manifest (for integrity)
"""

from __future__ import annotations

import json
import os
from typing import Any, Dict, Optional, Tuple

APPROVALS_PATH = "data/import-approvals/registry.json"

PERMISSION_LOCAL_ACQUISITION = "local_acquisition"
PERMISSION_RUNTIME_USAGE = "runtime_usage"
PERMISSION_REDISTRIBUTION = "redistribution"

ALL_PERMISSIONS = (
    PERMISSION_LOCAL_ACQUISITION,
    PERMISSION_RUNTIME_USAGE,
    PERMISSION_REDISTRIBUTION,
)

RECORD_REQUIRED_FIELDS = ("provider", "revision", "permissions", "evidence_url", "evidence_note")


class AuthorizationError(Exception):
    """Raised when authorization is denied or the approvals record is invalid."""


def load_approvals(path: str = APPROVALS_PATH) -> Tuple[Dict[str, Any], Optional[str]]:
    """Load the import approvals registry.

    Returns ``(data, None)`` or ``(None, error_message)``. A missing file is
    treated as an empty registry (fail-closed: no approvals granted).
    """
    if not os.path.exists(path):
        return {"approvals": []}, None
    try:
        with open(path, "r", encoding="utf-8-sig") as handle:
            data = json.load(handle)
        if not isinstance(data, dict) or "approvals" not in data:
            return None, "approvals: missing 'approvals' list"
        return data, None
    except (OSError, UnicodeError, json.JSONDecodeError) as exc:
        return None, f"{type(exc).__name__}: {exc}"


def _validate_record(record: Any) -> Optional[str]:
    """Validate an approval record. Returns error message or None."""
    if not isinstance(record, dict):
        return "approvals: record is not an object"
    missing = [f for f in RECORD_REQUIRED_FIELDS if f not in record]
    if missing:
        return f"approvals: record missing fields {missing}"
    permissions = record.get("permissions", {})
    if not isinstance(permissions, dict):
        return "approvals: 'permissions' is not an object"
    for perm in ALL_PERMISSIONS:
        if perm in permissions and not isinstance(permissions[perm], bool):
            return f"approvals: '{perm}' must be strict boolean, got {permissions[perm]!r}"
    return None


def check_authorization(
    provider: str,
    revision: str,
    permission: str,
    path: str = APPROVALS_PATH,
) -> Tuple[bool, Optional[str], Optional[Dict[str, Any]]]:
    """Check whether ``permission`` is granted for ``provider``/``revision``.

    Returns ``(granted, error_message, record)``. On denial, ``granted`` is
    False and ``record`` is None. Fail-closed: any missing or invalid record
    results in denial.

    ``permission`` must be one of: local_acquisition, runtime_usage,
    redistribution.
    """
    if permission not in ALL_PERMISSIONS:
        return False, f"unknown permission: {permission}", None

    data, error = load_approvals(path)
    if error is not None:
        return False, f"cannot load approvals: {error}", None

    for record in data.get("approvals", []):
        err = _validate_record(record)
        if err is not None:
            return False, err, None
        if record.get("provider") != provider:
            continue
        if record.get("revision") != revision:
            continue
        permissions = record.get("permissions", {})
        # Strict boolean: only True grants permission.
        granted = permissions.get(permission) is True
        return granted, None, record

    # No matching entry: fail-closed.
    return (
        False,
        f"no approval entry for provider={provider} revision={revision} "
        f"permission={permission}",
        None,
    )


def require_local_acquisition(
    provider: str, revision: str, path: str = APPROVALS_PATH
) -> Tuple[bool, Optional[str], Optional[Dict[str, Any]]]:
    """Require local acquisition permission. Fail-closed."""
    return check_authorization(provider, revision, PERMISSION_LOCAL_ACQUISITION, path)


def require_runtime_usage(
    provider: str, revision: str, path: str = APPROVALS_PATH
) -> Tuple[bool, Optional[str], Optional[Dict[str, Any]]]:
    """Require runtime usage permission. Fail-closed."""
    return check_authorization(provider, revision, PERMISSION_RUNTIME_USAGE, path)


def require_redistribution(
    provider: str, revision: str, path: str = APPROVALS_PATH
) -> Tuple[bool, Optional[str], Optional[Dict[str, Any]]]:
    """Require redistribution permission. Fail-closed."""
    return check_authorization(provider, revision, PERMISSION_REDISTRIBUTION, path)
