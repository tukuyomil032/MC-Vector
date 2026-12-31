#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Shared capture/E2E fixture lifecycle. Caller sources log.sh first.

init_fixture_run() {
  RUN_DIR="${MCVECTOR_CAPTURE_RUN_DIR:-$HOME/Library/Caches/com.tukuyomi032.mcvector.capture}"
  case "$RUN_DIR" in
    /*) ;;
    *) log_fail "Capture runtime directory must be absolute: $RUN_DIR"; exit 2 ;;
  esac
  case "/$RUN_DIR/" in
    */../*|*/./*) log_fail "Capture runtime directory must not contain '.' or '..': $RUN_DIR"; exit 2 ;;
  esac
  case "$RUN_DIR" in /|"$HOME"|"$HOME/" ) log_fail "Unsafe runtime directory: $RUN_DIR"; exit 2 ;; esac
  RUN_DIR="$(_log_resolve_path "$RUN_DIR")"
  mkdir -p "$RUN_DIR/fixtures" "$RUN_DIR/logs"
  STAND_IN_JAVA="$RUN_DIR/fixtures/stand-in-java"
}

# ensure_inside_run <path>: refuse to touch anything outside RUN_DIR.
ensure_inside_run() {
  case "/$1/" in
    */../*|*/./*) log_fail "Refusing path with '.' or '..' components: $1"; exit 1 ;;
  esac
  local resolved
  resolved="$(_log_resolve_path "$1")" || { log_fail "Cannot resolve fixture path: $1"; exit 1; }
  case "$resolved/" in
    "$RUN_DIR"/?*) ;;
    *) log_fail "Refusing path outside $RUN_DIR: $1"; exit 1 ;;
  esac
}

# prepare_fixture <dir>: fresh data folder for one launch.
prepare_fixture() {
  local dir="$1"
  ensure_inside_run "$dir"
  rm -rf "$dir"
  mkdir -p "$dir"
  if [ "$FIXTURE" != "empty" ]; then
    sed "s#__DATA_DIR__#$dir#g" "$NATIVE_DIR/scripts/fixtures/$FIXTURE/servers.json" > "$dir/servers.json"
    # Each registered server gets its managed folder, like a real installation,
    # so clone/delete/file actions have something to work on.
    if [ -d "$NATIVE_DIR/scripts/fixtures/$FIXTURE/server-1" ]; then
      prepare_release_server "$dir/servers/server-1"
      printf '{"locale":"%s"}\n' "$LOCALE" > "$dir/config.json"
      write_stand_in_ngrok "$dir"
      return
    fi
    local server_id
    # Fixture IDs have no whitespace.
    # shellcheck disable=SC2013
    for server_id in $(sed -n 's/.*"id": *"\([^"]*\)".*/\1/p' "$dir/servers.json"); do
      mkdir -p "$dir/servers/$server_id"
      printf 'motd=%s\nserver-port=25565\n' "$server_id" > "$dir/servers/$server_id/server.properties"
      printf 'eula=true\n' > "$dir/servers/$server_id/eula.txt"
      printf 'stand-in jar\n' > "$dir/servers/$server_id/server.jar"
      # A small server tree for the FILES-*/EDITOR-* states.
      local tree="$dir/servers/$server_id"
      mkdir -p "$tree/config" "$tree/plugins/Essentials" "$tree/logs" "$tree/world/region" "$tree/empty"
      printf 'settings:\n  timings: true\n  view-distance: 10\n' > "$tree/config/paper.yml"
      printf 'fake plugin\n' > "$tree/plugins/Essentials.jar"
      printf 'newbies:\n  kit: tools\n' > "$tree/plugins/Essentials/config.yml"
      printf '[12:00:00 INFO]: Starting minecraft server\n' > "$tree/logs/latest.log"
      printf '\357\273\277motd=BOM and CRLF\r\nserver-port=25565\r\n' > "$tree/bom-crlf.properties"
      # level.dat: gzip NBT with the fields the Files view summarises
      # (LevelName "E2E World", LastPlayed 1700000000000, creative, seed 12345, 1.21.10).
      printf '\012\000\000\012\000\004Data' > "$tree/world/level.nbt"
      printf '\010\000\011LevelName\000\011E2E World' >> "$tree/world/level.nbt"
      printf '\004\000\012LastPlayed\000\000\001\213\317\345\150\000' >> "$tree/world/level.nbt"
      printf '\003\000\010GameType\000\000\000\001\001\000\010hardcore\000' >> "$tree/world/level.nbt"
      printf '\012\000\020WorldGenSettings\004\000\004seed\000\000\000\000\000\000\060\071\000' >> "$tree/world/level.nbt"
      printf '\012\000\007Version\010\000\004Name\000\0071.21.10\003\000\002Id\000\000\021\314\000' >> "$tree/world/level.nbt"
      printf '\003\000\013DataVersion\000\000\021\314\000\000' >> "$tree/world/level.nbt"
      gzip -n -c "$tree/world/level.nbt" > "$tree/world/level.dat" && rm "$tree/world/level.nbt"
      # r.0.0.mca: an 8 KiB region whose location table lists two chunks.
      {
        printf '\000\000\002\001'
        head -c 36 /dev/zero
        printf '\000\000\003\001'
        head -c 8148 /dev/zero
      } > "$tree/world/region/r.0.0.mca"
    done
    # Editor files (FILES-editor-*, VERIFY-editor) for the first server only.
    local editor="$dir/servers/server-1/editor"
    if [ -d "$dir/servers/server-1" ]; then
      mkdir -p "$editor"
      printf '{\n  "pack": {\n    "pack_format": 48,\n    "description": "MC-Vector sample",\n    "enabled": true\n  },\n  "max": 20\n}\n' \
        > "$editor/sample.json"
      printf 'a\r\nb\r\nc\n' > "$editor/mixed.txt"
      printf '\377\376not text' > "$editor/not-utf8.txt"
      # FILE-001: 5 MiB is the last size that opens.
      head -c 5242879 /dev/zero | tr '\0' 'a' > "$editor/size-under.txt"
      head -c 5242880 /dev/zero | tr '\0' 'a' > "$editor/size-limit.txt"
      head -c 5242881 /dev/zero | tr '\0' 'a' > "$editor/size-over.txt"
    fi
  fi
  printf '{"locale":"%s"}\n' "$LOCALE" > "$dir/config.json"
  write_stand_in_ngrok "$dir"
  prepare_import_sources "$(dirname "$dir")/import-source"
}

