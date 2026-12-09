#!/usr/bin/env python3
"""asc.py — minimal App Store Connect API client (no secrets in this repo).

Auth comes from env vars — never hardcode the key:
  ASC_KEY_ID     App Store Connect API key id (e.g. ABC1D23EF4)
  ASC_ISSUER_ID  issuer id (UUID, shown on Users and Access -> Integrations)
  ASC_KEY_PATH   path to the AuthKey_XXXX.p8   (or set ASC_KEY_P8 = base64 of it)

Ported from the Orbit app. CardWise's CI key has the App Manager role, which
covers versions, builds and review submissions. Requires `cryptography`
(`pip install cryptography`; CI installs the hash-locked requirements-asc.txt).

CLI (a thin authenticated curl):
  export ASC_KEY_ID=... ASC_ISSUER_ID=... ASC_KEY_PATH=~/AuthKey_XXXX.p8
  python3 asc.py GET  /v1/apps
  python3 asc.py GET  /v1/apps/6776198130/appStoreVersions
  python3 asc.py PATCH /v1/appStoreVersions/ID '{"data":{"type":"appStoreVersions","id":"ID","attributes":{"copyright":"2026 Example"}}}'

As a module:
  import asc
  st, body = asc.req("GET", "/v1/apps")
  asc.upload_asset("subscriptionAppStoreReviewScreenshots",
                   {"subscription": SUB_ID}, "/path/to/shot.png")

Reusable bits worth keeping:
- ES256 JWT minting (note: ASC wants the raw r||s signature, not DER).
- The reserve -> PUT parts -> commit(md5) dance every ASC asset upload uses
  (app screenshots, IAP review screenshots, ...).

GOTCHA: the *first* in-app-purchase submission must bundle the subscriptions with
the app version through the ASC **web UI** (version page -> "In-App Purchases and
Subscriptions" -> submit). The reviewSubmissions API rejects subscription items,
so a pure-API submit ships the app WITHOUT its IAPs. Screenshots, metadata,
pricing, age rating, and review screenshots are all fine via this client.
"""
import base64, hashlib, json, os, sys, time, urllib.parse, urllib.request, urllib.error
from pathlib import Path

API = "https://api.appstoreconnect.apple.com"
API_HOST = "api.appstoreconnect.apple.com"


def _key_bytes():
    p = os.environ.get("ASC_KEY_PATH")
    if p:
        return Path(p).expanduser().read_bytes()
    b64 = os.environ.get("ASC_KEY_P8")
    if b64:
        return base64.b64decode(b64)
    raise SystemExit("set ASC_KEY_PATH (path to the .p8) or ASC_KEY_P8 (base64 of it)")


def _b64u(b):
    return base64.urlsafe_b64encode(b).rstrip(b"=")


def token(ttl=1000):
    """Mint an ES256 JWT for the ASC API (valid ttl seconds, max 1200)."""
    kid, iss = os.environ.get("ASC_KEY_ID"), os.environ.get("ASC_ISSUER_ID")
    if not kid or not iss:
        raise SystemExit("set ASC_KEY_ID and ASC_ISSUER_ID env vars")
    # Imported lazily so the pure request/validation logic is importable (and
    # unit-testable) without the cryptography package installed.
    from cryptography.hazmat.primitives.serialization import load_pem_private_key
    from cryptography.hazmat.primitives.asymmetric import ec
    from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature
    from cryptography.hazmat.primitives import hashes
    now = int(time.time())
    hdr = {"alg": "ES256", "kid": kid, "typ": "JWT"}
    pl = {"iss": iss, "iat": now, "exp": now + ttl, "aud": "appstoreconnect-v1"}
    signing = (_b64u(json.dumps(hdr, separators=(",", ":")).encode()) + b"."
               + _b64u(json.dumps(pl, separators=(",", ":")).encode()))
    key = load_pem_private_key(_key_bytes(), password=None)
    r, s = decode_dss_signature(key.sign(signing, ec.ECDSA(hashes.SHA256())))
    return (signing + b"." + _b64u(r.to_bytes(32, "big") + s.to_bytes(32, "big"))).decode()


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    """Never follow redirects: urllib would forward the Authorization header."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


_opener = urllib.request.build_opener(_NoRedirect)


def _open(request):
    """Single network seam for authenticated calls (replaced in unit tests)."""
    return _opener.open(request)


def check_api_url(url):
    """Return url if it is an https URL on the ASC API host, else raise.

    The bearer token must never be attached to any other host.
    """
    parts = urllib.parse.urlsplit(url)
    if (parts.scheme != "https" or parts.hostname != API_HOST
            or parts.username is not None or parts.password is not None
            or parts.port not in (None, 443)):
        raise ValueError(f"refusing to send the ASC token to {parts.hostname!r}; "
                         f"only https://{API_HOST}/ is allowed")
    return url


def req(method, url, body=None, _token=None):
    if url.startswith("/"):
        url = API + url
    check_api_url(url)  # before the token is minted or any request is built
    headers = {"Authorization": "Bearer " + (_token or token())}
    data = None
    if body is not None:
        data = json.dumps(body).encode()
        headers["Content-Type"] = "application/json"
    r = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with _open(r) as resp:
            raw = resp.read()
            return resp.status, (json.loads(raw) if raw[:1] in (b"{", b"[") else raw)
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode()


_REL_TYPE = {
    "subscription": "subscriptions",
    "appScreenshotSet": "appScreenshotSets",
    "appStoreVersion": "appStoreVersions",
}


def upload_asset(asset_type, relationships, file_path, _token=None):
    """reserve -> upload parts -> commit(md5) for any ASC asset resource.

    relationships maps a relationship name to the related id, e.g.
      {"subscription": SUB_ID}        for subscriptionAppStoreReviewScreenshots
      {"appScreenshotSet": SET_ID}    for appScreenshots
    Returns the new asset id.
    """
    tok = _token or token()
    data = Path(file_path).read_bytes()
    rels = {k: {"data": {"type": _REL_TYPE.get(k, k + "s"), "id": v}}
            for k, v in relationships.items()}
    st, d = req("POST", "/v1/" + asset_type, {
        "data": {"type": asset_type,
                 "attributes": {"fileName": os.path.basename(file_path),
                                "fileSize": len(data)},
                 "relationships": rels}}, _token=tok)
    if st not in (200, 201):
        raise RuntimeError(f"reserve failed {st}: {d}")
    aid = d["data"]["id"]
    for op in d["data"]["attributes"]["uploadOperations"]:
        chunk = data[op["offset"]:op["offset"] + op["length"]]
        h = {hh["name"]: hh["value"] for hh in op["requestHeaders"]}
        urllib.request.urlopen(
            urllib.request.Request(op["url"], data=chunk, headers=h, method=op["method"]))
    st, d = req("PATCH", f"/v1/{asset_type}/{aid}", {
        "data": {"type": asset_type, "id": aid,
                 "attributes": {"uploaded": True,
                                "sourceFileChecksum": hashlib.md5(data).hexdigest()}}},
                _token=tok)
    if st not in (200, 201):
        raise RuntimeError(f"commit failed {st}: {d}")
    return aid


if __name__ == "__main__":
    if len(sys.argv) < 3:
        print(__doc__)
        sys.exit(1)
    method, path = sys.argv[1].upper(), sys.argv[2]
    body = json.loads(sys.argv[3]) if len(sys.argv) > 3 else None
    status, payload = req(method, path, body)
    print(status)
    print(json.dumps(payload, indent=2) if isinstance(payload, (dict, list)) else payload)
