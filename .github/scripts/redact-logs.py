#!/usr/bin/env python3
"""Take the account's identifiers out of the build logs before they are kept.

GitHub masks secrets in what a step PRINTS, not in a file a step uploads, and
xcodebuild opens its log with the whole command line. A workflow artifact of a
public repository can be downloaded by anyone who is signed in.

    redact-logs.py FILE...      replace every value, then check none is left
    redact-logs.py --self-test  the same, over made-up values

The values come from the environment (NAMES below); the names are what the log
keeps. Exits 1, and deletes the files, if one could not be cleaned: a missing
log is better than a published identifier.
"""
import os
import sys
import tempfile
from urllib.parse import quote, urlsplit

NAMES = ("ASC_KEY_ID", "ASC_ISSUER_ID", "APPLE_TEAM_ID", "SENTRY_DSN")


def spellings(env):
    """(value, name) for everything to replace, longest first."""
    found = {}
    for name in NAMES:
        value = env.get(name, "").strip()
        if not value:
            continue
        forms = {value}
        if "://" in value:
            # A build-settings dump may escape or split the address, so its
            # telling parts go on their own too.
            parts = urlsplit(value)
            forms |= {value.replace("/", "\\/"), quote(value, safe="")}
            forms |= {p for p in (parts.username, parts.hostname) if p}
        for form in forms:
            found[form] = name
    return sorted(found.items(), key=lambda item: -len(item[0]))


def redact(paths, env):
    """True when every file that exists is clean."""
    values = spellings(env)
    clean = True
    for path in paths:
        if not os.path.exists(path):
            continue
        with open(path, encoding="utf-8", errors="replace") as f:
            text = f.read()
        for value, name in values:
            text = text.replace(value, "<%s>" % name)
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)
        with open(path, encoding="utf-8") as f:
            written = f.read()
        if any(value in written for value, _ in values):
            clean = False
    return clean


def self_test():
    env = {
        "ASC_KEY_ID": "TESTKEY000",
        "ASC_ISSUER_ID": "00000000-0000-0000-0000-000000000000",
        "APPLE_TEAM_ID": "TESTTEAM00",
        "SENTRY_DSN": "https://examplepublickey@o0.ingest.example.invalid/0",
    }
    line = ("xcodebuild -authenticationKeyID {ASC_KEY_ID} -authenticationKeyIssuerID {ASC_ISSUER_ID} "
            "DEVELOPMENT_TEAM={APPLE_TEAM_ID} AGRENT_SENTRY_DSN={SENTRY_DSN}\n").format(**env)
    escaped = "dsn = " + env["SENTRY_DSN"].replace("/", "\\/") + "\nkeep this line\n"
    with tempfile.TemporaryDirectory() as folder:
        path = os.path.join(folder, "archive.log")
        with open(path, "w", encoding="utf-8") as f:
            f.write(line + escaped)
        assert redact([path, os.path.join(folder, "absent.log")], env)
        with open(path, encoding="utf-8") as f:
            text = f.read()
        for value in env.values():
            assert value not in text, "a value was left"
        assert "examplepublickey" not in text and "ingest.example" not in text
        assert "<ASC_KEY_ID>" in text and "keep this line" in text, "more than the values went"
        # Nothing configured: the file is left as it was.
        with open(path, "w", encoding="utf-8") as f:
            f.write(line)
        assert redact([path], {})
        with open(path, encoding="utf-8") as f:
            assert f.read() == line
    print("redact-logs: self-test passed")


if __name__ == "__main__":
    args = sys.argv[1:]
    if args == ["--self-test"]:
        self_test()
        sys.exit(0)
    done = False
    try:
        done = redact(args, os.environ)
    finally:
        if not done:
            for leftover in args:
                if os.path.exists(leftover):
                    os.remove(leftover)
    if not done:
        print("::error::the build logs could not be cleaned, so none is kept.")
        sys.exit(1)
    print("Identifiers removed from the build logs.")
