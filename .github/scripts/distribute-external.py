#!/usr/bin/env python3
"""Give the build this run uploaded to the public TestFlight link (owner 2026-12-07).

Why: the owner wants a TestFlight link to share. Internal groups get builds
on their own; an external group gets a build only when someone adds it and
submits it for Beta App Review, and only an external group can have a
public link. The same arrangement playerz-ios has run since 2026-11-13.

What it does, once the upload has finished processing (it waits up to 30
minutes):
  1. finds the app by its bundle id (BUNDLE_ID), so no App Store id is
     written into this public repo;
  2. finds the external group PUBLIC_GROUP («Публичен линк»), or creates it
     with its public link switched on;
  3. sets the build's «What to Test» from WHATS_NEW (the merge's message,
     without its trailers);
  4. adds the build to the group and submits it for Beta App Review;
  5. prints the group's public link for the run summary.

Apple reviews the first build of a version; later builds of that version
usually pass at once. The link works for testers once a build is approved.
The review needs the «Test Information» page (contact, demo account) filled
in App Store Connect — by the owner, never from here: this repo is public,
and a reviewer's password must not pass through it (owner 2026-12-07). Until
it is, the submission is refused and this step says why.

A failure here never touches the upload or the internal groups.

Signing: the openssl-signed JWT of revoke-run-certificate.py, imported from
it, so no third-party package runs with the key.

Env: ASC_KEY_PATH, ASC_KEY_ID, ASC_ISSUER_ID, BUNDLE_ID, BUILD_NUMBER,
BETA_DESCRIPTION (set only where App Store Connect has none),
PUBLIC_GROUP (default «Публичен линк»), WHATS_NEW, GITHUB_STEP_SUMMARY
(optional: the link is written there).

`--self-test` runs the whole flow against a stubbed App Store Connect.
"""
from __future__ import annotations

import importlib.util
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Callable

API = "https://api.appstoreconnect.apple.com/v1"
DEFAULT_GROUP = "Публичен линк"
TRAILERS = ("Co-Authored-By:", "Claude-Session:", "Signed-off-by:")

Call = Callable[[str, str, "dict | None"], "tuple[int, dict | None]"]


def http_call(token: Callable[[], str]) -> Call:
    def call(method: str, path: str, body: dict | None = None):
        req = urllib.request.Request(
            f"{API}/{path}", method=method,
            data=json.dumps(body).encode() if body is not None else None,
            headers={"Authorization": f"Bearer {token()}", "Content-Type": "application/json"},
        )
        try:
            with urllib.request.urlopen(req, timeout=30) as resp:
                text = resp.read()
                return resp.status, (json.loads(text) if text else None)
        except urllib.error.HTTPError as e:
            text = e.read()
            return e.code, (json.loads(text) if text else None)
    return call


def problem(answer) -> str:
    errors = (answer or {}).get("errors") or []
    return (errors[0].get("detail") or errors[0].get("title") or "") if errors else ""


def whats_new(message: str) -> str:
    """The merge's message for testers: what changed, not who wrote it."""
    lines = [line for line in (message or "").splitlines() if not line.startswith(TRAILERS)]
    return "\n".join(lines).strip()[:4000]


def ensure_description(call: Call, app: str, description: str, out=print) -> None:
    """The «Beta App Description» Apple requires before an external review
    (a 422 otherwise, measured on build 201.1). Set only where it is empty:
    a description the owner wrote in App Store Connect is never replaced.
    It lives on the app's beta localization, beside the feedback email."""
    if not description:
        return
    status, answer = call("GET", f"apps/{app}/betaAppLocalizations?limit=50", None)
    rows = (answer or {}).get("data") or []
    if any((r["attributes"].get("description") or "").strip() for r in rows):
        return
    if rows:
        row = next((r for r in rows if r["attributes"].get("locale") == "en-US"), rows[0])
        status, answer = call("PATCH", f"betaAppLocalizations/{row['id']}", {"data": {
            "type": "betaAppLocalizations", "id": row["id"], "attributes": {"description": description}}})
    else:
        status, answer = call("POST", "betaAppLocalizations", {"data": {
            "type": "betaAppLocalizations", "attributes": {"locale": "en-US", "description": description},
            "relationships": {"app": {"data": {"type": "apps", "id": app}}}}})
    if status >= 300:
        out(f"«Beta App Description» not set ({status}): {problem(answer)}")
    else:
        out("set the «Beta App Description»")


