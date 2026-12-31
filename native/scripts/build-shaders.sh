#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Compiles the welcome's Metal scene into the library the app ships. Run it after changing
# the .metal file and commit both results; a test fails when they do not match the source.
# Needs Xcode's Metal toolchain (xcodebuild -downloadComponent MetalToolchain).
set -euo pipefail

SHADERS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/Sources/GlassIntroKit/Shaders"

xcrun -sdk macosx metal -std=metal3.2 -mmacosx-version-min=15.0 \
  -o "$SHADERS/WelcomeScene.metallib" "$SHADERS/WelcomeScene.metal"
shasum -a 256 <"$SHADERS/WelcomeScene.metal" | cut -d ' ' -f 1 >"$SHADERS/WelcomeScene.metal.sha256"
echo "✔ $SHADERS/WelcomeScene.metallib"
