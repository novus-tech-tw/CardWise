#!/usr/bin/env python3
"""Prepare an App Store version and (optionally) submit it for review.

Run by .github/workflows/asc-submit.yml. All network access goes through
asc.req (host-restricted to api.appstoreconnect.apple.com); the pure decision
logic below is unit-tested with fake responses (Scripts/tests/test_asc_submit.py).
Ported from the Orbit app's helper, without its store-listing sync and
age-rating override (CardWise keeps its listing in App Store Connect and is 4+).

Env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 (base64), APP_ID, IN_VERSION,
IN_BUILD, IN_WHATS_NEW, IN_SUBMIT, and optionally IN_REPLACE_IN_REVIEW.
"""
import os
import re
import sys
import time
import urllib.parse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import asc  # noqa: E402

VERSION_RE = re.compile(r"^[0-9]+(\.[0-9]+){1,2}$")
BUILD_RE = re.compile(r"^[0-9]+$")
# reviewSubmission states in which Apple still holds or may act on the submission.
IN_FLIGHT_STATES = {"WAITING_FOR_REVIEW", "IN_REVIEW", "UNRESOLVED_ISSUES"}


class Abort(Exception):
    pass


def validate_inputs(version, build):
    if not VERSION_RE.match(version):
        raise Abort(f"version {version!r} is not a dotted numeric version like 1.0.23")
    if not BUILD_RE.match(build):
        raise Abort(f"build {build!r} is not a plain build number")


def select_build(resp, version, build):
    """Return the single build whose number AND preReleaseVersion match.

    `resp` is a builds response fetched with include=preReleaseVersion. The
    request filters server-side, but every candidate is re-checked here so a
    changed or ignored filter cannot silently attach the wrong build.
    """
    pre = {i["id"]: i["attributes"].get("version")
           for i in resp.get("included", []) if i.get("type") == "preReleaseVersions"}
    matches = []
    for b in resp.get("data", []):
        rel = (b.get("relationships", {}).get("preReleaseVersion", {})
               .get("data") or {})
        if (b["attributes"].get("version") == build
                and pre.get(rel.get("id")) == version):
            matches.append(b)
    if not matches:
        raise Abort(f"no build {build} with preReleaseVersion {version} on ASC "
                    "(still processing, or the build belongs to another version)")
    if len(matches) > 1:
        ids = ", ".join(b["id"] for b in matches)
        raise Abort(f"{len(matches)} builds match {version} ({build}): {ids}; refusing to guess")
    b = matches[0]
    state = b["attributes"].get("processingState")
    if state != "VALID":
        raise Abort(f"build {build} is {state}, not VALID: wait for processing to finish")
    return b


def plan_review_submission(subs, items_by_sub, version_id):
    """Decide which reviewSubmission to use; fail on anything unexpected.

    subs: reviewSubmissions data list. items_by_sub: id -> reviewSubmissionItems
    response (fetched with include=appStoreVersion) for every non-terminal
    submission. Returns an open READY_FOR_REVIEW submission to reuse, or None
    to create one. Unknown or foreign items fail closed.
    """
    reuse = None
    for s in subs:
        state = s["attributes"].get("state")
        if state in IN_FLIGHT_STATES:
            raise Abort(f"reviewSubmission {s['id']} is already {state}; "
                        "resolve it in App Store Connect first")
        if state != "READY_FOR_REVIEW":
            continue
        if reuse is not None:
            raise Abort("more than one open READY_FOR_REVIEW reviewSubmission "
                        f"({reuse['id']}, {s['id']}); clean up in App Store Connect")
        for item in items_by_sub.get(s["id"], {}).get("data", []):
            rel = item.get("relationships", {}).get("appStoreVersion", {}).get("data") or {}
            if rel.get("type") != "appStoreVersions" or rel.get("id") != version_id:
                raise Abort(f"open reviewSubmission {s['id']} holds an unexpected item "
                            f"{item.get('id')} ({item.get('type')}); refusing to submit it")
        reuse = s
    return reuse


