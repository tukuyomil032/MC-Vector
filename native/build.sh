#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Builds MC-Vector Native (SwiftUI) into native/.build/app/MC-Vector Native.app.
# Steps: [1/5] toolchain check, [2/5] Rust core, [3/5] UniFFI bindings,
# [4/5] Swift build, [5/5] app bundle assembly.
#
# Usage: native/build.sh [--release] [--universal] [--clean] [--verbose] [-h|--help]
set -euo pipefail

NATIVE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT_DIR="$(cd "$NATIVE_DIR/.." && pwd -P)"
BUILD_DIR="$NATIVE_DIR/.build"

source "$NATIVE_DIR/scripts/lib/log.sh"
source "$NATIVE_DIR/scripts/lib/bindings.sh"

usage() {
  cat <<'EOF'
Usage: native/build.sh [options]

Builds MC-Vector Native (SwiftUI) into native/.build/app/MC-Vector Native.app.

Options:
  --release     Build the release profile (default: debug)
  --universal   Build arm64 and x86_64 and combine them into one binary
  --clean       Delete native/.build before building (clean build)
  --verbose     Stream tool output instead of writing it to native/.build/logs
  -h, --help    Show this help and exit
EOF
}

PROFILE="debug"
UNIVERSAL=0
CLEAN=0
ARCH_LABEL=""
HOST_TRIPLE=""
HOST_SWIFT_TRIPLE=""
HOST_ARCH_LABEL=""
APP_DIR=""
APP_BINARY=""
SWIFT_RESOURCE_DIR=""
STAGING_DIR=""
BUILD_T0=""
RUST_TRIPLES=()
SWIFT_TRIPLES=()

parse_args() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --release) PROFILE="release" ;;
      --universal) UNIVERSAL=1 ;;
      --clean) CLEAN=1 ;;
      --verbose) VERBOSE=1 ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        log_fail "Unknown option: $1"
        usage >&2
        exit 2
        ;;
    esac
    shift
  done
}

on_interrupt() {
  trap - INT TERM
  if [ -n "$STAGING_DIR" ] && [ -d "$STAGING_DIR" ]; then
    ensure_inside_build "$STAGING_DIR"
    rm -rf "$STAGING_DIR"
  fi
  log_fail "Interrupted"
  exit 130
}

# A self-signed code-signing certificate made once per machine (docs/development/native-build.md).
# Signing with it keeps the app's identity across builds, so macOS privacy
# grants such as Accessibility stay; an ad-hoc signature changes every build.
DEFAULT_SIGN_IDENTITY="MC-Vector Dev"

# Release builds are always ad-hoc signed. Debug builds can override the
# identity, use the local certificate when present, or fall back to ad-hoc (CI).
resolve_sign_identity() {
  if [ "$PROFILE" = "release" ]; then
    printf '%s' "-"
  elif [ -n "${MCVECTOR_SIGN_IDENTITY:-}" ]; then
    printf '%s' "$MCVECTOR_SIGN_IDENTITY"
  elif security find-identity -p codesigning 2>/dev/null | grep -qF "\"$DEFAULT_SIGN_IDENTITY\""; then
    printf '%s' "$DEFAULT_SIGN_IDENTITY"
  else
    printf '%s' "-"
  fi
}

# stamp_is_fresh <stamp> <guard> <input>...
# True when the stamp exists, the guard path exists, every input exists and no
# input is newer than the stamp.
stamp_is_fresh() {
  local stamp="$1" guard="$2" input newer
  shift 2
  if [ ! -f "$stamp" ] || [ ! -e "$guard" ]; then
    return 1
  fi
  for input in "$@"; do
    if [ ! -e "$input" ]; then
      return 1
    fi
  done
  newer="$(find "$@" -newer "$stamp" -print -quit 2>/dev/null)" || newer=""
  [ -z "$newer" ]
}

