# KV260 network helper

`connect.sh` runs on the NixOS laptop, not on the KV260. It gives the board at
`192.168.200.6` a network link and Internet access over the RJ45 cable. To
load a bitstream or set the PL clock, use `software/demo/demo.sh bitstream` and `demo.sh clock`.

It uses `enp3s0` for the board and detects the laptop's current IPv4
default route as the Internet uplink. It immediately configures the laptop as
`192.168.200.1/24` and offers `192.168.200.6/24` to one peer for one hour.
DHCP advertises the laptop as gateway and the uplink's DNS servers. The script
enables IPv4 forwarding and NAT for traffic from this subnet through that
uplink; it does not open inbound port forwarding. It does not wait for DHCP
from an upstream server and uses the installed `dnsmasq`.

This helper configures only the `192.168.200.0/24` direct link. The alternative
DEMO board at `192.168.2.132` requires its own reachable network; pick it with
`DEMO_HOST` as described in the [DEMO guide](../../software/demo/README.md).

If NetworkManager manages `enp3s0`, the script temporarily marks that device
unmanaged so it cannot replace the direct-link address with a DHCP client
address while the board connects. Ctrl-C stops DHCP, removes firewall rules,
restores the previous forwarding and NetworkManager settings, and removes the
address if the script added it. Another IPv4 address on `enp3s0` is left
untouched and makes the script stop.

Run it from the repository root:

```sh
./script/kv260/connect.sh
```

If the board already holds the old DHCP lease without a gateway or DNS, renew
it on the board after starting the script (replace `eth0` if its interface
name differs):

```sh
sudo dhclient -r eth0 && sudo dhclient eth0
```
