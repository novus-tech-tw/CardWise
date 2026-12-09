"""asc.py host restriction and request behaviour (no network, no cryptography)."""
import io
import os
import sys
import unittest
import urllib.error

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "asc"))
import asc  # noqa: E402


class FakeResp:
    def __init__(self, status=200, raw=b'{"ok": true}'):
        self.status, self._raw = status, raw

    def read(self):
        return self._raw

    def __enter__(self):
        return self

    def __exit__(self, *a):
        return False


class HostRestriction(unittest.TestCase):
    def setUp(self):
        self.sent = []
        self._orig = asc._open
        asc._open = lambda r: (self.sent.append(r), FakeResp())[1]

    def tearDown(self):
        asc._open = self._orig

    def test_api_path_is_sent_with_token(self):
        st, body = asc.req("GET", "/v1/apps", _token="T")
        self.assertEqual((st, body), (200, {"ok": True}))
        self.assertEqual(self.sent[0].full_url, "https://api.appstoreconnect.apple.com/v1/apps")
        self.assertEqual(self.sent[0].get_header("Authorization"), "Bearer T")

    def test_foreign_hosts_are_refused_before_any_request(self):
        for url in ("https://evil.example/v1/apps",
                    "http://api.appstoreconnect.apple.com/v1/apps",
                    "https://api.appstoreconnect.apple.com.evil.example/v1/apps",
                    "https://api.appstoreconnect.apple.com@evil.example/v1/apps",
                    "https://user:pw@api.appstoreconnect.apple.com/v1/apps",
                    "https://api.appstoreconnect.apple.com:8443/v1/apps",
                    "file:///etc/passwd"):
            with self.subTest(url=url):
                with self.assertRaises(ValueError):
                    asc.req("GET", url, _token="T")
        self.assertEqual(self.sent, [])

    def test_empty_body_does_not_crash(self):
        asc._open = lambda r: FakeResp(204, b"")
        self.assertEqual(asc.req("DELETE", "/v1/x", _token="T"), (204, b""))

    def test_http_error_returns_status(self):
        def boom(r):
            raise urllib.error.HTTPError(r.full_url, 409, "c", {}, io.BytesIO(b"conflict"))
        asc._open = boom
        self.assertEqual(asc.req("POST", "/v1/x", {}, _token="T"), (409, "conflict"))

    def test_redirects_are_not_followed(self):
        h = asc._NoRedirect()
        self.assertIsNone(h.redirect_request(None, None, 302, "Found", {}, "https://evil.example/"))


if __name__ == "__main__":
    unittest.main()