# prepare_release_server <server folder>: the "release" fixture, a server that looks like one in
# use (its texts are in fixtures/release/server-1). Jars are empty blocks of a believable size:
# they take no disk space, and nothing here starts them. Region files hold random bytes, since
# zipping refuses zeros (they shrink too much, as in a zip bomb).
prepare_release_server() {
  local tree="$1"
  ensure_inside_run "$tree"
  mkdir -p "$(dirname "$tree")"
  cp -R "$NATIVE_DIR/scripts/fixtures/$FIXTURE/server-1" "$tree"
  # A world has an empty datapacks folder from the start.
  mkdir -p "$tree/world/datapacks" "$tree/world/region" "$tree/world/playerdata"
  # Written here since .gitignore leaves out every logs folder.
  mkdir -p "$tree/logs"
  printf '[21:40:%s INFO]: %s\n' 02 'Starting minecraft server version 1.21.10' 02 'Loading properties' \
    09 'Preparing level "world"' 14 'Done (12.418s)! For help, type "help"' > "$tree/logs/latest.log"
  cp "$NATIVE_DIR/Resources/AppIcon.icns" "$tree/server-icon.icns"
  run_logged "server-icon" sips -s format png -Z 512 "$tree/server-icon.icns" --out "$tree/server-icon.png"
  rm "$tree/server-icon.icns"
  mkfile -n 51643k "$tree/server.jar"
  mkfile -n 1482k "$tree/plugins/LuckPerms-Bukkit-5.5.17.jar"
  mkfile -n 3105k "$tree/plugins/EssentialsX-2.21.2.jar"
  head -c 7409664 /dev/urandom > "$tree/world/region/r.0.0.mca"
  head -c 5242880 /dev/urandom > "$tree/world/region/r.0.-1.mca"
  head -c 6463488 /dev/urandom > "$tree/world/region/r.-1.0.mca"
  # level.dat: LevelName "Survival", LastPlayed 2026-12-25 21:40 (Japan), survival, 1.21.10.
  {
    printf '\012\000\000\012\000\004Data\010\000\011LevelName\000\010Survival'
    printf '\004\000\012LastPlayed\000\000\001\242\255\067\035\000'
    printf '\003\000\010GameType\000\000\000\000\001\000\010hardcore\000'
    printf '\012\000\020WorldGenSettings\004\000\004seed\000\000\000\000\111\226\002\322\000'
    printf '\012\000\007Version\010\000\004Name\000\0071.21.10\003\000\002Id\000\000\021\314\000'
    printf '\003\000\013DataVersion\000\000\021\314\000\000'
  } | gzip -n -c > "$tree/world/level.dat"
  # Different days, as in a folder used for months (contents first: they change the folder's date).
  touch -t 202609121015 "$tree/eula.txt" "$tree/server-icon.png"
  touch -t 202610301842 "$tree/server.jar" "$tree/bukkit.yml"
  touch -t 202611081120 "$tree"/config/*.yml "$tree/spigot.yml" "$tree/config"
  touch -t 202612021933 "$tree"/plugins/*.jar "$tree"/plugins/*/config.yml "$tree"/plugins/*/ "$tree/plugins"
  touch -t 202612201406 "$tree/server.properties" "$tree/world/datapacks"
  touch -t 202612252140 "$tree"/world/region/* "$tree/world/region" "$tree/world/playerdata" \
    "$tree/world/level.dat" "$tree/world" "$tree/logs/latest.log" "$tree/logs"
}

# The debug app runs this instead of Java (MCVECTOR_DEBUG_JAVA), so the
# CONSOLE-*/VERIFY-* states start, stop and crash servers without a JDK.
# stdin: "stop" exits 0, "crash" exits 1, "tps" prints a TPS line.
write_stand_in_java() {
  ensure_inside_run "$STAND_IN_JAVA"
  mkdir -p "$(dirname "$STAND_IN_JAVA")"
  local script
  read -r -d '' script <<'SCRIPT' || true
#!/bin/sh
echo "[12:00:00 INFO]: Starting minecraft server version 1.21.10"
echo "[12:00:00 INFO]: Loading properties"
echo "[12:00:00 WARN]: This server is running a stand-in for Java (MC-Vector capture)"
echo "[12:00:01 INFO]: Preparing level \"world\""
echo "stand-in: a line on stderr" 1>&2
echo "[12:00:02 INFO]: Done (1.234s)! For help, type \"help\""
while IFS= read -r line; do
  case "$line" in
    stop) echo "[12:00:09 INFO]: Stopping server"; exit 0 ;;
    crash) echo "[12:00:09 ERROR]: Encountered an unexpected exception"; exit 1 ;;
    tps) echo "[12:00:05 INFO]: TPS from last 1m, 5m, 15m: 20.0, 20.0, 20.0" ;;
    list) echo "[12:00:05 INFO]: There are 0 of a max of 20 players online:" ;;
    *) echo "[12:00:05 INFO]: Unknown or incomplete command: $line" ;;
  esac
