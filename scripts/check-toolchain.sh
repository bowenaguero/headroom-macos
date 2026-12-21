#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
#
# Checks that the Swift toolchain can build this package, and explains how
# to fix it when it can't. The most common failure is a Command Line Tools
# install whose Swift compiler and PackageDescription library don't match
# (often after a macOS update), which shows up as "Invalid manifest" and
# "Undefined symbols ... PackageDescription.Package".

set -euo pipefail

cd "$(dirname "$0")/.."

fail() {
    printf '\n\033[1;31m%s\033[0m\n%s\n\n' "Headroom can't build with this Swift toolchain." "$1" >&2
    exit 1
}

if ! command -v swift >/dev/null 2>&1; then
    fail "No swift command found. Install Xcode from the App Store, or run: xcode-select --install"
fi

developer_dir="$(xcode-select -p 2>/dev/null || echo unknown)"
echo "Toolchain: $developer_dir"
swift --version 2>&1 | head -1

log="$(mktemp)"
trap 'rm -f "$log"' EXIT
if ! swift package dump-package >/dev/null 2>"$log"; then
    cat "$log" >&2
    if grep -q "PackageDescription" "$log" || grep -q "Invalid manifest" "$log"; then
        fail "Swift can't compile Package.swift: its compiler and PackageDescription library don't match.
This is a broken or outdated toolchain at $developer_dir, not a problem in Headroom.

Fix it one of these ways:

  1. Reinstall the Command Line Tools:
       sudo rm -rf /Library/Developer/CommandLineTools
       xcode-select --install

  2. Or use full Xcode (16 or later) if you have it:
       sudo xcode-select --switch /Applications/Xcode.app

Then run make install again."
    fi
    fail "swift package dump-package failed; see the output above."
fi
echo "Toolchain OK"
