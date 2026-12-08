"""Authorization contract v1 tests — shared schema with
game/v2/core/authorization_service.gd.

Synthetic fixtures only (data/canonical/fixtures/
authorizations_synthetic.json). No real grants are created; original
FFBE assets must never receive runtime_usage.
"""

import datetime
import json
import os
import sys
import unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "tools", "data_architecture"))

import packs as pack_mod  # noqa: E402

FIXTURE = os.path.join(
    ROOT, "data", "canonical", "fixtures",
    "authorizations_synthetic.json")


def _pack(evidence_ref=None, granted=None):
    rights = {"granted": granted if granted is not None
              else ["local_research", "runtime_usage"]}
    if evidence_ref is not None:
        rights["evidence"] = {"authorized_by": "synthetic-test",
                              "reference": evidence_ref}
    return {"pack_id": "p1", "schema_version": "v1", "region": "GL",
            "contents": [], "checksums": {"entries": {}},
            "provenance": {"source": "x"}, "rights": rights}


class GrantActiveTests(unittest.TestCase):
    """Direct unit tests of the shared grant_active() predicate."""

    def test_dict_authorized_active(self):
        e = {"id": "a", "grants": {"runtime_usage": "authorized"}}
        self.assertTrue(pack_mod.grant_active(e, "runtime_usage"))

    def test_missing_permission_inactive(self):
        e = {"id": "a", "grants": {"local_research": "authorized"}}
        self.assertFalse(pack_mod.grant_active(e, "runtime_usage"))

    def test_blocked_value_inactive(self):
        e = {"id": "a", "grants": {"runtime_usage": "blocked"}}
        self.assertFalse(pack_mod.grant_active(e, "runtime_usage"))

    def test_unknown_value_inactive(self):
        e = {"id": "a", "grants": {"runtime_usage": "maybe"}}
        self.assertFalse(pack_mod.grant_active(e, "runtime_usage"))

    def test_list_grants_malformed(self):
        e = {"id": "a", "grants": ["runtime_usage"]}
        self.assertFalse(pack_mod.grant_active(e, "runtime_usage"))

    def test_string_grants_malformed(self):
        e = {"id": "a", "grants": "runtime_usage"}
        self.assertFalse(pack_mod.grant_active(e, "runtime_usage"))

    def test_missing_grants_malformed(self):
        e = {"id": "a", "runtime_usage": "authorized"}
        self.assertFalse(pack_mod.grant_active(e, "runtime_usage"))

    def test_non_dict_entry_inactive(self):
        self.assertFalse(pack_mod.grant_active("x", "runtime_usage"))
        self.assertFalse(pack_mod.grant_active(None, "runtime_usage"))

    def test_expired_inactive(self):
        e = {"id": "a", "grants": {"runtime_usage": "authorized"},
             "expires": "2000-01-01"}
        self.assertFalse(pack_mod.grant_active(e, "runtime_usage"))

    def test_future_expiry_active(self):
        e = {"id": "a", "grants": {"runtime_usage": "authorized"},
             "expires": "2999-01-01"}
        self.assertTrue(pack_mod.grant_active(e, "runtime_usage"))

    def test_today_boundary_active(self):
        today = datetime.date.today().isoformat()
        e = {"id": "a", "grants": {"runtime_usage": "authorized"},
             "expires": today}
        self.assertTrue(pack_mod.grant_active(e, "runtime_usage"))

    def test_malformed_expiry_fails_closed(self):
        e = {"id": "a", "grants": {"runtime_usage": "authorized"},
             "expires": "not-a-date"}
        self.assertFalse(pack_mod.grant_active(e, "runtime_usage"))


class PackValidationContractTests(unittest.TestCase):
    """validate_pack() against the synthetic authorization fixture."""

    def setUp(self):
        self._orig = pack_mod.AUTHZ_PATH
        pack_mod.AUTHZ_PATH = FIXTURE

    def tearDown(self):
        pack_mod.AUTHZ_PATH = self._orig

    def _errs(self, pack):
        return pack_mod.validate_pack(pack)

    def test_active_grant_accepted(self):
        errs = self._errs(_pack("syn-auth-authorized"))
        self.assertFalse(any("runtime_usage" in e for e in errs), errs)

    def test_blocked_grant_rejected(self):
        errs = self._errs(_pack("syn-auth-blocked"))
        self.assertTrue(any("runtime_usage" in e for e in errs))

    def test_expired_grant_rejected(self):
        errs = self._errs(_pack("syn-auth-expired"))
        self.assertTrue(any("runtime_usage" in e for e in errs))

    def test_future_grant_accepted(self):
        errs = self._errs(_pack("syn-auth-future"))
        self.assertFalse(any("runtime_usage" in e for e in errs), errs)

    def test_list_grants_rejected(self):
        errs = self._errs(_pack("syn-auth-list-grants"))
        self.assertTrue(any("runtime_usage" in e for e in errs))

    def test_flat_grant_rejected(self):
        errs = self._errs(_pack("syn-auth-flat"))
        self.assertTrue(any("runtime_usage" in e for e in errs))

    def test_unknown_reference_rejected(self):
        errs = self._errs(_pack("syn-auth-does-not-exist"))
        self.assertTrue(any("not found" in e for e in errs))

    def test_self_declared_rejected(self):
        # runtime_usage granted but no evidence at all
        errs = self._errs(_pack(None))
        self.assertTrue(any("evidence" in e for e in errs))

    def test_reference_matches_pack_id_key(self):
        # evidence may point at any canonical grant key
        errs = self._errs(_pack("syn_pack_ok"))
        self.assertFalse(any("runtime_usage" in e for e in errs), errs)


if __name__ == "__main__":
    unittest.main()