# [1/5] Check toolchain
check_toolchain() {
  local t0 out ver major triple installed
  local -a missing=()
  t0="$(timer_start)"
  log_step 1 5 "Check toolchain"

  if ! command -v swift >/dev/null 2>&1; then
    log_fail "swift not found. Install Xcode with the Swift 6 toolchain."
    return 1
  fi
  out="$(swift --version 2>&1)" || out=""
  ver="$(printf '%s\n' "$out" | sed -n 's/.*Swift version \([0-9][0-9.]*\).*/\1/p' | sed -n '1p')"
  major="${ver%%.*}"
  case "$major" in
    ''|*[!0-9]*)
      log_fail "Could not read the Swift version from 'swift --version'."
      return 1
      ;;
  esac
  if [ "$major" -lt 6 ]; then
    log_fail "Swift 6 or newer is required (found Swift $ver)."
    return 1
  fi

  if ! command -v cargo >/dev/null 2>&1; then
    log_fail "cargo not found. Install Rust with rustup: https://rustup.rs"
    return 1
  fi

  if command -v rustup >/dev/null 2>&1; then
    installed="$(rustup target list --installed 2>/dev/null)" || installed=""
    for triple in "${RUST_TRIPLES[@]}"; do
      case $'\n'"$installed"$'\n' in
        *$'\n'"$triple"$'\n'*) ;;
        *) missing+=("$triple") ;;
      esac
    done
    if [ "${#missing[@]}" -gt 0 ]; then
      log_fail "Rust target not installed: ${missing[*]}"
      log_info "Install it with: rustup target add ${missing[*]}"
      return 1
    fi
  else
    log_warn "rustup not found, so installed Rust targets cannot be checked. Continuing."
  fi

  log_ok "Toolchain ready (Swift $ver)" "$(timer_elapsed "$t0")"
}

# [2/5] Build Rust core
build_rust_core() {
  local t0 triple lib lib_dir="$BUILD_DIR/rust/lib"
  local -a cargo_args=() inputs=()
  t0="$(timer_start)"
  log_step 2 5 "Build Rust core"

  for triple in "${RUST_TRIPLES[@]}"; do
    cargo_args=(build -p mcvector-ffi --target "$triple")
    if [ "$PROFILE" = "release" ]; then
      cargo_args+=(--release)
    fi
    run_logged "cargo-build-$triple" cargo "${cargo_args[@]}" || return 1
    lib="$CARGO_TARGET_DIR/$triple/$PROFILE/libmcvector_ffi.a"
    if [ ! -f "$lib" ]; then
      log_fail "Expected static library not found: $lib"
      return 1
    fi
    inputs+=("$lib")
  done

  # Only the static library goes here, so the linker cannot pick a dylib.
  ensure_inside_build "$lib_dir"
  rm -rf "$lib_dir" || return 1
  mkdir -p "$lib_dir" || return 1
  if [ "${#inputs[@]}" -eq 1 ]; then
    cp "${inputs[0]}" "$lib_dir/libmcvector_ffi.a" || return 1
  else
    lipo -create "${inputs[@]}" -output "$lib_dir/libmcvector_ffi.a" || return 1
  fi
  log_ok "Rust core built ($ARCH_LABEL)" "$(timer_elapsed "$t0")"
}

# [3/5] Generate bindings
generate_bindings_step() {
  local t0 dylib="$CARGO_TARGET_DIR/$HOST_TRIPLE/$PROFILE/libmcvector_ffi.dylib"
  local stamp="$BUILD_DIR/stamps/bindings.stamp"
  t0="$(timer_start)"
  log_step 3 5 "Generate bindings"

  if stamp_is_fresh "$stamp" "$BINDINGS_CORE_DIR" "$dylib"; then
    log_skip "Up to date"
    return 0
  fi
  bindings_regenerate "$dylib" || return 1
  bindings_sync || return 1
  ensure_inside_build "$BUILD_DIR/stamps"
  mkdir -p "$BUILD_DIR/stamps" || return 1
  touch "$stamp" || return 1
  log_ok "Bindings generated" "$(timer_elapsed "$t0")"
}

