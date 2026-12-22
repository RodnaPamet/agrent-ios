#!/usr/bin/env python3
"""Nothing from a package manager runs while the App Store Connect key exists.

testflight.yml writes the key to disk and removes it again. The key can do
anything on the account, so the steps between those two run Apple's tools and
this repository's own scripts, and nothing fetched. Also checked: the build
logs are cleaned before they are kept.

Text, not YAML: a runner's Python has no YAML parser of its own.
"""
import re
import sys

FETCHES = re.compile(
    r"(?<![\w./-])(npx|npm|yarn|pnpm|brew|pip3?|pipx|uvx?|gem|bundle|cargo|curl|wget)(?=\s)"
)


def steps(text):
    """[(name, body)] in order, comments left out."""
    found = []
    for line in text.splitlines():
        if line.strip().startswith("#"):
            continue
        name = re.match(r"\s{6}- (?:name: (.*)|uses: (.*))$", line)
        if name:
            found.append([(name.group(1) or name.group(2)).strip(), ""])
        if found:
            found[-1][1] += line + "\n"
    return found


def problems(text):
    listed = steps(text)
    names = [name for name, _ in listed]
    out = []
    for needed in ("Write the API key", "Remove the API key", "Upload the dSYMs to Sentry",
                   "Clean the logs", "Keep the logs"):
        if names.count(needed) != 1:
            out.append("the step «%s» is not there exactly once" % needed)
    if out:
        return out
    write, remove = names.index("Write the API key"), names.index("Remove the API key")
    if not write < remove:
        out.append("the key is removed before it is written")
    for name, body in listed[write:remove + 1]:
        fetched = FETCHES.search(body)
        if fetched:
            out.append("«%s» runs `%s` while the signing key is on disk" % (name, fetched.group(1)))
        if re.search(r"^\s+uses:|^\s{6}- uses:", body, re.M):
            out.append("«%s» runs an action while the signing key is on disk" % name)
    if "secrets.ASC_" in "".join(body for _, body in listed[remove + 1:] if "npx" in body):
        out.append("a step that fetches code is given the App Store Connect secrets")
    clean, keep = names.index("Clean the logs"), names.index("Keep the logs")
    if not clean < keep or "steps.clean.outcome == 'success'" not in listed[keep][1]:
        out.append("the logs are kept without having been cleaned")
    return out


def main():
    path = ".github/workflows/testflight.yml"
    with open(path, encoding="utf-8") as f:
        text = f.read()
    found = problems(text)

    # Positive control: the same check over the same file, with one step
    # added between the two, must object.
    planted = text.replace("      - name: Remove the API key",
                           "      - name: Planted\n        run: npx --yes something\n\n"
                           "      - name: Remove the API key", 1)
    if not any("Planted" in p for p in problems(planted)):
        found.append("this check no longer sees a fetched tool beside the key")

    for problem in found:
        print("::error file=%s::%s" % (path, problem))
    if found:
        sys.exit(1)
    print("Between writing and removing the key, only Apple's tools and this repository's scripts run.")


if __name__ == "__main__":
    main()