def distribute(call: Call, bundle_id: str, number: str, group_name: str, notes: str,
               sleep: Callable[[float], None] = time.sleep, out=print,
               description: str = "") -> tuple[int, str | None]:
    """The whole flow. Returns (exit code, public link or None)."""
    status, answer = call("GET", "apps?" + urllib.parse.urlencode({"filter[bundleId]": bundle_id}), None)
    apps = (answer or {}).get("data") or []
    if not apps:
        out(f"no app with bundle id {bundle_id} ({status}): {problem(answer)}")
        return 1, None
    app = apps[0]["id"]
    ensure_description(call, app, description, out)

    query = urllib.parse.urlencode({"filter[app]": app, "filter[version]": number,
                                    "fields[builds]": "processingState"})
    build = None
    for _ in range(60):  # 30 minutes
        status, answer = call("GET", f"builds?{query}", None)
        rows = (answer or {}).get("data") or []
        state = rows[0]["attributes"]["processingState"] if rows else None
        if state == "VALID":
            build = rows[0]["id"]
            break
        if state in ("FAILED", "INVALID"):
            out(f"build {number} did not process: {state}")
            return 1, None
        sleep(30)
    if not build:
        out(f"build {number} was not ready after 30 minutes; add it to «{group_name}» by hand")
        return 1, None

    status, answer = call("GET", f"apps/{app}/betaGroups?fields[betaGroups]=name,isInternalGroup,publicLink,"
                                 "publicLinkEnabled&limit=50", None)
    group = next((g for g in (answer or {}).get("data", [])
                  if g["attributes"]["name"] == group_name and not g["attributes"].get("isInternalGroup")), None)
    if group is None:
        status, answer = call("POST", "betaGroups", {"data": {
            "type": "betaGroups",
            "attributes": {"name": group_name, "publicLinkEnabled": True, "publicLinkLimitEnabled": False,
                           "feedbackEnabled": True},
            "relationships": {"app": {"data": {"type": "apps", "id": app}}}}})
        if status >= 300:
            out(f"could not create the external group «{group_name}» ({status}): {problem(answer)}")
            return 1, None
        group = answer["data"]
        out(f"created the external group «{group_name}» with a public link")
    elif not group["attributes"].get("publicLinkEnabled"):
        status, answer = call("PATCH", f"betaGroups/{group['id']}", {"data": {
            "type": "betaGroups", "id": group["id"], "attributes": {"publicLinkEnabled": True}}})
        if status < 300:
            group = answer["data"]
        else:
            out(f"could not switch on the public link ({status}): {problem(answer)}")

    if notes:
        status, answer = call("POST", "betaBuildLocalizations", {"data": {
            "type": "betaBuildLocalizations", "attributes": {"locale": "en-US", "whatsNew": notes},
            "relationships": {"build": {"data": {"type": "builds", "id": build}}}}})
        if status >= 300:
            out(f"«What to Test» not set ({status}): {problem(answer)}")

    status, answer = call("POST", f"betaGroups/{group['id']}/relationships/builds",
                          {"data": [{"type": "builds", "id": build}]})
    if status >= 300:
        out(f"could not add build {number} to «{group_name}» ({status}): {problem(answer)}")
        return 1, group["attributes"].get("publicLink")

    status, answer = call("POST", "betaAppReviewSubmissions", {"data": {
        "type": "betaAppReviewSubmissions",
        "relationships": {"build": {"data": {"type": "builds", "id": build}}}}})
    link = group["attributes"].get("publicLink")
    # One submission at a time: while an earlier build waits, Apple refuses
    # this one (409). It fails the step so the run says so — playerz builds
    # 22.1–25.1 sat unsubmitted while a 409 was read as "nothing to do".
    if status >= 300:
        out(f"could not submit build {number} for review ({status}): {problem(answer)}")
        return 1, link
    out(f"build {number} is in «{group_name}» and submitted for Beta App Review")
    return 0, link


def main() -> int:
    if "--self-test" in sys.argv:
        return self_test()
    env = os.environ
    spec = importlib.util.spec_from_file_location("revoke", Path(__file__).with_name("revoke-run-certificate.py"))
    revoke = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(revoke)
    # A JWT lives ten minutes; the wait for processing is longer, so each call signs anew.
    call = http_call(lambda: revoke.jwt(env["ASC_KEY_PATH"], env["ASC_KEY_ID"], env["ASC_ISSUER_ID"]))
    code, link = distribute(call, env["BUNDLE_ID"], env["BUILD_NUMBER"],
                            env.get("PUBLIC_GROUP") or DEFAULT_GROUP, whats_new(env.get("WHATS_NEW", "")),
                            description=(env.get("BETA_DESCRIPTION") or "").strip())
    if link:
        print(f"public link: {link}")
        if env.get("GITHUB_STEP_SUMMARY"):
            with open(env["GITHUB_STEP_SUMMARY"], "a") as fh:
                fh.write(f"\nPublic TestFlight link: {link}\n")
    return code


