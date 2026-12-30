# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# A real Paper server for the recording of the tour's server page. It is downloaded once and run
# once to make its world, so that the recorded start is quick. It needs `java` on PATH.
# Source after fixture.sh.

PAPER_VERSION="1.21.10"
PAPER_BUILDS="https://fill.papermc.io/v3/projects/paper/versions/$PAPER_VERSION/builds"

# paper_server_dir: where the prepared server is kept.
paper_server_dir() { printf '%s/paper-%s' "$RUN_DIR" "$PAPER_VERSION"; }

# prepare_paper_server: downloads Paper and makes its world, unless that is done already.
prepare_paper_server() {
  local dir jar_url jar_sum
  dir="$(paper_server_dir)"
  [ ! -d "$dir/world" ] || [ ! -f "$dir/server.jar" ] || return 0
  ensure_inside_run "$dir"
  command -v java >/dev/null || { log_fail "java is not installed"; return 1; }
  mkdir -p "$dir"
  curl -fsS -A mc-native-client "$PAPER_BUILDS" -o "$dir/builds.json"
  jar_url="$(jq -r '[.[] | select(.channel == "STABLE")][0].downloads["server:default"].url' "$dir/builds.json")"
  jar_sum="$(jq -r '[.[] | select(.channel == "STABLE")][0].downloads["server:default"].checksums.sha256' "$dir/builds.json")"
  curl -fsS -A mc-native-client "$jar_url" -o "$dir/server.jar"
  printf '%s  %s\n' "$jar_sum" "$dir/server.jar" | shasum -a 256 -c - >/dev/null
  printf 'eula=true\n' > "$dir/eula.txt"
  # Input is read once the server is up, so it stops right after making its world.
  (cd "$dir" && printf 'stop\n' | run_logged "paper-first-run" java -Xmx2G -jar server.jar nogui)
}

# install_paper_server <server folder>: puts the prepared server in place of the fixture's
# stand-in jars and made-up world.
install_paper_server() {
  local tree="$1"
  ensure_inside_run "$tree"
  rm -rf "$tree"
  cp -Rc "$(paper_server_dir)" "$tree"
  rm -f "$tree/builds.json"
}
