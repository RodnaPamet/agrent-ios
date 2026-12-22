#!/bin/bash
# XcodeGen at one version, checked by SHA-256 before anything in it runs.
#
# It writes the project that is archived and signed, on the machine that then
# holds the App Store Connect key, so whichever version a package manager had
# that day is not good enough. Used by ci.yml and testflight.yml alike: a
# TestFlight build is made from the project CI verified.
#
# To raise the version: download the release's xcodegen.zip, `shasum -a 256`
# it, and change both lines in one commit.
set -euo pipefail

VERSION=2.49.1
SHA256=85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b

DIR="${RUNNER_TEMP:?}/xcodegen-$VERSION"
mkdir -p "$DIR"
curl --fail --silent --show-error --location --retry 3 \
  --output "$DIR/xcodegen.zip" \
  "https://github.com/yonaskolb/XcodeGen/releases/download/$VERSION/xcodegen.zip"
echo "$SHA256  $DIR/xcodegen.zip" | shasum -a 256 --check -
unzip -q -o "$DIR/xcodegen.zip" -d "$DIR"
echo "$DIR/xcodegen/bin" >> "${GITHUB_PATH:?}"
"$DIR/xcodegen/bin/xcodegen" --version
