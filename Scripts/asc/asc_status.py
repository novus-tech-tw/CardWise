#!/usr/bin/env python3
"""Read-only App Store Connect probe, run by .github/workflows/asc-status.yml.

Strictly GET requests through asc.req (host-restricted). Env: ASC_KEY_ID,
ASC_ISSUER_ID, ASC_KEY_P8 (base64), APP_ID.
"""
import json
import os
import sys
import urllib.parse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import asc  # noqa: E402


def get(path, token, **params):
    url = "/v1/" + path + ("?" + urllib.parse.urlencode(params) if params else "")
    status, payload = asc.req("GET", url, _token=token)
    if status != 200:
        sys.exit(f"GET {path} -> HTTP {status}")
    return payload


def main():
    app = os.environ["APP_ID"]
    token = asc.token()
    # Field names on appStoreVersions have churned (appStoreState vs
    # appVersionState), so print the whole attribute bag.
    print("=== App Store versions (newest first) ===")
    for v in get(f"apps/{app}/appStoreVersions", token, limit=5).get("data", []):
        print(json.dumps({"id": v["id"], **v["attributes"]}, indent=2, sort_keys=True))
        print("-" * 60)
    print("=== Recent builds ===")
    builds = get("builds", token, **{
        "filter[app]": app, "limit": 5, "sort": "-uploadedDate",
        "fields[builds]": "version,uploadedDate,processingState,expired"})
    for b in builds.get("data", []):
        print(b["id"], json.dumps(b["attributes"], sort_keys=True))
    print("=== Review submissions ===")
    subs = get("reviewSubmissions", token, **{"filter[app]": app, "limit": 5})
    for sub in subs.get("data", []):
        print(sub["id"], json.dumps(sub["attributes"], sort_keys=True))


if __name__ == "__main__":
    main()