def self_test() -> int:
    """The flow against a stubbed App Store Connect: the group is created
    when missing and reused when present, the build waits for processing,
    and a refused submission fails the step."""
    def stub(groups: list, submit_status: int = 201, localizations: list | None = None):
        localizations = localizations if localizations is not None else []
        log: list = []
        processing = iter(["PROCESSING", "VALID"])

        def call(method, path, body):
            log.append((method, path.split("?")[0]))
            if path.startswith("apps?"):
                assert "filter%5BbundleId%5D=bg.agrent.app" in path, path
                return 200, {"data": [{"id": "app1"}]}
            if path.startswith("builds?"):
                return 200, {"data": [{"id": "b1", "attributes": {"processingState": next(processing)}}]}
            if path.startswith("apps/app1/betaAppLocalizations"):
                return 200, {"data": localizations}
            if path.startswith("apps/app1/betaGroups"):
                return 200, {"data": groups}
            if path == "betaGroups" and method == "POST":
                assert body["data"]["attributes"]["publicLinkEnabled"] is True
                return 201, {"data": {"id": "g-new", "attributes": {
                    "name": DEFAULT_GROUP, "publicLink": "https://testflight.apple.com/join/NEW"}}}
            if path == "betaAppReviewSubmissions":
                return submit_status, None if submit_status < 300 else {"errors": [{"detail": "already in review"}]}
            return 201, None
        return call, log

    quiet = lambda *_: None
    nap = lambda _: None

    call, log = stub([{"id": "gi", "attributes": {"name": DEFAULT_GROUP, "isInternalGroup": True}}])
    code, link = distribute(call, "bg.agrent.app", "140.1", DEFAULT_GROUP, "notes", sleep=nap, out=quiet)
    assert code == 0 and link == "https://testflight.apple.com/join/NEW", (code, link)
    assert ("POST", "betaGroups") in log, "an internal group of that name is not the public one"
    assert ("POST", "betaGroups/g-new/relationships/builds") in log
    assert log.count(("GET", "builds")) == 2, "waited for processing"

    existing = {"id": "g1", "attributes": {"name": DEFAULT_GROUP, "isInternalGroup": False,
                                           "publicLinkEnabled": True,
                                           "publicLink": "https://testflight.apple.com/join/OLD"}}
    call, log = stub([existing])
    code, link = distribute(call, "bg.agrent.app", "140.1", DEFAULT_GROUP, "", sleep=nap, out=quiet)
    assert code == 0 and link.endswith("/OLD") and ("POST", "betaGroups") not in log

    call, log = stub([existing], submit_status=409)
    code, link = distribute(call, "bg.agrent.app", "140.1", DEFAULT_GROUP, "", sleep=nap, out=quiet)
    assert code == 1 and link.endswith("/OLD"), "a refused submission fails, and still names the link"

    # The description: set where empty, by PATCH on the existing localization
    # (the owner's feedback email lives there); never over the owner's text.
    empty = [{"id": "l1", "attributes": {"locale": "en-US", "description": None}}]
    call, log = stub([existing], localizations=empty)
    distribute(call, "bg.agrent.app", "140.1", DEFAULT_GROUP, "", sleep=nap, out=quiet, description="Agrent")
    assert ("PATCH", "betaAppLocalizations/l1") in log, log
    written = [{"id": "l1", "attributes": {"locale": "en-US", "description": "Owner's own"}}]
    call, log = stub([existing], localizations=written)
    distribute(call, "bg.agrent.app", "140.1", DEFAULT_GROUP, "", sleep=nap, out=quiet, description="Agrent")
    assert not any(m == "PATCH" for m, _ in log), "the owner's description stands"
    call, log = stub([existing])
    distribute(call, "bg.agrent.app", "140.1", DEFAULT_GROUP, "", sleep=nap, out=quiet, description="Agrent")
    assert ("POST", "betaAppLocalizations") in log

    assert whats_new("Fix the map\n\nCo-Authored-By: X <x@y>") == "Fix the map"
    print("distribute-external self-test: ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
