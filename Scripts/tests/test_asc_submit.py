"""asc_submit.py decision logic and orchestration against a fake ASC API."""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "asc"))
import asc_submit as S  # noqa: E402


def build(bid, num, pre_id, state="VALID", uploaded="2026-12-01T00:00:00Z"):
    return {"id": bid, "type": "builds",
            "attributes": {"version": num, "processingState": state, "uploadedDate": uploaded},
            "relationships": {"preReleaseVersion": {"data": {"type": "preReleaseVersions", "id": pre_id}}}}


def pre(pid, ver):
    return {"id": pid, "type": "preReleaseVersions", "attributes": {"version": ver}}


def sub(sid, state):
    return {"id": sid, "type": "reviewSubmissions", "attributes": {"state": state}}


def item(iid, vid, typ="appStoreVersions"):
    return {"id": iid, "type": "reviewSubmissionItems",
            "relationships": {"appStoreVersion": {"data": {"type": typ, "id": vid} if vid else None}}}


class SelectBuild(unittest.TestCase):
    def test_matches_number_and_version(self):
        r = {"data": [build("b1", "37", "p1")], "included": [pre("p1", "1.0.23")]}
        self.assertEqual(S.select_build(r, "1.0.23", "37")["id"], "b1")

    def test_version_mismatch_is_rejected(self):
        r = {"data": [build("b1", "37", "p1")], "included": [pre("p1", "1.0.22")]}
        with self.assertRaises(S.Abort):
            S.select_build(r, "1.0.23", "37")

    def test_missing_include_is_rejected(self):
        with self.assertRaises(S.Abort):
            S.select_build({"data": [build("b1", "37", "p1")]}, "1.0.23", "37")

    def test_multiple_matches_rejected(self):
        r = {"data": [build("b1", "37", "p1"), build("b2", "37", "p1")],
             "included": [pre("p1", "1.0.23")]}
        with self.assertRaisesRegex(S.Abort, "refusing to guess"):
            S.select_build(r, "1.0.23", "37")

    def test_not_valid_rejected(self):
        r = {"data": [build("b1", "37", "p1", state="PROCESSING")], "included": [pre("p1", "1.0.23")]}
        with self.assertRaisesRegex(S.Abort, "not VALID"):
            S.select_build(r, "1.0.23", "37")

    def test_no_build(self):
        with self.assertRaises(S.Abort):
            S.select_build({"data": []}, "1.0.23", "37")


class PlanReview(unittest.TestCase):
    def test_creates_when_none_open(self):
        self.assertIsNone(S.plan_review_submission([sub("s0", "COMPLETE")], {}, "v1"))

    def test_reuses_open_with_same_version_or_empty(self):
        s = [sub("s1", "READY_FOR_REVIEW")]
        self.assertEqual(S.plan_review_submission(s, {"s1": {"data": []}}, "v1")["id"], "s1")
        self.assertEqual(S.plan_review_submission(
            s, {"s1": {"data": [item("i1", "v1")]}}, "v1")["id"], "s1")

    def test_foreign_or_unresolved_items_fail(self):
        s = [sub("s1", "READY_FOR_REVIEW")]
        for it in (item("i1", "v-other"), item("i2", None)):
            with self.assertRaisesRegex(S.Abort, "unexpected item"):
                S.plan_review_submission(s, {"s1": {"data": [it]}}, "v1")

    def test_in_flight_and_duplicate_open_fail(self):
        with self.assertRaises(S.Abort):
            S.plan_review_submission([sub("s1", "WAITING_FOR_REVIEW")], {}, "v1")
        with self.assertRaises(S.Abort):
            S.plan_review_submission([sub("s1", "READY_FOR_REVIEW"), sub("s2", "READY_FOR_REVIEW")], {}, "v1")


class FakeApi:
    def __init__(self, builds, subs=(), items=None):
        self.calls, self.builds, self.subs, self.items = [], builds, list(subs), items or {}
        self.bodies = []

    def __call__(self, method, path, body=None, params=None):
        self.calls.append((method, path))
        self.bodies.append((method, path, body))
        if path == "builds":
            return self.builds
        if path.endswith("/appStoreVersions") and method == "GET":
            return {"data": []}
        if path == "appStoreVersions":
            return {"data": {"id": "v1", "attributes": {}}}
        if path.endswith("appStoreVersionLocalizations") and method == "GET":
            return {"data": [{"id": "l1", "attributes": {"locale": "en-US",
                                                          "keywords": "k", "promotionalText": "p"}}]}
        if path == "reviewSubmissions" and method == "GET":
            return {"data": self.subs}
        if path.endswith("/items"):
            return self.items.get(path.split("/")[1], {"data": []})
        if path == "reviewSubmissions":
            return {"data": {"id": "snew", "attributes": {}}}
        if method == "PATCH" and path.startswith("reviewSubmissions/"):
            return {"data": {"attributes": {"submitted": True}}}
        return {"data": {"id": "x", "attributes": {}}}



