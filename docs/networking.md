# Networking

The cluster gives each LoadBalancer Service an address from the [Cilium](https://cilium.io/) pool
`lb-pool` in `kubernetes/apps/kube-system/cilium/config/pool.yaml`, and a Service that needs a fixed
address requests it with the annotation `lbipam.cilium.io/ips`. The pool holds the range
`192.168.20.32/27`, which the DHCP range of the LAN and the fixed addresses of other hosts leave
out, and the address `192.168.20.20` of the Kubernetes API. Cilium announces these addresses over
BGP to the UniFi Cloud Gateway Fiber (UCG), which routes the LAN. Hosts in `192.168.20.0/24`, such
as the NAS and Proxmox VE, look up an address of the pool with ARP instead, so the
`CiliumL2AnnouncementPolicy` in `kubernetes/apps/kube-system/cilium/config/l2.yaml` also answers ARP
for these addresses on `bond0`. [cloudflare.md](cloudflare.md) describes the public DNS records and
the tunnel.

## BGP for Cilium

| Side    | AS      | Address         | Configuration                                        |
| ------- | ------- | --------------- | ---------------------------------------------------- |
| UCG     | `64513` | `192.168.20.1`  | The BGP configuration in UniFi Network               |
| `k8s-1` | `64514` | `192.168.20.21` | `kubernetes/apps/kube-system/cilium/config/bgp.yaml` |

Cilium advertises the LoadBalancer address of every Service and no pod or node networks.

### Configure the UCG

The UCG supports [BGP][unifi-bgp] from UniFi OS 4.2.12 on. UniFi Network takes the configuration
as a file in the format of FRRouting (FRR), which is uploaded under **Settings > Policy Engine >
Routing Table > BGP**, and keeps it across firmware updates. The file defines the cluster as a peer
group, so that another node needs only one more `neighbor` line. Its route maps accept only the
addresses of the pool from the cluster and send no routes to the cluster, which does not use them.
Cilium peers with `192.168.20.1`, the address of the UCG in the node subnet. The router ID
`192.168.1.1` in the file only names the UCG in BGP and does not select the address of the session.
The prefix lists and route maps follow the `router bgp` section, as the UniFi article requires:

```text
router bgp 64513
  bgp router-id 192.168.1.1
  neighbor k8s peer-group
  neighbor k8s remote-as 64514
  neighbor 192.168.20.21 peer-group k8s
  address-family ipv4 unicast
    neighbor k8s soft-reconfiguration inbound
    neighbor k8s route-map k8s-in in
    neighbor k8s route-map k8s-out out
  exit-address-family
exit
!
ip prefix-list k8s-lb seq 10 permit 192.168.20.20/32
ip prefix-list k8s-lb seq 20 permit 192.168.20.32/27 ge 32
!
route-map k8s-in permit 10
  match ip address prefix-list k8s-lb
exit
!
route-map k8s-out deny 10
exit
```

### Verify the Session

In an SSH session on the UCG, `vtysh -c 'show ip bgp'` lists the routes that the cluster
announces. In the cluster, this command shows the state of the session and the number of routes in
each direction:

```bash
kubectl -n kube-system exec ds/cilium -c cilium-agent -- cilium-dbg shell -- bgp/peers
```

## L2 Announcements

Cilium keeps a lease in `kube-system` for each LoadBalancer Service, and the node that holds the
lease answers ARP for the address of the Service. This command lists the leases and their holders:

```bash
kubectl -n kube-system get leases | grep cilium-l2announce
```

On a host in `192.168.20.0/24`, these bash commands connect to the syslog address and show the MAC
address that answered ARP for it. It is the MAC address of `bond0` on `k8s-1`, which
`talosctl -n 192.168.20.21 get links bond0` shows, while the state `FAILED` or `INCOMPLETE` means
that no node answers:

```bash
timeout 3 bash -c 'echo > /dev/tcp/192.168.20.45/5140' && echo reachable || echo unreachable
ip neigh show 192.168.20.45
```

`logger --server syslog.wyde.network --port 5140 --tcp test` then sends a test message, which the
query `{hostname="<host>"} test` in VictoriaLogs shows, as [monitoring.md](monitoring.md#syslog)
describes.

## Hubble

Hubble records the network flows of the cluster. Its UI at `hubble.wyde.network` on
`envoy-internal` shows them by namespace, and the Grafana dashboards _Hubble Metrics and Monitoring_
and _Hubble / Network Overview (Namespace)_ show the flow and drop metrics. This command lists the
flows that Cilium dropped in a namespace, with the reason, for example to check a network policy:

```bash
kubectl -n kube-system exec ds/cilium -c cilium-agent -- \
  hubble observe --namespace <namespace> --verdict DROPPED
```

## VPN Probe

The UCG sends the traffic of some devices through its OpenVPN client, with the kill switch on, so
these devices lose internet access while the tunnel passes no traffic. The probe `vpn-tcp` in
`kubernetes/apps/monitoring/blackbox-exporter/probes/` connects to `9.9.9.10:443`, and a second
traffic route in UniFi Network sends only this address from `k8s-1` through the tunnel, also with
the kill switch on. The alert `BlackboxVpnDown` fires when the probe fails for 5 minutes, and
`BlackboxVpnProbeAbsent` when it reports no result for 5 minutes. Pausing and resuming the VPN
client under **Settings > VPN > VPN Client** restarts the tunnel. In UniFi Network, the events of
the traffic route show the node sending traffic through the tunnel.

Flux does not manage the traffic route, so a new UCG or a new node needs it again. It is a traffic
route in UniFi Network with these settings:

| Setting     | Value                     |
| ----------- | ------------------------- |
| Source      | The device of `k8s-1`     |
| Destination | The IP address `9.9.9.10` |
| Interface   | The OpenVPN client        |
| Kill switch | On                        |

UniFi matches the device by its MAC address, so the route needs the new device after a change of the
network interfaces of the node. Without the route, the probe connects over the WAN and does not fail
with the tunnel. The test below verifies a restored route.

A test in a maintenance window shows that the probe fails closed. Before the test,
`probe_success{job="probe/monitoring/vpn-tcp"}` and `up{job="probe/monitoring/vpn-tcp"}` both return
`1`. While the VPN client is paused, `probe_success` drops to `0` and `up` stays `1`, so the scrape
still succeeds but the TCP probe fails. The client stays paused until `BlackboxVpnDown` fires, and
after it resumes, `probe_success` returns to `1`. The pause interrupts the internet access of every
device whose traffic goes through the tunnel.

## UCG Certificate

The [UniFi Easy Encrypt][easy-encrypt] script requests a Let's Encrypt certificate for the UniFi
console on the UCG. Before it requests the certificate, the script checks that the hostname of the
UCG resolves through the public DNS server in `--external-dns` to the address in `--server-ip`.
The WAN address of the UCG is shared through carrier-grade NAT, so no public record points to the
UCG. A run of the script therefore needs a temporary `A` record for `unifi.wyde.network` in
Cloudflare, with the proxy off, that points to the address in `--server-ip`, such as
`192.168.1.1`. The record is deleted after the run. Certbot renews the certificate through the
DNS-01 challenge of Cloudflare and does not need the record.

The script needs `keytool`, which the UCG did not include at the time of writing. These commands run
in an SSH session on the UCG and install `keytool` and the script:

```bash
apt install default-jdk-headless
mkdir -p ~/.local/bin
cd ~/.local/bin
curl -sO https://get.glennr.nl/unifi/extra/unifi-easy-encrypt.sh && chmod 755 unifi-easy-encrypt.sh
```

The script solves the DNS-01 challenge with a Cloudflare API token, which it reads from a file that
only root can read:

```bash
mkdir -p ~/.secrets/EUS
touch ~/.secrets/EUS/cloudflare.ini
chmod 600 ~/.secrets/EUS/cloudflare.ini
```

The file holds one line with the token, which needs the permissions that
[cloudflare.md](cloudflare.md) lists for API tokens:

```ini
dns_cloudflare_api_token = <api-token>
```

This command requests the certificate:

```bash
bash ~/.local/bin/unifi-easy-encrypt.sh --email <email> --fqdn unifi.wyde.network \
  --dns-challenge --dns-provider cloudflare \
  --dns-provider-credentials /root/.secrets/EUS/cloudflare.ini \
  --external-dns 1.1.1.1 --server-ip 192.168.1.1 --prevent-modify-firewall --skip
```

| Option                      | Effect                                                                   |
| --------------------------- | ------------------------------------------------------------------------ |
| `--email`                   | The address for the renewal notices of Let's Encrypt.                    |
| `--fqdn`                    | The hostname of the UCG, which the certificate names.                    |
| `--external-dns`            | The DNS server that resolves and validates the hostname, here `1.1.1.1`. |
| `--server-ip`               | The address that the temporary record of the hostname points to.         |
| `--prevent-modify-firewall` | Keeps the script from opening and closing port `80` on the gateway.      |
| `--skip`                    | Skips every prompt, so that the script runs without input.               |

[unifi-bgp]: https://help.ui.com/hc/en-us/articles/16271338193559-UniFi-Border-Gateway-Protocol-BGP
[easy-encrypt]: https://community.ui.com/questions/UniFi-Installation-Scripts-or-UniFi-Easy-Update-Script-or-UniFi-Lets-Encrypt-or-UniFi-Easy-Encrypt-/ccbc7530-dd61-40a7-82ec-22b17f027776
