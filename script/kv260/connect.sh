#!/usr/bin/env bash
set -Eeuo pipefail

demo_status_palette=$(CDPATH='' cd -- "$(dirname -- "$0")/../../software/demo" && pwd)/status_palette.def

# demo_status TAG TEXT prints "(HH:MM:SS)[TAG] TEXT" with the demo's tag colors.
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

readonly interface="enp3s0"
readonly host_ip="192.168.200.1"
readonly host_cidr="${host_ip}/24"
readonly subnet="192.168.200.0/24"
readonly lease_range="192.168.200.6,192.168.200.6,255.255.255.0,1h"
readonly profile_prefix="myCC20P1305-direct-link-"
readonly firewall_chain="nixos-fw"
readonly firewall_accept_chain="nixos-fw-accept"
readonly firewall_comment="mycc20p1305-direct-dhcp"
readonly forward_chain="MYCC20P1305-KV260-FWD"
readonly nat_chain="MYCC20P1305-KV260-NAT"
readonly runtime_prefix="/run/mycc20p1305-direct-link."

usage() {
    cat <<'EOF'
Share the laptop's current IPv4 connection with a KV260 over RJ45.

The script immediately configures 192.168.200.1/24 on enp3s0, gives the
connected device 192.168.200.6, advertises the laptop as its gateway, and
passes through the DNS servers from the current default-route connection. It
does not wait for an upstream DHCP server. IPv4 forwarding and NAT are limited
to this link and the detected uplink. Press Ctrl-C to stop DHCP and restore
the network settings changed by this script.

Usage:
  script/kv260/connect.sh
  script/kv260/connect.sh --help

This uses the installed dnsmasq. Another active IPv4 address on enp3s0 is
left untouched and causes the script to stop with an error.
EOF
}

fail() {
    demo_status ERROR "$*" >&2
    exit 1
}