ENV = {"APP_ID": "1", "IN_VERSION": "1.0.23", "IN_BUILD": "37", "IN_WHATS_NEW": "n", "IN_SUBMIT": "true"}


class Run(unittest.TestCase):
    good = {"data": [build("b1", "37", "p1")], "included": [pre("p1", "1.0.23")]}

    def patches(self, api, prefix):
        return [b for m, p, b in api.bodies if m == "PATCH" and p.startswith(prefix)]

    def test_wrong_version_build_aborts_before_any_write(self):
        api = FakeApi({"data": [build("b1", "37", "p1")], "included": [pre("p1", "1.0.22")]})
        with self.assertRaises(S.Abort):
            S.run(ENV, api)
        self.assertEqual([c for c in api.calls if c[0] != "GET"], [])

    def test_unexpected_review_item_aborts_before_submit(self):
        api = FakeApi(self.good, [sub("s1", "READY_FOR_REVIEW")],
                      {"s1": {"data": [item("i1", "other")]}})
        with self.assertRaises(S.Abort):
            S.run(ENV, api)
        self.assertNotIn(("PATCH", "reviewSubmissions/s1"), api.calls)

    def test_happy_path_submits(self):
        api = FakeApi(self.good)
        S.run(ENV, api)
        self.assertIn(("PATCH", "appStoreVersions/v1/relationships/build"), api.calls)
        self.assertIn(("PATCH", "reviewSubmissions/snew"), api.calls)

    def test_prepare_only_never_touches_review_submissions(self):
        api = FakeApi(self.good)
        S.run({**ENV, "IN_SUBMIT": "false"}, api)
        self.assertIn(("PATCH", "appStoreVersions/v1/relationships/build"), api.calls)
        self.assertEqual([c for c in api.calls if "reviewSubmission" in c[1]], [])

    def test_new_version_auto_releases_after_approval(self):
        api = FakeApi(self.good)
        S.run({**ENV, "IN_SUBMIT": "false"}, api)
        created = [b for m, p, b in api.bodies if m == "POST" and p == "appStoreVersions"]
        self.assertEqual(created[0]["data"]["attributes"]["releaseType"], "AFTER_APPROVAL")

    def test_only_whats_new_is_sent(self):
        api = FakeApi(self.good)
        S.run({**ENV, "IN_SUBMIT": "false"}, api)
        attrs = self.patches(api, "appStoreVersionLocalizations/")[0]["data"]["attributes"]
        self.assertEqual(attrs, {"whatsNew": "n"})
        self.assertEqual([c for c in api.calls if "ageRating" in c[1] or "appInfo" in c[1]], [])

    def test_page_without_a_support_url_gets_the_primary_one(self):
        class GapApi(FakeApi):
            def __call__(self, method, path, body=None, params=None):
                if path.endswith("appStoreVersionLocalizations") and method == "GET":
                    self.calls.append((method, path))
                    return {"data": [
                        {"id": "l1", "attributes": {"locale": "en-US",
                                                    "supportUrl": "https://example.test/support"}},
                        {"id": "l2", "attributes": {"locale": "zh-Hant", "supportUrl": None}}]}
                return super().__call__(method, path, body, params)

        api = GapApi(self.good)
        S.run({**ENV, "IN_SUBMIT": "false"}, api)
        self.assertEqual(self.patches(api, "appStoreVersionLocalizations/l1")[0]["data"]["attributes"],
                         {"whatsNew": "n"})
        self.assertEqual(self.patches(api, "appStoreVersionLocalizations/l2")[0]["data"]["attributes"],
                         {"whatsNew": "n", "supportUrl": "https://example.test/support"})

    def test_bad_inputs_rejected(self):
        for k, v in (("IN_VERSION", "1.0\nx=y"), ("IN_BUILD", "37; rm")):
            with self.assertRaises(S.Abort):
                S.run({**ENV, k: v}, FakeApi(self.good))

    def test_the_workflow_switches_reach_run(self):
        base = {k: "x" for k in ("APP_ID", "IN_VERSION", "IN_BUILD", "IN_WHATS_NEW", "IN_SUBMIT")}
        self.assertEqual(S.read_env(base)["IN_REPLACE_IN_REVIEW"], "false")
        self.assertEqual(S.read_env({**base, "IN_REPLACE_IN_REVIEW": "true"})["IN_REPLACE_IN_REVIEW"], "true")
        workflow = open(os.path.join(os.path.dirname(__file__), "..", "..",
                                     ".github", "workflows", "asc-submit.yml"), encoding="utf-8").read()
        for name in ("IN_REPLACE_IN_REVIEW", "IN_SUBMIT", "IN_WHATS_NEW"):
            self.assertIn(f"{name}: ", workflow)