done
SCRIPT
  printf '%s\n' "$script" > "$STAND_IN_JAVA"
  chmod +x "$STAND_IN_JAVA"
}
# write_stand_in_ngrok <data dir>: the managed ngrok binary, as a script that
# prints a tunnel address like ngrok's `--log stdout` and runs until stopped,
# so the ngrok states never download ngrok or reach the network.
write_stand_in_ngrok() {
  local binary="$1/ngrok/ngrok"
  ensure_inside_run "$1"
  mkdir -p "$1/ngrok"
  local script
  read -r -d '' script <<'SCRIPT' || true
#!/bin/sh
echo 't=2026-12-02T12:00:00+0900 lvl=info msg="starting web service" obj=web addr=127.0.0.1:4040'
echo 't=2026-12-02T12:00:01+0900 lvl=info msg="client session established" obj=tunnels.session'
echo 't=2026-12-02T12:00:01+0900 lvl=info msg="started tunnel" obj=tunnels name=command_line addr=//localhost:25565 url=tcp://0.tcp.jp.ngrok.io:12345'
trap 'exit 0' TERM INT
while :; do sleep 1; done
SCRIPT
  printf '%s\n' "$script" > "$binary"
  chmod +x "$binary"
}

# prepare_import_sources <dir>: folders the IMPORT-* states pick, next to the
# data folder (outside it, like a real server folder elsewhere on disk).
prepare_import_sources() {
  local dir="$1"
  ensure_inside_run "$dir"
  rm -rf "$dir"
  mkdir -p "$dir/paper-survival/world" "$dir/no-jar-folder"
  printf 'fake paper jar\n' > "$dir/paper-survival/paper-1.21.4-123.jar"
  printf 'motd=Imported survival\nserver-port=25600\n' > "$dir/paper-survival/server.properties"
  printf 'eula=false\n' > "$dir/paper-survival/eula.txt"
  printf 'level\n' > "$dir/paper-survival/world/level.dat"
  printf 'server-port=25565\n' > "$dir/no-jar-folder/server.properties"
}

# Killing the app skips its quit path, so a real Java server started by a
# VERIFY-real-* state would keep running. Stop only processes whose working
# folder is inside the capture fixtures; nothing else is touched.
stop_fixture_servers() {
  local server_pid cwd
  for server_pid in $(pgrep -f -- "-jar .* nogui" || true); do
    cwd="$(lsof -a -p "$server_pid" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p' || true)"
    case "$cwd" in
      "$RUN_DIR/fixtures/"*) kill "$server_pid" 2>/dev/null || true ;;
    esac
  done
}