trusted_binary() {
    local candidate="$1"
    local resolved owner mode mode_bits

    [[ -x "$candidate" ]] || fail "dnsmasq is not executable: $candidate"
    resolved="$(readlink -f -- "$candidate")" || fail "cannot resolve dnsmasq path"
    owner="$(stat -c '%u' -- "$resolved")"
    mode="$(stat -c '%a' -- "$resolved")"
    mode_bits=$((8#$mode))
    [[ "$owner" == 0 ]] || fail "dnsmasq must resolve to a root-owned binary"
    (( (mode_bits & 0022) == 0 )) || fail "dnsmasq must not be writable by group or others"
    printf '%s\n' "$resolved"
}

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    usage
    exit 0
fi

dnsmasq_candidate=""
if [[ "${1:-}" == "--_dnsmasq-bin" ]]; then
    [[ "$#" == 2 ]] || fail "invalid internal invocation"
    dnsmasq_candidate="$2"
elif [[ "$#" != 0 ]]; then
    usage >&2
    exit 2
fi

if [[ "$EUID" != 0 ]]; then
    if [[ -z "$dnsmasq_candidate" ]]; then
        dnsmasq_candidate="$(command -v dnsmasq || true)"
    fi
    [[ -n "$dnsmasq_candidate" ]] || fail "dnsmasq is not installed or missing from PATH"
    dnsmasq_candidate="$(trusted_binary "$dnsmasq_candidate")"
    sudo_bin="$(command -v sudo || true)"
    [[ -n "$sudo_bin" ]] || fail "sudo is required"
    script_path="$(readlink -f -- "$0")"
    exec "$sudo_bin" -- "$script_path" --_dnsmasq-bin "$dnsmasq_candidate"
fi

if [[ -z "$dnsmasq_candidate" ]]; then
    dnsmasq_candidate="$(command -v dnsmasq || true)"
fi
[[ -n "$dnsmasq_candidate" ]] || fail "dnsmasq is not installed or missing from PATH"
readonly dnsmasq_bin="$(trusted_binary "$dnsmasq_candidate")"

for command_name in awk flock ip iptables mktemp nmcli readlink sleep stat sysctl tr; do
    command -v "$command_name" >/dev/null 2>&1 || fail "required command is missing: $command_name"
done

readonly nmcli_bin="$(command -v nmcli)"
readonly ip_bin="$(command -v ip)"
readonly iptables_bin="$(command -v iptables)"
readonly sysctl_bin="$(command -v sysctl)"
[[ -d "/sys/class/net/$interface" ]] || fail "network interface $interface is unavailable"
[[ "$("$nmcli_bin" -g RUNNING general 2>/dev/null || true)" == "running" ]] || fail "NetworkManager is not running"

route_output="$("$ip_bin" -4 route get 1.1.1.1 2>/dev/null || true)"
uplink="$(printf '%s\n' "$route_output" | awk 'NR == 1 { for (i = 1; i <= NF; i++) if ($i == "dev") { print $(i + 1); exit } }')"
[[ -n "$uplink" && -d "/sys/class/net/$uplink" ]] || fail "cannot detect an active IPv4 uplink"
[[ "$uplink" != "$interface" && "$uplink" != "lo" ]] || fail "the default route points to $uplink, not an uplink interface"
readonly uplink

dns_raw="$("$nmcli_bin" -g IP4.DNS device show "$uplink" 2>/dev/null || true)"
mapfile -t dns_servers < <(
    printf '%s\n' "$dns_raw" |
        awk -F '[ |,]+' '{ for (i = 1; i <= NF; i++) if ($i ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/ && $i !~ /^127\./) print $i }'
)
(( ${#dns_servers[@]} > 0 )) || fail "NetworkManager has no usable IPv4 DNS servers for uplink $uplink"
dns_option="$(IFS=,; printf '%s' "${dns_servers[*]}")"

mkdir -p /run/lock
exec 9>/run/lock/mycc20p1305-direct-link.lock
flock -n 9 || fail "another KV260 Internet-sharing session is already running"

readonly dhcp_rule=(
    -i "$interface"
    -p udp
    --sport 68
    --dport 67
    -m comment
    --comment "$firewall_comment"
    -j "$firewall_accept_chain"
)
readonly forward_jump_rule=(-j "$forward_chain")
readonly nat_jump_rule=(-s "$subnet" -j "$nat_chain")

remove_filter_rule() {
    local chain="$1"
    shift

    while "$iptables_bin" -C "$chain" "$@" >/dev/null 2>&1; do
        "$iptables_bin" -D "$chain" "$@" || break
    done
}

remove_nat_rule() {
    local chain="$1"
    shift

    while "$iptables_bin" -t nat -C "$chain" "$@" >/dev/null 2>&1; do
        "$iptables_bin" -t nat -D "$chain" "$@" || break
    done
}

remove_managed_firewall() {
    remove_filter_rule "$firewall_chain" "${dhcp_rule[@]}"
    remove_filter_rule FORWARD "${forward_jump_rule[@]}"
    remove_nat_rule POSTROUTING "${nat_jump_rule[@]}"
    "$iptables_bin" -F "$forward_chain" >/dev/null 2>&1 || true
    "$iptables_bin" -X "$forward_chain" >/dev/null 2>&1 || true
    "$iptables_bin" -t nat -F "$nat_chain" >/dev/null 2>&1 || true
    "$iptables_bin" -t nat -X "$nat_chain" >/dev/null 2>&1 || true
}

cleanup_stale_profiles() {
    local uuid profile_name

    while IFS= read -r uuid; do
        [[ -n "$uuid" ]] || continue
        profile_name="$("$nmcli_bin" -g connection.id connection show uuid "$uuid" 2>/dev/null || true)"
        case "$profile_name" in
            "$profile_prefix"*)
                "$nmcli_bin" connection down uuid "$uuid" >/dev/null 2>&1 || true
                "$nmcli_bin" connection delete uuid "$uuid" >/dev/null 2>&1 || true
                ;;
        esac
    done < <("$nmcli_bin" -g UUID connection show)
}

restore_runtime_state() {
    local dir="$1"
    local value

    if [[ -f "$dir/ip-forward" ]]; then
        IFS= read -r value < "$dir/ip-forward" || true
        if [[ "$value" == 0 || "$value" == 1 ]]; then
            "$sysctl_bin" -w "net.ipv4.ip_forward=$value" >/dev/null 2>&1 || true
        fi
    fi
    if [[ -f "$dir/address-added" ]]; then
        IFS= read -r value < "$dir/address-added" || true
        if [[ "$value" == yes ]]; then
            "$ip_bin" address del "$host_cidr" dev "$interface" >/dev/null 2>&1 || true
        fi
    fi
    if [[ -f "$dir/link-was-up" ]]; then
        IFS= read -r value < "$dir/link-was-up" || true
        if [[ "$value" == no ]]; then
            "$ip_bin" link set dev "$interface" down >/dev/null 2>&1 || true
        fi
    fi
    if [[ -f "$dir/managed-state" ]]; then
        IFS= read -r value < "$dir/managed-state" || true
        if [[ "$value" == yes || "$value" == no ]]; then
            "$nmcli_bin" device set "$interface" managed "$value" >/dev/null 2>&1 || true
        fi
    fi
}

cleanup_stale_runtime() {
    local dir pidfile pid command_line

    for dir in "${runtime_prefix}"*; do
        [[ -d "$dir" ]] || continue
        pidfile="$dir/dnsmasq.pid"
        if [[ -f "$pidfile" ]]; then
            IFS= read -r pid < "$pidfile" || true
            if [[ "${pid:-}" =~ ^[1-9][0-9]*$ && -r "/proc/$pid/cmdline" ]]; then
                command_line="$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null || true)"
                if [[ "$command_line" == *"$pidfile"* && "$command_line" == *"--interface=$interface"* ]]; then
                    kill "$pid" 2>/dev/null || true
                    for _ in {1..20}; do
                        kill -0 "$pid" 2>/dev/null || break
                        sleep 0.1
                    done
                    if kill -0 "$pid" 2>/dev/null; then
                        kill -KILL "$pid" 2>/dev/null || true
                    fi
                fi
            fi
        fi
        restore_runtime_state "$dir"
        rm -f -- "$dir/leases" "$dir/dnsmasq.log" "$pidfile"
        rm -f -- "$dir/ip-forward" "$dir/address-added" "$dir/link-was-up" "$dir/managed-state"
        rmdir -- "$dir" 2>/dev/null || true
    done
}

dnsmasq_pid=""
runtime_dir=""

cleanup() {
    local exit_status=$?

    trap - EXIT HUP INT TERM
    if [[ -n "$dnsmasq_pid" ]]; then
        kill "$dnsmasq_pid" 2>/dev/null || true
        wait "$dnsmasq_pid" 2>/dev/null || true
    fi
    remove_managed_firewall
    if [[ -n "$runtime_dir" ]]; then
        restore_runtime_state "$runtime_dir"
        rm -f -- "$runtime_dir/leases" "$runtime_dir/dnsmasq.log" "$runtime_dir/dnsmasq.pid"
        rm -f -- "$runtime_dir/ip-forward" "$runtime_dir/address-added" "$runtime_dir/link-was-up" "$runtime_dir/managed-state"
        rmdir -- "$runtime_dir" 2>/dev/null || true
    fi
    printf '\n'
    demo_status CLEANUP 'Temporary KV260 Internet-sharing state removed.'
    exit "$exit_status"
}

wait_for_interrupt() {
    local description="$1"

    printf '%s\n' "$description"
    printf 'Press Ctrl-C when finished.\n'
    if [[ -n "$dnsmasq_pid" ]]; then
        if wait "$dnsmasq_pid"; then
            dnsmasq_pid=""
            fail "dnsmasq exited unexpectedly"
        else
            local status=$?
            dnsmasq_pid=""
            fail "dnsmasq exited with status $status"
        fi
    fi
    while :; do
        sleep 3600
    done
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

cleanup_stale_profiles
cleanup_stale_runtime
remove_managed_firewall

interface_addresses="$("$ip_bin" -4 -o addr show dev "$interface" scope global | awk '{ print $4 }')"
while IFS= read -r address; do
    [[ -n "$address" ]] || continue
    [[ "$address" == "$host_cidr" ]] || fail "$interface already has IPv4 address $address; leaving it unchanged"
done <<< "$interface_addresses"

runtime_dir="$(mktemp -d "${runtime_prefix}XXXXXX")"
managed_state="$("$nmcli_bin" -g GENERAL.NM-MANAGED device show "$interface" 2>/dev/null || true)"
[[ "$managed_state" == yes || "$managed_state" == no ]] || fail "cannot read NetworkManager managed state for $interface"
link_flags="$("$ip_bin" -o link show dev "$interface" | awk -F '[<>]' '{ print $2 }')"
case ",$link_flags," in
    *,UP,*) link_was_up=yes ;;
    *) link_was_up=no ;;
esac
original_ip_forward="$("$sysctl_bin" -n net.ipv4.ip_forward)"
[[ "$original_ip_forward" == 0 || "$original_ip_forward" == 1 ]] || fail "unexpected net.ipv4.ip_forward value"
printf '%s\n' "$managed_state" > "$runtime_dir/managed-state"
printf '%s\n' "$link_was_up" > "$runtime_dir/link-was-up"
printf 'no\n' > "$runtime_dir/address-added"
printf '%s\n' "$original_ip_forward" > "$runtime_dir/ip-forward"

if [[ "$managed_state" == yes ]]; then
    "$nmcli_bin" device set "$interface" managed no >/dev/null
fi
"$ip_bin" link set dev "$interface" up
interface_addresses="$("$ip_bin" -4 -o addr show dev "$interface" scope global | awk '{ print $4 }')"
if [[ "$interface_addresses" != *"$host_cidr"* ]]; then
    printf 'yes\n' > "$runtime_dir/address-added"
    "$ip_bin" address add "$host_cidr" dev "$interface"
fi

if [[ "$original_ip_forward" != 1 ]]; then
    "$sysctl_bin" -w net.ipv4.ip_forward=1 >/dev/null
fi

"$iptables_bin" -I "$firewall_chain" 1 "${dhcp_rule[@]}"
"$iptables_bin" -N "$forward_chain"
"$iptables_bin" -A "$forward_chain" -i "$interface" -o "$uplink" -s "$subnet" \
    -m conntrack --ctstate NEW,ESTABLISHED,RELATED -j ACCEPT
"$iptables_bin" -A "$forward_chain" -i "$uplink" -o "$interface" -d "$subnet" \
    -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
"$iptables_bin" -I FORWARD 1 "${forward_jump_rule[@]}"
"$iptables_bin" -t nat -N "$nat_chain"
"$iptables_bin" -t nat -A "$nat_chain" -o "$uplink" -j MASQUERADE
"$iptables_bin" -t nat -I POSTROUTING 1 "${nat_jump_rule[@]}"

"$dnsmasq_bin" --keep-in-foreground --conf-file=/dev/null --no-resolv --port=0 \
    --interface="$interface" --bind-interfaces --dhcp-authoritative \
    --dhcp-range="$lease_range" \
    --dhcp-option="option:router,$host_ip" \
    --dhcp-option="option:dns-server,$dns_option" \
    --dhcp-leasefile="$runtime_dir/leases" --pid-file="$runtime_dir/dnsmasq.pid" \
    --log-facility="$runtime_dir/dnsmasq.log" --log-dhcp 9>&- &
dnsmasq_pid=$!

wait_for_interrupt "Gateway: $host_ip on $interface; DHCP: 192.168.200.6/24; uplink: $uplink; DNS: $dns_option. IPv4 forwarding/NAT are active. Connect to debian@192.168.200.6."