class WithdrawApi(FakeApi):
    """A fake whose in-flight submission leaves the queue once it is canceled."""

    def __init__(self, *a, version_name="1.0.23", clears=True, **k):
        super().__init__(*a, **k)
        self.version_name, self.clears = version_name, clears

    def __call__(self, method, path, body=None, params=None):
        if path.endswith("/items") and (params or {}).get("include") == "appStoreVersion":
            self.calls.append((method, path))
            resp = dict(self.items.get(path.split("/")[1], {"data": []}))
            resp["included"] = [{"id": "v1", "type": "appStoreVersions",
                                 "attributes": {"versionString": self.version_name}}]
            return resp
        out = super().__call__(method, path, body, params)
        if method == "PATCH" and path.startswith("reviewSubmissions/") \
                and body["data"]["attributes"].get("canceled") and self.clears:
            self.subs = [s for s in self.subs if s["id"] != path.split("/")[1]]
        return out


class Withdraw(unittest.TestCase):
    waiting = {"s1": {"data": [item("i1", "v1")]}}

    def canceled(self, api):
        return [p for m, p, b in api.bodies
                if m == "PATCH" and p.startswith("reviewSubmissions/")
                and b["data"]["attributes"].get("canceled")]

    def test_withdraws_the_waiting_submission_for_the_same_version(self):
        api = WithdrawApi(Run.good, [sub("s1", "WAITING_FOR_REVIEW")], self.waiting)
        self.assertTrue(S.withdraw_waiting_submission(api, "1", "1.0.23", sleep=lambda _: None))
        self.assertEqual(self.canceled(api), ["reviewSubmissions/s1"])

    def test_nothing_waiting_changes_nothing(self):
        api = WithdrawApi(Run.good)
        self.assertFalse(S.withdraw_waiting_submission(api, "1", "1.0.23", sleep=lambda _: None))
        self.assertEqual([c for c in api.calls if c[0] != "GET"], [])

    def test_other_version_review_started_or_foreign_item_is_not_withdrawn(self):
        cases = (
            WithdrawApi(Run.good, [sub("s1", "WAITING_FOR_REVIEW")], self.waiting,
                        version_name="1.0.22"),
            WithdrawApi(Run.good, [sub("s1", "IN_REVIEW")], self.waiting),
            WithdrawApi(Run.good, [sub("s1", "UNRESOLVED_ISSUES")], self.waiting),
            WithdrawApi(Run.good, [sub("s1", "WAITING_FOR_REVIEW")],
                        {"s1": {"data": [item("i1", None)]}}),
            WithdrawApi(Run.good, [sub("s1", "WAITING_FOR_REVIEW")], {}),
            WithdrawApi(Run.good, [sub("s1", "WAITING_FOR_REVIEW"),
                                   sub("s2", "WAITING_FOR_REVIEW")], self.waiting),
        )
        for api in cases:
            with self.assertRaises(S.Abort):
                S.withdraw_waiting_submission(api, "1", "1.0.23", sleep=lambda _: None)
            self.assertEqual([c for c in api.calls if c[0] != "GET"], [])

    def test_a_withdrawal_that_never_clears_aborts(self):
        api = WithdrawApi(Run.good, [sub("s1", "WAITING_FOR_REVIEW")], self.waiting, clears=False)
        with self.assertRaisesRegex(S.Abort, "still in flight"):
            S.withdraw_waiting_submission(api, "1", "1.0.23", sleep=lambda _: None, attempts=3)

    def test_run_withdraws_only_when_asked(self):
        api = WithdrawApi(Run.good, [sub("s1", "WAITING_FOR_REVIEW")], self.waiting)
        with self.assertRaises(S.Abort):
            S.run(ENV, api)
        self.assertEqual(self.canceled(api), [])
        api = WithdrawApi(Run.good, [sub("s1", "WAITING_FOR_REVIEW")], self.waiting)
        import unittest.mock
        with unittest.mock.patch.object(S.time, "sleep", lambda _: None):
            S.run({**ENV, "IN_REPLACE_IN_REVIEW": "true"}, api)
        self.assertEqual(self.canceled(api), ["reviewSubmissions/s1"])
        self.assertIn(("PATCH", "reviewSubmissions/snew"), api.calls)


if __name__ == "__main__":
    unittest.main()