# [4/5] Build Swift
build_swift() {
  local t0 triple cfg="debug" bin_dir out
  local -a flags=() bins=()
  t0="$(timer_start)"
  log_step 4 5 "Build Swift"
  if [ "$PROFILE" = "release" ]; then
    cfg="release"
  fi

  for triple in "${SWIFT_TRIPLES[@]}"; do
    # SwiftPM keeps one build description for all architectures and does not notice that it is for another one.
    if [ "${#SWIFT_TRIPLES[@]}" -gt 1 ]; then
      ensure_inside_build "$BUILD_DIR/swift/$cfg.yaml"
      rm -f "$BUILD_DIR/swift/$cfg.yaml" || return 1
    fi
    flags=(--package-path "$NATIVE_DIR" --scratch-path "$BUILD_DIR/swift" \
      --cache-path "$BUILD_DIR/cache" -c "$cfg" --triple "$triple")
    if [ "${SWIFT_DISABLE_SANDBOX:-0}" = "1" ]; then
      flags+=(--disable-sandbox)
    fi
    run_logged "swift-build-$triple" swift build "${flags[@]}" \
      -Xlinker -L -Xlinker "$BUILD_DIR/rust/lib" \
      --product MCVector || return 1
    bin_dir="$(swift build "${flags[@]}" --show-bin-path 2>/dev/null)" || {
      log_fail "Could not resolve the Swift build directory for $triple"
      return 1
    }
    bins+=("$bin_dir/MCVector")
    if [ -z "$SWIFT_RESOURCE_DIR" ]; then
      SWIFT_RESOURCE_DIR="$bin_dir"
    fi
  done

  if [ "${#bins[@]}" -eq 1 ]; then
    APP_BINARY="${bins[0]}"
  else
    out="$BUILD_DIR/swift/universal"
    ensure_inside_build "$out"
    mkdir -p "$out" || return 1
    lipo -create "${bins[@]}" -output "$out/MCVector" || return 1
    APP_BINARY="$out/MCVector"
  fi
  if [ ! -f "$APP_BINARY" ]; then
    log_fail "Swift executable not found: $APP_BINARY"
    return 1
  fi
  log_ok "Swift built ($ARCH_LABEL)" "$(timer_elapsed "$t0")"
}

