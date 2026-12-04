#!/usr/bin/env bash
set -euo pipefail

# ZmniWM builds with the Swift that ships in Xcode; there is no pinned
# toolchain to install. This only checks that the selected Xcode has one.
if ! xcrun --find swift >/dev/null 2>&1; then
  echo "swift-toolchain: the selected Xcode has no Swift toolchain" >&2
  exit 1
fi
xcrun swift --version