def withdraw_waiting_submission(api, app, version, sleep=time.sleep, attempts=30):
    """Withdraw the submission that is waiting for review, to replace its build.

    Only on explicit request (IN_REPLACE_IN_REVIEW=true). Withdraws a single
    WAITING_FOR_REVIEW submission whose every item is the app version named
    by the `version` input; anything else (a review already started, unresolved
    issues, another version or item type) fails closed before any write.
    Returns True when a submission was withdrawn.
    """
    def in_flight():
        subs = api("GET", "reviewSubmissions", params={"filter[app]": app, "limit": 20})["data"]
        return [s for s in subs
                if s["attributes"].get("state") in IN_FLIGHT_STATES | {"CANCELING"}]

    flight = in_flight()
    if not flight:
        print("replace_in_review: nothing is waiting for review")
        return False
    if len(flight) > 1:
        raise Abort(f"{len(flight)} review submissions are in flight; "
                    "resolve them in App Store Connect first")
    s = flight[0]
    state = s["attributes"].get("state")
    if state != "WAITING_FOR_REVIEW":
        raise Abort(f"reviewSubmission {s['id']} is {state}, not WAITING_FOR_REVIEW; "
                    "it cannot be replaced from here")
    resp = api("GET", f"reviewSubmissions/{s['id']}/items",
               params={"include": "appStoreVersion", "limit": 50})
    names = {i["id"]: i.get("attributes", {}).get("versionString")
             for i in resp.get("included", []) if i.get("type") == "appStoreVersions"}
    items = resp.get("data", [])
    if not items:
        raise Abort(f"reviewSubmission {s['id']} lists no items; refusing to withdraw it")
    for item in items:
        rel = item.get("relationships", {}).get("appStoreVersion", {}).get("data") or {}
        if rel.get("type") != "appStoreVersions" or names.get(rel.get("id")) != version:
            raise Abort(f"reviewSubmission {s['id']} holds {item.get('id')}, which is not "
                        f"app version {version}; refusing to withdraw it")
    api("PATCH", f"reviewSubmissions/{s['id']}", {"data": {
        "type": "reviewSubmissions", "id": s["id"],
        "attributes": {"canceled": True}}})
    print(f"withdrew reviewSubmission {s['id']} (version {version}) from review")
    for _ in range(attempts):
        if not in_flight():
            return True
        sleep(10)
    raise Abort(f"reviewSubmission {s['id']} was still in flight after the withdrawal; "
                "check App Store Connect, then run again")


class Api:
    def __init__(self):
        self.token = asc.token()

    def __call__(self, method, path, body=None, params=None):
        url = "/v1/" + path
        if params:
            url += "?" + urllib.parse.urlencode(params)
        status, payload = asc.req(method, url, body, _token=self.token)
        if not 200 <= status < 300:
            print(f"!! {method} {path} -> {status}\n{payload}")
            raise Abort(f"{method} {path} failed with HTTP {status}")
        return payload if isinstance(payload, dict) else {}