# Tree-sitter highlight queries ship in Contents/Resources/TreeSitterQueries/<Lang>/.
# SwiftPM's Bundle.module only looks next to the .app or in the build folder,
# and bundles beside Contents/ would break code signing, so the app reads the
# .scm files from its own resources instead (SyntaxHighlightPlugin).
copy_highlight_queries() {
  local dest="$1" bin_dir bundle lang
  bin_dir="$(dirname "$APP_BINARY")"
  # A universal build keeps the bundles in a per-triple folder; any one will do.
  if [ ! -d "$bin_dir/STTextView-Plugin-Neon_TreeSitterJSONQueries.bundle" ]; then
    bin_dir="$(dirname "$(find "$BUILD_DIR/swift" -maxdepth 3 -type d \
      -name 'STTextView-Plugin-Neon_TreeSitterJSONQueries.bundle' | head -1)")"
  fi
  for bundle in "$bin_dir"/STTextView-Plugin-Neon_TreeSitter*Queries.bundle; do
    [ -d "$bundle" ] || continue
    lang="${bundle##*/STTextView-Plugin-Neon_TreeSitter}"
    lang="${lang%Queries.bundle}"
    mkdir -p "$dest/$lang" || return 1
    cp "$bundle"/*.scm "$dest/$lang/" || return 1
  done
  if [ ! -f "$dest/JSON/highlights.scm" ]; then
    log_fail "Tree-sitter highlight queries were not found in the Swift build output"
    return 1
  fi
}

# [5/5] Assemble app
# The bundle is written to native/.build/app/.staging first, then moved into
# place, so an interrupted build never leaves a half-made app behind.
assemble_app() {
  local t0 version build_number template crate_toml catalog versions stamp app staging staged_app
  local sparkle_framework sparkle_public_key sparkle_auto_checks sparkle_config sparkle_config_stamp
  t0="$(timer_start)"
  log_step 5 5 "Assemble app"

  template="$NATIVE_DIR/Resources/Info.plist"
  crate_toml="$ROOT_DIR/crates/mcvector-ffi/Cargo.toml"
  catalog="$NATIVE_DIR/Resources/Localizable.xcstrings"
  versions="$NATIVE_DIR/Resources/minecraft-versions.json"
  stamp="$BUILD_DIR/stamps/app.stamp"
  app="$BUILD_DIR/app/MC-Vector Native.app"
  staging="$BUILD_DIR/app/.staging"
  staged_app="$staging/MC-Vector Native.app"
  APP_DIR="$app"
  sparkle_config_stamp="$BUILD_DIR/stamps/sparkle-config.stamp"

  if [ ! -f "$template" ]; then
    log_fail "Info.plist template not found: $template"
    return 1
  fi
  if [ ! -f "$versions" ]; then
    log_fail "Minecraft version list not found: $versions (run bun native/scripts/sync-versions.ts)"
    return 1
  fi
  if [ -n "${SPARKLE_PUBLIC_ED_KEY:-}" ]; then
    sparkle_public_key="$SPARKLE_PUBLIC_ED_KEY"
  else
    sparkle_public_key="$(tr -d '\r\n' < "$NATIVE_DIR/Resources/sparkle-public-key.txt")"
  fi
  if [ -n "$sparkle_public_key" ] && [[ ! "$sparkle_public_key" =~ ^[A-Za-z0-9+/=]+$ ]]; then
    log_fail "SPARKLE_PUBLIC_ED_KEY must contain only the base64 public-key value"
    return 1
  fi
  if [ "${SPARKLE_ENABLE_AUTOMATIC_CHECKS+x}" = x ]; then
    sparkle_auto_checks="$SPARKLE_ENABLE_AUTOMATIC_CHECKS"
  elif [ "$PROFILE" = "release" ]; then
    sparkle_auto_checks="true"
  else
    sparkle_auto_checks="false"
  fi
  case "$sparkle_auto_checks" in
    true|false) ;;
    *)
      log_fail "SPARKLE_ENABLE_AUTOMATIC_CHECKS must be true or false"
      return 1
      ;;
  esac
  version="${MCVECTOR_APP_VERSION:-}"
  if [ -z "$version" ]; then
    version="$(awk -F= '
      $1 == "MCVECTOR_APP_VERSION" { count += 1; value = $2 }
      END {
        if (count != 1 || value == "") exit 1
        print value
      }
    ' "$NATIVE_DIR/version.env" 2>/dev/null)" || version=""
  fi
  if [ -z "$version" ]; then
    log_fail "Could not read the app version from MCVECTOR_APP_VERSION or $NATIVE_DIR/version.env"
    return 1
  fi
  if [[ ! "$version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-beta\.[1-9][0-9]*)?$ ]]; then
    log_fail "Invalid app version in MCVECTOR_APP_VERSION or $NATIVE_DIR/version.env: $version"
    return 1
  fi
  sparkle_config="$(printf '%s\0%s\0%s' "$sparkle_public_key" "$sparkle_auto_checks" "$version" | shasum -a 256 | awk '{print $1}')"
  local previous_sparkle_config=""
  if [ -f "$sparkle_config_stamp" ]; then
    IFS= read -r previous_sparkle_config < "$sparkle_config_stamp" || true
  fi
  if [ "$previous_sparkle_config" != "$sparkle_config" ]; then
    rm -f "$stamp"
  fi
  local identity identity_file="$BUILD_DIR/stamps/sign-identity"
  identity="$(resolve_sign_identity)"
  # A changed signing identity re-signs the app even when nothing else changed.
  if [ "$(cat "$identity_file" 2>/dev/null)" != "$identity" ]; then
    rm -f "$stamp"
  fi
  if stamp_is_fresh "$stamp" "$app/Contents/MacOS/MCVector" \
    "$APP_BINARY" "$template" "$crate_toml" "$catalog" \
    "$NATIVE_DIR/Resources/sparkle-public-key.txt" "$NATIVE_DIR/Resources" \
    "$NATIVE_DIR/build.sh" "$SWIFT_RESOURCE_DIR"/*.bundle; then
    log_skip "Up to date"
    return 0
  fi

  build_number="$(git -C "$ROOT_DIR" rev-list --count HEAD 2>/dev/null)" || build_number=""
  if [ -z "$build_number" ]; then
    build_number="1"
  fi

  ensure_inside_build "$staging"
  rm -rf "$staging" || return 1
  mkdir -p "$staged_app/Contents/MacOS" "$staged_app/Contents/Resources" || return 1
  STAGING_DIR="$staging"

  cp "$APP_BINARY" "$staged_app/Contents/MacOS/MCVector" || return 1
  chmod 755 "$staged_app/Contents/MacOS/MCVector" || return 1
  # Without this rpath the app dies at launch looking for Sparkle.framework.
  # Not grep -q: it stops reading at the first match, which fails otool (pipefail) on a universal binary.
  if ! otool -l "$staged_app/Contents/MacOS/MCVector" | grep '@executable_path/../Frameworks' >/dev/null; then
    log_fail "The MCVector binary has no @executable_path/../Frameworks rpath (see Package.swift linkerSettings)"
    return 1
  fi
  # SwiftPM resource bundles go in Contents/Resources only. Nothing may sit at the .app root
  # (codesign rejects unsealed contents there), so modules find their bundles through
  # Bundle.main.resourceURL. Copy only the resource bundles used by the app; the build folder
  # also holds test bundles and packages that do not belong in the app.
  local resource_name
  for resource_name in FilesKit_FilesKit.bundle MCVector_AIAssistantUI.bundle MCVector_GlassIntroKit.bundle \
    Aurora_Aurora.bundle; do
    [ -d "$SWIFT_RESOURCE_DIR/$resource_name" ] || continue
    cp -R "$SWIFT_RESOURCE_DIR/$resource_name" "$staged_app/Contents/Resources/" || return 1
  done
  if [ ! -d "$staged_app/Contents/Resources/MCVector_GlassIntroKit.bundle" ]; then
    log_fail "GlassIntroKit SwiftPM resource bundle is missing"
    return 1
  fi
  if [ ! -d "$staged_app/Contents/Resources/FilesKit_FilesKit.bundle" ]; then
    log_fail "FilesKit SwiftPM resource bundle is missing"
    return 1
  fi
  if [ ! -d "$staged_app/Contents/Resources/MCVector_AIAssistantUI.bundle" ]; then
    log_fail "AIAssistantUI SwiftPM resource bundle is missing"
    return 1
  fi
  # Without it the welcome tour's light silently draws nothing. Only the Mac's shader is needed.
  if [ ! -f "$staged_app/Contents/Resources/Aurora_Aurora.bundle/Metallibs/AuroraMacOS.metallib" ]; then
    log_fail "Aurora's compiled shader is missing"
    return 1
  fi
  rm -f "$staged_app/Contents/Resources/Aurora_Aurora.bundle/Metallibs/AuroraiOS"*.metallib || return 1
  sed -e "s|__VERSION__|$version|g" -e "s|__BUILD__|$build_number|g" \
    "$template" >"$staged_app/Contents/Info.plist" || return 1
  /usr/libexec/PlistBuddy -c "Add :SUFeedURL string https://tukuyomil032.github.io/MC-Vector/appcast.xml" \
    "$staged_app/Contents/Info.plist" >/dev/null || return 1
  if [ -n "$sparkle_public_key" ]; then
    /usr/libexec/PlistBuddy -c "Add :SUPublicEDKey string $sparkle_public_key" \
      "$staged_app/Contents/Info.plist" >/dev/null || return 1
  else
    /usr/libexec/PlistBuddy -c "Add :SUPublicEDKey string" \
      "$staged_app/Contents/Info.plist" >/dev/null || return 1
  fi
  /usr/libexec/PlistBuddy -c "Add :SUEnableAutomaticChecks bool $sparkle_auto_checks" \
    "$staged_app/Contents/Info.plist" >/dev/null || return 1
  if [ "$PROFILE" != "release" ]; then
    # VERIFY-whats-new downloads from a server on this Mac, over plain HTTP.
    /usr/libexec/PlistBuddy -c "Add :NSAppTransportSecurity dict" \
      -c "Add :NSAppTransportSecurity:NSAllowsLocalNetworking bool true" \
      "$staged_app/Contents/Info.plist" >/dev/null || return 1
  fi
  if ! plutil -lint "$staged_app/Contents/Info.plist" >/dev/null 2>&1; then
    log_fail "Generated Info.plist is not valid (plutil -lint)"
    return 1
  fi
  if [ -f "$NATIVE_DIR/Resources/AppIcon.icns" ]; then
    cp "$NATIVE_DIR/Resources/AppIcon.icns" "$staged_app/Contents/Resources/" || return 1
  fi
  sparkle_framework="$BUILD_DIR/swift/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
  if [ ! -d "$sparkle_framework" ]; then
    log_fail "Sparkle.framework was not found in the resolved SwiftPM artifact"
    return 1
  fi
  mkdir -p "$staged_app/Contents/Frameworks" || return 1
  cp -R "$sparkle_framework" "$staged_app/Contents/Frameworks/Sparkle.framework" || return 1
  # The String Catalog is compiled into en.lproj and ja.lproj inside the bundle.
  run_logged "xcstrings-compile" xcrun xcstringstool compile "$catalog" \
    --output-directory "$staged_app/Contents/Resources" || return 1
  if [ ! -f "$staged_app/Contents/Resources/en.lproj/Localizable.strings" ] \
    || [ ! -f "$staged_app/Contents/Resources/ja.lproj/Localizable.strings" ]; then
    log_fail "xcstringstool did not produce en.lproj and ja.lproj Localizable.strings"
    return 1
  fi
  # The Minecraft version list generated by sync-versions.ts ships in Contents/Resources.
  cp "$versions" "$staged_app/Contents/Resources/minecraft-versions.json" || return 1
  cp "$NATIVE_DIR/Resources/ThirdPartyNotices.txt" "$staged_app/Contents/Resources/" || return 1
  # The AI assistant is modified Droppy Code (AGPLv3 with section 7 terms): ship its license and notices.
  cp "$NATIVE_DIR/Sources/AIAssistantUI/LICENSE" "$staged_app/Contents/Resources/AIAssistant-LICENSE.txt" || return 1
  cp "$NATIVE_DIR/Sources/AIAssistantUI/NOTICE.md" "$staged_app/Contents/Resources/AIAssistant-NOTICE.md" || return 1
  cp "$NATIVE_DIR/Sources/AIAssistantUI/THIRD_PARTY_NOTICES.md" \
    "$staged_app/Contents/Resources/AIAssistant-THIRD_PARTY_NOTICES.md" || return 1
  cp "$NATIVE_DIR/Resources/PropertiesLayout.json" "$staged_app/Contents/Resources/" || return 1
  # The words of the new features; their recordings are downloaded (scripts/whats-new-media.mjs).
  cp "$NATIVE_DIR/Resources/whats-new.json" "$staged_app/Contents/Resources/" || return 1
  copy_highlight_queries "$staged_app/Contents/Resources/TreeSitterQueries" || return 1
  # Editor themes and server config schemas (completion, hover docs, validation).
  local folder
  for folder in EditorThemes ConfigSchemas; do
    mkdir -p "$staged_app/Contents/Resources/$folder" || return 1
    if compgen -G "$NATIVE_DIR/Resources/$folder/*.json" >/dev/null; then
      cp "$NATIVE_DIR/Resources/$folder/"*.json "$staged_app/Contents/Resources/$folder/" || return 1
    fi
  done
  # Material Icon Theme SVGs (MIT, see ThirdPartyNotices.txt) for the Files view.
  mkdir -p "$staged_app/Contents/Resources/MaterialIcons" || return 1
  cp "$NATIVE_DIR/Resources/MaterialIcons/"*.svg "$staged_app/Contents/Resources/MaterialIcons/" || return 1
  # The loops of the welcome tour, recorded by scripts/tour-videos.sh.
  if compgen -G "$NATIVE_DIR/Resources/Tour/*.mp4" >/dev/null; then
    mkdir -p "$staged_app/Contents/Resources/Tour" || return 1
    cp "$NATIVE_DIR/Resources/Tour/"*.mp4 "$staged_app/Contents/Resources/Tour/" || return 1
  fi
  if [ "$identity" = "-" ] && [ "$PROFILE" != "release" ]; then
    log_warn "Ad-hoc signed: macOS treats every build as a new app, so privacy grants (Accessibility) do not survive a rebuild. Create the \"$DEFAULT_SIGN_IDENTITY\" code-signing certificate (see docs/development/native-build.md)."
  fi
  if [ "$PROFILE" = "release" ]; then
    # Before signing: stripping changes the executable.
    strip_executable "$staged_app/Contents/MacOS/MCVector" || return 1
    run_logged "codesign" codesign --force --deep -s - "$staged_app" || return 1
  else
    run_logged "codesign" codesign --force --deep --timestamp=none --sign "$identity" "$staged_app" || return 1
  fi

  ensure_inside_build "$app"
  rm -rf "$app" || return 1
  mv "$staged_app" "$app" || return 1
  rm -rf "$staging" || return 1
  STAGING_DIR=""
  ensure_inside_build "$BUILD_DIR/stamps"
  mkdir -p "$BUILD_DIR/stamps" || return 1
  touch "$stamp" || return 1
  printf '%s' "$identity" > "$identity_file" || return 1
  printf '%s\n' "$sparkle_config" > "$sparkle_config_stamp" || return 1
  if [ "$identity" = "-" ]; then
    log_ok "App assembled (ad-hoc signed)" "$(timer_elapsed "$t0")"
  else
    log_ok "App assembled (signed: $identity)" "$(timer_elapsed "$t0")"
  fi
}

# Moves the symbols of a release executable (about a third of it) into .build/dsym/MCVector.dSYM.
# The dSYM turns the addresses of a crash report back into function names; both carry the same UUIDs.
strip_executable() {
  local executable="$1" dsym="$BUILD_DIR/dsym/MCVector.dSYM"
  ensure_inside_build "$executable"
  ensure_inside_build "$dsym"
  rm -rf "$dsym" || return 1
  mkdir -p "$BUILD_DIR/dsym" || return 1
  run_logged "dsymutil" xcrun dsymutil "$executable" -o "$dsym" || return 1
  if [ "$(executable_uuids "$dsym")" != "$(executable_uuids "$executable")" ]; then
    log_fail "The dSYM does not belong to the executable (UUIDs differ)"
    return 1
  fi
  run_logged "strip" xcrun strip -rSTx "$executable" || return 1
}

executable_uuids() {
  xcrun dwarfdump --uuid "$1" | awk '{ print $2, $3 }' | sort
}

main() {
  parse_args "$@"
  BUILD_T0="$(timer_start)"
  trap on_interrupt INT TERM
  cd "$ROOT_DIR"

  host_triple_setup
  if [ "$UNIVERSAL" -eq 1 ]; then
    RUST_TRIPLES=(aarch64-apple-darwin x86_64-apple-darwin)
    SWIFT_TRIPLES=(arm64-apple-macosx15.0 x86_64-apple-macosx15.0)
    ARCH_LABEL="arm64 + x86_64 (universal)"
  else
    RUST_TRIPLES=("$HOST_TRIPLE")
    SWIFT_TRIPLES=("$HOST_SWIFT_TRIPLE")
    ARCH_LABEL="$HOST_ARCH_LABEL"
  fi

  if [ "$CLEAN" -eq 1 ]; then
    ensure_inside_build "$BUILD_DIR"
    rm -rf "$BUILD_DIR"
    log_info "Removed $BUILD_DIR"
  fi
  setup_build_env
  MODULE_CACHE_DIR="$BUILD_DIR/cache/module-cache"
  ensure_inside_build "$MODULE_CACHE_DIR"
  mkdir -p "$MODULE_CACHE_DIR"
  export SWIFTPM_MODULECACHE_OVERRIDE="$MODULE_CACHE_DIR"
  export CLANG_MODULE_CACHE_PATH="$MODULE_CACHE_DIR"
  export SWIFT_MODULECACHE_PATH="$MODULE_CACHE_DIR"

  check_toolchain
  build_rust_core
  generate_bindings_step
  build_swift
  assemble_app

  log_summary "Build succeeded" \
    "App: $APP_DIR" \
    "Size: $(du -sh "$APP_DIR" | awk '{print $1}')" \
    "Profile: $PROFILE" \
    "Arch: $ARCH_LABEL" \
    "Time: $(timer_elapsed "$BUILD_T0")s"
}

main "$@"
