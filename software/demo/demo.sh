#!/usr/bin/env bash
# The demo's only script. Run "demo.sh help" for the commands.
#
# On the laptop:
#   setup      build, keygen, deploy, copy-key, pair, cp210x, clock HZ, bitstream F.bit
#   the demo   console, board, laptop (one per terminal split)
# On the KV260 (demo.sh board calls these over SSH):
#   board-check, board-run
#
# Setup commands do only what their line in "help" says. "board" also deploys
# the source and loads the bitstream and PL clock (sudo) before every run.

script_dir=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

# --- Status lines -------------------------------------------------------------

demo_status_palette=$script_dir/status_palette.def

# demo_status TAG TEXT prints "(HH:MM:SS)[TAG] TEXT", colored on a capable
# terminal, with the tag colors shared with the C program and console.py.
demo_status() {
    local tag=$1 text=$2 color='' entry time
    while IFS= read -r entry; do
        if [[ $entry == "DEMO_TAG(\"$tag\", \""* ]]; then
            color=${entry#*, \"}
            color=${color%\"\)}
            break
        fi
    done <"$demo_status_palette"
    time=$(date '+%H:%M:%S') || time='--:--:--'
    if [[ -t 1 && ${TERM:-dumb} != dumb && -z ${NO_COLOR+x} && -n $color ]]; then
        printf '\033[1;34m(%s)\033[0m\033[%sm[%s]\033[0m %s\n' "$time" "$color" "$tag" "$text"
    else
        printf '(%s)[%s] %s\n' "$time" "$tag" "$text"
    fi
}

die() {
    demo_status ERROR "$1" >&2
    exit 1
}

# --- Settings (laptop) --------------------------------------------------------

software_dir=$(dirname "$script_dir")
project_dir=$(dirname "$software_dir")

BOARDS=(debian@192.168.200.6 debian@192.168.2.132)
HC05=${DEMO_HC05:-00:25:11:02:85:B9}
SERIAL_UUID=00001101-0000-1000-8000-00805f9b34fb
BINARY=$project_dir/build/host/demo
PSK=$project_dir/artifacts/secure-chat/link.psk
RECEIVE=$project_dir/artifacts/secure-chat/received
BITSTREAM=${DEMO_BIT:-$project_dir/vivado/kv260/kv260.runs/impl_1/SOC_top_wrapper.bit}
CLOCK=${DEMO_CLOCK:-200000000}
CONSOLE_PORT=8765
BOARD_CONSOLE_PORT=18765
REMOTE=Asle/demo # on the board, relative to the SSH login directory (home)
RUN_DIR=${XDG_RUNTIME_DIR:-/tmp}/demo-$(id -u)
SSH_CONTROL=$RUN_DIR/ssh-%C

# Files copied to the board, relative to software/. Helpers go to ~/Asle/demo;
# code keeps its layout under ~/Asle/demo/src.
HELPERS=(demo/demo.sh demo/status_palette.def demo/console.py demo/demo_status.py)

# Sets CODE (files deployed to src/) and LAPTOP_SOURCES (laptop build inputs).
list_sources() {
    local demo_sources=("$script_dir"/*.c "$script_dir"/*.h)

    demo_sources=("${demo_sources[@]#"$software_dir"/}" demo/status_palette.def)
    CODE=(aead_uio.c aead_uio_api.c aead_uio_api.h aead_uio_internal.h "${demo_sources[@]}")
    LAPTOP_SOURCES=(aead_uio_api.c aead_uio_api.h aead_uio_internal.h "${demo_sources[@]}")
}

# --- SSH and shared markers (laptop) -----------------------------------------

# Private directory for the SSH socket and the markers the splits share.
make_run_dir() {
    mkdir -p "$RUN_DIR"
    chmod 700 "$RUN_DIR"
    [[ -O $RUN_DIR && ! -L $RUN_DIR ]] || die "$RUN_DIR is not yours."
}

# Refuses to run a second copy of the same split (board or laptop). The lock
# is released when this script exits.
single_instance() {
    make_run_dir
    exec {lock_fd}>"$RUN_DIR/$1.lock"
    flock -n "$lock_fd" || die "Another 'demo.sh $1' is already running."
}

# Sets BOARD: DEMO_HOST if given, else the first board that answers on port 22.
pick_board() {
    local candidate

    if [[ -n ${DEMO_HOST:-} ]]; then
        BOARD=$DEMO_HOST
    else
        BOARD=
        for candidate in "${BOARDS[@]}"; do
            if timeout 2 bash -c ": </dev/tcp/${candidate#*@}/22" 2>/dev/null; then
                BOARD=$candidate
                break
            fi
        done
        [[ -n $BOARD ]] || die "No board on SSH port 22. Set DEMO_HOST."
    fi
    demo_status INFO "Board: $BOARD"
}

# One shared SSH login per board. The password is asked here, once.
open_ssh() {
    if ssh -o ControlPath="$SSH_CONTROL" -O check "$BOARD" 2>/dev/null; then
        demo_status OK 'SSH already open.'
        return
    fi
    demo_status INFO "SSH to $BOARD: enter the password once."
    ssh -o ControlMaster=yes -o ControlPersist=600 -o ControlPath="$SSH_CONTROL" \
        -o ConnectTimeout=5 -N -f "$BOARD" || die "SSH login to $BOARD failed."
    demo_status OK 'SSH open.'
}

connect_board() {
    make_run_dir
    pick_board
    open_ssh
}

# Runs a command on the board over the shared connection; never asks for a password.
board_ssh() {
    ssh -o ControlMaster=no -o ControlPath="$SSH_CONTROL" -o BatchMode=yes "$BOARD" "$@"
}

# Same, with a terminal, for interactive programs and sudo prompts.
board_tty() {
    ssh -t -o ControlMaster=no -o ControlPath="$SSH_CONTROL" -o BatchMode=yes "$BOARD" "$@"
}

# True while a board endpoint is running.
board_busy() {
    board_ssh "p=\$(cat $REMOTE/.run/ready 2>/dev/null) && kill -0 \"\$p\" 2>/dev/null"
}

refuse_if_busy() {
    if board_busy; then
        die 'Board endpoint is running.'
    fi
}

# True while the process named in a local marker file is alive.
marker_alive() {
    local pid

    pid=$(cat "$1" 2>/dev/null) && [[ $pid =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null
}

# --- HC-05 (laptop) -----------------------------------------------------------

hc05_paired() {
    local info

    info=$(bluetoothctl info "$HC05" 2>&1) || return 1
    grep -Eqi '(Paired|Bonded): yes' <<<"$info" && grep -qi "$SERIAL_UUID" <<<"$info"
}

# Opens and closes one RFCOMM connection to the HC-05. Sends nothing.
hc05_probe() {
    python3 - "$HC05" <<'PY' 2>/dev/null
import socket, sys
s = socket.socket(socket.AF_BLUETOOTH, socket.SOCK_STREAM, socket.BTPROTO_RFCOMM)
s.settimeout(10)
try:
    s.connect((sys.argv[1], 1))
finally:
    s.close()
PY
}

# The laptop sometimes reports "Host is down" until it runs a classic
# (BR/EDR) scan and sees the HC-05 again. Probe, and scan between tries.
hc05_reach() {
    local try

    [[ ${DEMO_NO_PROBE:-} == 1 ]] && return 0 # tests only: no radio
    for try in 1 2 3; do
        hc05_probe && return 0
        demo_status WAIT "HC-05 not reachable ($try/3), scanning..."
        timeout 10 bluetoothctl --timeout 6 scan bredr >/dev/null 2>&1 || true
    done
    hc05_probe
}

# --- Setup commands (laptop) --------------------------------------------------

cmd_build() {
    if ! command -v pkg-config >/dev/null || ! pkg-config --exists libcrypto bluez; then
        if [[ -z ${DEMO_IN_NIX:-} ]] && command -v nix >/dev/null; then
            demo_status INFO 'Headers missing, using nix develop.'
            DEMO_IN_NIX=1 exec nix develop --impure \
                --expr 'with import <nixpkgs> {}; mkShell { packages = [ gcc pkg-config openssl bluez ]; }' \
                -c "$script_dir/demo.sh" "$COMMAND" # rerun the whole command (build or setup)
        fi
        die 'Need pkg-config, OpenSSL and BlueZ headers.'
    fi
    mkdir -p "$(dirname "$BINARY")"
    demo_status BUILD 'Building laptop program...'
    # shellcheck disable=SC2046 # pkg-config prints several words on purpose
    cc -std=c99 -O2 -Wall -Wextra -Werror -DDEMO_TERMINAL -I"$script_dir" \
        "$script_dir"/*.c "$software_dir/aead_uio_api.c" \
        $(pkg-config --cflags --libs libcrypto bluez) -o "$BINARY" || die 'Build failed.'
    demo_status OK 'Built.'
}

cmd_keygen() {
    [[ -x $BINARY ]] || die 'Run: demo.sh build'
    [[ -e $PSK ]] && die 'Key already exists.'
    mkdir -p "$(dirname "$PSK")"
    chmod 700 "$(dirname "$PSK")"
    "$BINARY" --keygen "$PSK" || die 'Key creation failed.'
    demo_status OK 'Key created.'
}

# Copies helpers and code to the board. Run again freely: keys and received
# files are not touched. Needs an open connection (connect_board).
copy_source() {
    local stage f

    list_sources
    # Stage the board layout locally, then copy it in one tar stream.
    stage=$(mktemp -d)
    mkdir -p "$stage/src/demo"
    for f in "${HELPERS[@]}"; do cp "$software_dir/$f" "$stage/"; done
    for f in "${CODE[@]}"; do cp "$software_dir/$f" "$stage/src/$f"; done
    demo_status INFO "Copying $((${#HELPERS[@]} + ${#CODE[@]})) files to ~/$REMOTE."
    if ! tar -C "$stage" -cf - . | board_ssh "mkdir -p $REMOTE && tar -xf - -C $REMOTE"; then
        rm -rf "$stage"
        die 'Copy failed.'
    fi
    rm -rf "$stage"
    demo_status OK 'Source copied.'
}

cmd_deploy() {
    connect_board
    copy_source
}

# Puts the laptop key on the board if it has none. A different key there
# stops the run: keys are never replaced. Needs an open connection.
copy_key() {
    local theirs

    [[ -r $PSK ]] || die 'No laptop key. Run: demo.sh keygen'
    if theirs=$(board_ssh "sha256sum <$REMOTE/link.psk" 2>/dev/null); then
        [[ $theirs == "$(sha256sum <"$PSK")" ]] ||
            die 'Board has a different key. Remove it there first.'
        demo_status OK 'Board has the same key.'
        return
    fi
    board_ssh "mkdir -p $REMOTE && umask 077 && set -C && cat >$REMOTE/link.psk" <"$PSK" || die 'Key copy failed.'
    demo_status OK 'Key copied.'
}

cmd_copy_key() {
    connect_board
    copy_key
}

cmd_pair() {
    bluetoothctl power on >/dev/null || die 'Cannot power on Bluetooth.'
    demo_status INFO "Pairing $HC05. Enter the PIN if asked."
    bluetoothctl --timeout=10 scan on >/dev/null || true
    bluetoothctl --agent=KeyboardDisplay --timeout=60 pair "$HC05" || true
    hc05_paired || die "Pairing failed."
    demo_status OK "HC-05 paired."
}

cmd_cp210x() {
    connect_board
    board_tty 'sudo modprobe cp210x' || die 'modprobe cp210x failed.'
    demo_status OK 'cp210x loaded.'
    if ! board_ssh 'ls /dev/serial/by-id/*CP2102* >/dev/null 2>&1'; then
        die 'Board sees no CP2102. Check the USB cable.'
    fi
    demo_status OK "CP2102 port: $(board_ssh 'ls /dev/serial/by-id/*CP2102*')"
}

cmd_clock() {
    [[ ${1:-} =~ ^[1-9][0-9]*$ ]] || die 'Usage: demo.sh clock HZ'
    connect_board
    refuse_if_busy
    board_tty "printf '%s\n' $1 | sudo tee /sys/bus/platform/devices/fclk0/set_rate >/dev/null" ||
        die 'Clock failed.'
    demo_status RESULT "PL clock $(board_ssh 'cat /sys/bus/platform/devices/fclk0/set_rate') Hz."
}

# Copies a bitstream to ~/Asle/demo/bit when the board copy differs. Sets BIT_NAME.
upload_bitstream() {
    local file=$1 hash

    [[ $file == *.bit && -r $file ]] || die "No .bit file: $file"
    BIT_NAME=demo-$(basename "$file")
    [[ $BIT_NAME =~ ^[A-Za-z0-9._-]+$ ]] || die 'Bad bitstream file name.'
    hash=$(sha256sum <"$file")
    if [[ $(board_ssh "sha256sum <$REMOTE/bit/$BIT_NAME" 2>/dev/null) != "$hash" ]]; then
        board_ssh "mkdir -p $REMOTE/bit && cat >$REMOTE/bit/$BIT_NAME" <"$file" || die 'Bitstream copy failed.'
        demo_status INFO 'Bitstream copied.'
    fi
    demo_status INFO "Bitstream $(basename "$file") ${hash:0:8}"
}

# Loads ~/Asle/demo/bit/BIT_NAME through FPGA Manager and, when a frequency
# is given, sets the PL clock: one sudo call, so at most one password prompt.
load_fpga() {
    local hz=${1:-} commands state

    commands="cp $REMOTE/bit/$BIT_NAME /lib/firmware/$BIT_NAME &&
        echo 0 >/sys/class/fpga_manager/fpga0/flags &&
        echo $BIT_NAME >/sys/class/fpga_manager/fpga0/firmware"
    if [[ -n $hz ]]; then
        commands+=" && echo $hz >/sys/bus/platform/devices/fclk0/set_rate"
    fi
    demo_status INFO 'Loading bitstream (sudo)...'
    board_tty "sudo sh -c '$commands'" || die 'Bitstream load failed.'
    state=$(board_ssh 'cat /sys/class/fpga_manager/fpga0/state')
    [[ $state == operating ]] || die "FPGA state: $state"
    demo_status RESULT "FPGA operating, clock $(board_ssh 'cat /sys/bus/platform/devices/fclk0/set_rate') Hz."
}

cmd_bitstream() {
    connect_board
    refuse_if_busy
    upload_bitstream "${1:-}"
    load_fpga
}

# Every setup step in order. Steps already done are skipped, so it is safe to
# run again. A different key on the board stops it: keys are never replaced.
cmd_setup() {
    demo_status INFO 'Step 1/6: build.'
    cmd_build
    demo_status INFO 'Step 2/6: key.'
    if [[ -e $PSK ]]; then
        "$BINARY" --check-key "$PSK" >/dev/null || die 'Existing key is invalid.'
        demo_status OK 'Using the existing key.'
    else
        cmd_keygen
    fi
    demo_status INFO 'Step 3/6: pairing.'
    if hc05_paired; then
        demo_status OK 'HC-05 already paired.'
    else
        cmd_pair
    fi
    demo_status INFO 'Step 4/6: deploy.'
    cmd_deploy
    demo_status INFO 'Step 5/6: copy key.'
    cmd_copy_key
    demo_status INFO 'Step 6/6: CP2102.'
    if board_ssh 'ls /dev/serial/by-id/*CP2102* >/dev/null 2>&1'; then
        demo_status OK 'CP2102 present.'
    else
        cmd_cp210x
    fi
    demo_status RESULT 'Setup done.'
}

# --- The demo (laptop) --------------------------------------------------------

cmd_console() {
    exec python3 "$script_dir/console.py" serve --listen "127.0.0.1:$CONSOLE_PORT" --explain
}

# Forwards board port 18765 to the console on this laptop (forward or cancel).
console_tunnel() {
    ssh -o ControlPath="$SSH_CONTROL" -O "$1" -R "$BOARD_CONSOLE_PORT:127.0.0.1:$CONSOLE_PORT" "$BOARD" 2>/dev/null
}

cmd_board() {
    single_instance board
    connect_board
    trap 'rm -f "$RUN_DIR/board"; console_tunnel cancel || true' EXIT
    trap 'exit 130' INT TERM HUP
    echo "$BOARD" >"$RUN_DIR/board"
    board_busy && die 'Board endpoint already running.'
    copy_source
    copy_key
    [[ $CLOCK =~ ^[1-9][0-9]*$ ]] || die "Bad DEMO_CLOCK: $CLOCK"
    upload_bitstream "$BITSTREAM"
    load_fpga "$CLOCK"
    board_tty "bash $REMOTE/demo.sh board-check" || die 'Board checks failed.'
    if ! marker_alive "$RUN_DIR/laptop"; then
        demo_status WAIT 'Board ready, waiting for laptop...'
        until marker_alive "$RUN_DIR/laptop"; do sleep 1; done
    fi
    console_tunnel cancel || true
    if console_tunnel forward; then
        demo_status OK 'Console tunnel up.'
    else
        demo_status WARN "Board port $BOARD_CONSOLE_PORT busy; no board events in console."
    fi
    board_tty "bash $REMOTE/demo.sh board-run"
}

# True when the laptop program is missing or older than its sources.
laptop_build_stale() {
    local file

    list_sources
    [[ -x $BINARY ]] || return 0
    for file in "${LAPTOP_SOURCES[@]}"; do
        [[ $software_dir/$file -nt $BINARY ]] && return 0
    done
    return 1
}

cmd_laptop() {
    single_instance laptop
    if laptop_build_stale; then
        cmd_build
    fi
    "$BINARY" --check-key "$PSK" >/dev/null || die 'Bad laptop key. Run: demo.sh keygen'
    demo_status OK 'Laptop ready.'
    hc05_paired || die 'HC-05 not paired. Run: demo.sh pair'
    demo_status OK 'HC-05 paired.'
    hc05_reach ||
        die 'HC-05 does not answer. Check power and range.'
    demo_status OK 'HC-05 reachable.'
    umask 077
    mkdir -p "$RECEIVE"
    trap 'rm -f "$RUN_DIR/laptop"' EXIT
    trap 'exit 130' INT TERM HUP
    echo $$ >"$RUN_DIR/laptop"
    demo_status WAIT 'Waiting for the board...'
    until [[ -s $RUN_DIR/board ]] && BOARD=$(cat "$RUN_DIR/board") && board_busy 2>/dev/null; do
        sleep 1
    done
    # The HC-05 can drop out of reach while the board starts; check again.
    hc05_reach || die 'HC-05 stopped answering. Restart both.'
    # Give the board a moment to open its serial port before data arrives.
    sleep 2
    demo_status INFO 'Connecting...'
    python3 "$script_dir/console.py" run --name laptop --server "127.0.0.1:$CONSOLE_PORT" -- \
        "$BINARY" --role laptop --bluetooth "$HC05" --channel 1 \
        --psk "$PSK" --receive "$RECEIVE" --timeout-ms 60000
}

# --- On the KV260 (in ~/Asle/demo; read-only checks, no sudo) ------------------

RFC_LINES=("PASS RFC encrypt: 114 payload bytes, AUTH_OK=0"
           "PASS RFC decrypt: 114 payload bytes, AUTH_OK=1"
           "PASS RFC decrypt bad tag (rejected): 114 payload bytes, AUTH_OK=0")

# Sets UIO to the device whose map0 starts at 0xa0000000 (or DEMO_UIO).
find_uio() {
    local state map found=()

    state=$(cat /sys/class/fpga_manager/fpga0/state 2>/dev/null || true)
    [[ $state == operating ]] ||
        die "FPGA state is '${state:-missing}'. Run: demo.sh bitstream"
    if [[ -n ${DEMO_UIO:-} ]]; then
        UIO=$DEMO_UIO
    else
        for map in /sys/class/uio/uio*/maps/map0; do
            if [[ -r $map/addr ]] && (($(cat "$map/addr") == 0xa0000000)); then
                found+=("/dev/$(basename "$(dirname "$(dirname "$map")")")")
            fi
        done
        ((${#found[@]} == 1)) || die "Need one UIO at 0xa0000000, found ${#found[@]}."
        UIO=${found[0]}
    fi
    [[ -c $UIO && -r $UIO && -w $UIO ]] || die "No access to $UIO."
}

# Sets SERIAL to the CP2102 port (or DEMO_SERIAL) and checks nobody holds it.
find_serial() {
    local device fd found

    if [[ -n ${DEMO_SERIAL:-} ]]; then
        SERIAL=$DEMO_SERIAL
    else
        found=(/dev/serial/by-id/*CP2102*)
        [[ ${#found[@]} == 1 && -e ${found[0]} ]] || die 'No single CP2102. Run: demo.sh cp210x'
        SERIAL=${found[0]}
    fi
    [[ -c $SERIAL && -r $SERIAL && -w $SERIAL ]] || die "No access to $SERIAL (dialout?)."
    device=$(readlink -f "$SERIAL")
    for fd in /proc/[0-9]*/fd/*; do
        if [[ $(readlink "$fd" 2>/dev/null) == "$device" ]]; then
            fd=${fd#/proc/}
            die "$device is in use by pid ${fd%%/*}."
        fi
    done
}

build_board() {
    local d=src/demo

    demo_status BUILD 'Building board programs...'
    cc -std=c99 -O2 -Wall -Wextra -Werror -DDEMO_SERIAL_ONLY -DDEMO_TERMINAL -I"$d" \
        "$d"/*.c src/aead_uio_api.c -lcrypto -o src/demo_kv260 || die 'Build of demo_kv260 failed.'
    cc -std=c99 -O2 -Wall -Wextra -Werror src/aead_uio.c src/aead_uio_api.c -o src/aead_uio ||
        die 'Build of aead_uio failed.'
    demo_status OK 'Built.'
}

endpoint_running() {
    local p

    p=$(cat .run/ready 2>/dev/null) && kill -0 "$p" 2>/dev/null
}

run_rfc_tests() {
    local output line rc=0

    demo_status INFO 'Running RFC tests...'
    output=$(src/aead_uio --device "$UIO" --test all --timeout-ms 5000 2>&1) || rc=$?
    printf '%s\n' "$output"
    if ((rc > 128)); then
        die "RFC test killed by $(kill -l $((rc - 128))). Wrong bitstream or clock?"
    elif ((rc != 0)); then
        demo_status WARN "RFC test exit code $rc."
    fi
    for line in "${RFC_LINES[@]}"; do
        grep -Fxq "$line" <<<"$output" || die 'RFC tests failed.'
    done
    demo_status OK 'RFC tests passed.'
}

cmd_board_check() {
    local rate

    cd "$script_dir" || exit 1
    endpoint_running && die 'Board endpoint already running.'
    find_uio
    rate=$(cat /sys/bus/platform/devices/fclk0/set_rate 2>/dev/null) || die 'Cannot read PL clock.'
    if [[ ! $rate =~ ^[0-9]+$ ]] || ((rate == 0)); then
        die "PL clock reads '$rate'."
    fi
    demo_status OK "FPGA ok, $UIO, clock $rate Hz"
    find_serial
    demo_status OK "Serial: $SERIAL"
    build_board
    src/demo_kv260 --check-key link.psk >/dev/null || die 'Bad board key. Run: demo.sh copy-key'
    demo_status OK 'Board key ok.'
    run_rfc_tests
}

cmd_board_run() {
    cd "$script_dir" || exit 1
    endpoint_running && die 'A board endpoint is already running.'
    find_uio
    find_serial
    umask 077
    mkdir -p .run
    trap 'rm -f .run/ready' EXIT
    trap 'exit 130' INT TERM HUP
    # The laptop waits for this file, then connects.
    echo $$ >.run/ready
    demo_status INFO 'Board endpoint up, waiting for laptop.'
    python3 console.py run --name kv260 --server "127.0.0.1:${DEMO_CONSOLE_PORT:-18765}" -- \
        src/demo_kv260 --role kv260 --serial "$SERIAL" --baud 230400 --uio "$UIO" \
        --psk link.psk --receive . --timeout-ms 60000
}

# --- Commands -------------------------------------------------------------------

usage() {
    local line

    while IFS= read -r line; do demo_status HELP "$line"; done <<'HELP'
Setup (laptop):
  demo.sh setup            all steps below in order, skipping what is already done
  demo.sh build            build the laptop program (uses nix develop if headers are missing)
  demo.sh keygen           create the laptop key; never replaces an existing one
  demo.sh deploy           copy helpers to ~/Asle/demo and code to ~/Asle/demo/src (board does it too)
  demo.sh copy-key         copy the laptop key to the board; never replaces one
  demo.sh pair             pair the HC-05 with bluetoothctl
  demo.sh cp210x           load the CP2102 driver on the board (sudo)
  demo.sh clock HZ         set the PL clock, e.g. 200000000 (sudo)
  demo.sh bitstream F.bit  load a bitstream through FPGA Manager (sudo)
Demo (laptop, one per terminal split):
  demo.sh console          activity console; start it first
  demo.sh board            deploy, key, bitstream and clock (sudo), check, start the endpoint
  demo.sh laptop           build if needed, check the laptop, wait for the board, connect to the HC-05
On the KV260 (demo.sh board runs these over SSH):
  demo.sh board-check      check FPGA, UIO, clock, serial port and key; build; RFC tests
  demo.sh board-run        start the board endpoint
Settings: DEMO_HOST=user@address, DEMO_HC05=AA:BB:.., DEMO_BIT=file.bit, DEMO_CLOCK=Hz.
HELP
}

main() {
    set -euo pipefail
    COMMAND=${1:-}
    case $COMMAND in
        setup) cmd_setup ;;
        build) cmd_build ;;
        keygen) cmd_keygen ;;
        deploy) cmd_deploy ;;
        copy-key) cmd_copy_key ;;
        pair) cmd_pair ;;
        cp210x) cmd_cp210x ;;
        clock) cmd_clock "${2:-}" ;;
        bitstream) cmd_bitstream "${2:-}" ;;
        console) cmd_console ;;
        board) cmd_board ;;
        laptop) cmd_laptop ;;
        board-check) cmd_board_check ;;
        board-run) cmd_board_run ;;
        help | -h | --help) usage ;;
        *)
            usage
            exit 2
            ;;
    esac
}

# Sourcing the file (as the tests do) only defines the functions.
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