def run(env, api):
    app, version, build = env["APP_ID"], env["IN_VERSION"], env["IN_BUILD"]
    whats_new = env["IN_WHATS_NEW"]
    submit = env["IN_SUBMIT"].lower() == "true"
    validate_inputs(version, build)

    # 0. Read-only: pick and verify the build before mutating anything ------
    resp = api("GET", "builds", params={
        "filter[app]": app, "filter[version]": build,
        "filter[preReleaseVersion.version]": version,
        "include": "preReleaseVersion", "limit": 10})
    b = select_build(resp, version, build)
    print(f"build {build} ({b['id']}) preReleaseVersion={version} "
          f"uploadedDate={b['attributes'].get('uploadedDate')} "
          f"processingState={b['attributes'].get('processingState')}")

    # 0b. Only on request: take the waiting version back so it can be edited --
    if env.get("IN_REPLACE_IN_REVIEW", "false").lower() == "true":
        withdraw_waiting_submission(api, app, version)

    # 1. Find or create the version ------------------------------------------
    vers = api("GET", f"apps/{app}/appStoreVersions", params={
        "filter[versionString]": version, "filter[platform]": "IOS", "limit": 10})["data"]
    vers = [v for v in vers if v["attributes"]["versionString"] == version]
    if len(vers) > 1:
        raise Abort(f"{len(vers)} appStoreVersions named {version}; refusing to guess")
    if vers:
        v = vers[0]
        print(f"version {version} already exists ({v['id']}), "
              f"state={v['attributes'].get('appVersionState')}")
    else:
        v = api("POST", "appStoreVersions", {"data": {
            "type": "appStoreVersions",
            "attributes": {"platform": "IOS", "versionString": version,
                           "releaseType": "AFTER_APPROVAL"},
            "relationships": {"app": {"data": {"type": "apps", "id": app}}},
        }})["data"]
        print(f"created version {version} ({v['id']})")
    vid = v["id"]

    # 2. Release notes on every locale ---------------------------------------
    locs = api("GET", f"appStoreVersions/{vid}/appStoreVersionLocalizations",
               params={"limit": 50})["data"]
    if not locs:
        locs = [api("POST", "appStoreVersionLocalizations", {"data": {
            "type": "appStoreVersionLocalizations",
            "attributes": {"locale": "en-US"},
            "relationships": {"appStoreVersion": {
                "data": {"type": "appStoreVersions", "id": vid}}},
        }})["data"]]
    # Review refuses a version whose language pages lack a support URL
    # (ENTITY_ERROR.ATTRIBUTE.REQUIRED supportUrl, seen on the Orbit app for a
    # page App Store Connect created for a new language). Fill any gap from the
    # primary language.
    primary = next((l["attributes"] for l in locs if l["attributes"].get("locale") == "en-US"),
                   locs[0]["attributes"] if locs else {})
    support_url = primary.get("supportUrl")
    for loc in locs:
        locale = loc["attributes"]["locale"]
        attrs = {"whatsNew": whats_new}
        if support_url and not loc["attributes"].get("supportUrl"):
            attrs["supportUrl"] = support_url
        api("PATCH", f"appStoreVersionLocalizations/{loc['id']}", {"data": {
            "type": "appStoreVersionLocalizations", "id": loc["id"],
            "attributes": attrs}})
        print(f"{', '.join(attrs)} set for {locale}")

    # 3. Attach the verified build -------------------------------------------
    api("PATCH", f"appStoreVersions/{vid}/relationships/build",
        {"data": {"type": "builds", "id": b["id"]}})
    print(f"attached build {build} ({b['id']})")

    # 4. Submit (only on request) --------------------------------------------
    if not submit:
        print("\nsubmit=false - version prepared but NOT submitted.")
        return
    subs = api("GET", "reviewSubmissions",
               params={"filter[app]": app, "limit": 20})["data"]
    items = {}
    for s in subs:
        if s["attributes"].get("state") == "READY_FOR_REVIEW":
            items[s["id"]] = api("GET", f"reviewSubmissions/{s['id']}/items",
                                 params={"include": "appStoreVersion", "limit": 50})
            print(f"open reviewSubmission {s['id']} items: "
                  f"{[i.get('id') for i in items[s['id']].get('data', [])]}")
    sub = plan_review_submission(subs, items, vid)
    if sub:
        print(f"reusing open reviewSubmission {sub['id']}")
    else:
        sub = api("POST", "reviewSubmissions", {"data": {
            "type": "reviewSubmissions",
            "relationships": {"app": {"data": {"type": "apps", "id": app}}},
        }})["data"]
        print(f"created reviewSubmission {sub['id']}")
    already = any(i.get("relationships", {}).get("appStoreVersion", {}).get("data", {})
                  .get("id") == vid for i in items.get(sub["id"], {}).get("data", []))
    if already:
        print("version already in the submission")
    else:
        api("POST", "reviewSubmissionItems", {"data": {
            "type": "reviewSubmissionItems",
            "relationships": {
                "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sub["id"]}},
                "appStoreVersion": {"data": {"type": "appStoreVersions", "id": vid}},
            }}})
        print("added version to the submission")
    done = api("PATCH", f"reviewSubmissions/{sub['id']}", {"data": {
        "type": "reviewSubmissions", "id": sub["id"],
        "attributes": {"submitted": True}}})
    print("SUBMITTED:", done["data"]["attributes"])


def read_env(environ):
    """The inputs run() acts on; the optional switches default to off."""
    env = {k: environ[k] for k in (
        "APP_ID", "IN_VERSION", "IN_BUILD", "IN_WHATS_NEW", "IN_SUBMIT")}
    for optional in ("IN_REPLACE_IN_REVIEW",):
        env[optional] = environ.get(optional, "false")
    return env


def main():
    try:
        run(read_env(os.environ), Api())
    except Abort as e:
        sys.exit(f"ABORT: {e}")


if __name__ == "__main__":
    main()