# With MCVECTOR_BACKGROUND=1, points APP and EXE at a copy marked LSUIElement.
# macOS may put an ordinary app in front between its launch and the moment
# BackgroundRun takes effect; it never does that with one marked this way.
use_background_app() {
  [ "${MCVECTOR_BACKGROUND:-}" = 1 ] || return 0
  local copy="$BUILD_DIR/app-background/MC-Vector Native.app" identity
  if [ ! -x "$copy/Contents/MacOS/MCVector" ] || [ "$EXE" -nt "$copy/Contents/Info.plist" ]; then
    ensure_inside_build "$copy"
    rm -rf "$copy"
    mkdir -p "$(dirname "$copy")"
    cp -Rc "$APP" "$copy"
    /usr/libexec/PlistBuddy -c "Add :LSUIElement bool true" "$copy/Contents/Info.plist"
    # The same identity as the app, so its privacy grants still count.
    identity="$(cat "$BUILD_DIR/stamps/sign-identity" 2>/dev/null || true)"
    run_logged "codesign-background" codesign --force --timestamp=none --sign "${identity:--}" "$copy"
  fi
  APP="$copy"
  EXE="$copy/Contents/MacOS/MCVector"
}

# FIXTURE_ARGS (an array, may be unset) adds arguments, such as "-assistant.markStyle gradient":
# settings for this launch only, which nothing saves.
# Sets ready (0 timeout, 1 ready, 2 Accessibility required) and pid.
launch_fixture() {
  local id="$1" data_dir="$2" log_file="$3" timeout="$4"
  local java_override deadline
  # Launch through LaunchServices like a normal app, so macOS lets it become
  # the active app (a process exec'd from a terminal stays in the background).
  # `open --stdout/--stderr` makes the launch fail, so the app reports readiness
  # by appending to MCVECTOR_CAPTURE_SIGNAL instead.
  # VERIFY-real-* states and the tour's server scene run the real Java from PATH instead of the stand-in.
  java_override="$STAND_IN_JAVA"
  case "$id" in
    VERIFY-real-*) java_override="" ;;
    TOURFILM-server) java_override="${TOUR_JAVA:-}" ;;
  esac
  # MCVECTOR_GLASS_LOG=<file> passes on, so the app traces GlassKit's motion there.
  # MC_VECTOR_E2E=1 keeps the ngrok token in memory instead of the Keychain.
  # STRESS_* and LIVE_* variables pass on too (debug-only checks read by the app).
  local stress_env=() pair
  while IFS= read -r pair; do
    [ -n "$pair" ] && stress_env+=(--env "$pair")
  done < <(env | rg '^(STRESS|LIVE)_' || true)
  # MCVECTOR_BACKGROUND=1 (e2e.sh) keeps the app behind the one in use.
  local open_flags=(-n -F)
  if [ "${MCVECTOR_BACKGROUND:-}" = 1 ]; then open_flags+=(-g --env MCVECTOR_BACKGROUND=1); fi
  if ! open "${open_flags[@]}" "$APP" --env "MCVECTOR_DATA_DIR=$data_dir" --env "MCVECTOR_CAPTURE_SIGNAL=$log_file" \
    --env "MC_VECTOR_E2E=1" ${stress_env[@]+"${stress_env[@]}"} \
    --env "MCVECTOR_DEBUG_JAVA=$java_override" --env "MCVECTOR_GLASS_LOG=${MCVECTOR_GLASS_LOG:-}" \
    --args --capture-state "$id" ${FIXTURE_ARGS[@]+"${FIXTURE_ARGS[@]}"} 2>>"$log_file"; then
    return 1
  fi

  ready=0
  pid=""
  # CAPTURE_TIMEOUT (seconds) lets slow states, such as real downloads, finish.
  deadline=$((SECONDS + timeout))
  while [ "$SECONDS" -lt "$deadline" ]; do
    if [ -z "$pid" ]; then
      pid="$(pgrep -n -f "$EXE --capture-state $id" || true)"
    fi
    if rg -q "\[capture\] ready: $id" "$log_file" 2>/dev/null; then
      ready=1
      break
    fi
    # States that post mouse events need the Accessibility grant; the app
    # reports a missing grant at once (and opens the settings pane).
    if rg -q "\[capture\] accessibility required: $id" "$log_file" 2>/dev/null; then
      # Shared result read by capture.sh and e2e.sh.
      # shellcheck disable=SC2034
      ready=2
      break
    fi
    sleep 0.25
  done
  return 0
}
