# Cloudflare

[Cloudflare](https://www.cloudflare.com/) serves the public DNS zone `wyde.network` and a Cloudflare
Tunnel, which carries public requests to the cluster without an open port on the router. The values
that the cluster and TrueNAS need come from the 1Password item `cloudflare` in the `Kubernetes`
vault:

| Field                      | Used by                                | Purpose                                                       |
| -------------------------- | -------------------------------------- | ------------------------------------------------------------- |
| `CLOUDFLARE_ACCOUNT_TAG`   | `cloudflared`                          | The account of the tunnel.                                    |
| `CLOUDFLARE_TUNNEL_ID`     | `cloudflared` and the bootstrap Secret | The ID of the tunnel, also the target of its DNS record.      |
| `CLOUDFLARE_TUNNEL_SECRET` | `cloudflared`                          | The secret with which `cloudflared` connects to the tunnel.   |
| `CLOUDFLARE_DNS_TOKEN`     | `cloudflare-dns`                       | The API token with which external-dns writes the DNS records. |
| `CLOUDFLARE_ZONE_ID`       | `cloudflare-dns`                       | The zone that external-dns manages.                           |
| `CLOUDFLARE_API_TOKEN`     | cert-manager and Traefik on TrueNAS    | The API token for the ACME DNS-01 challenges.                 |

## Tunnel

`cloudflared` in `kubernetes/apps/networking/cloudflared/` connects to the tunnel with a token that
its ExternalSecret builds from the account tag, the tunnel ID and the tunnel secret. The tunnel
forwards every hostname under `*.wyde.network` to the Gateway `envoy-external` and answers any other
request with HTTP 404. An `HTTPRoute` on `envoy-external` is therefore public, and the root
`AGENTS.md` requires confirmation for one.

The DNSEndpoint in the same directory points `external.wyde.network` as a CNAME record at
`<tunnel-id>.cfargotunnel.com`. Flux substitutes the ID from the Secret
`cloudflare-tunnel-id-secret` in the `networking` namespace, which the bootstrap creates from
`bootstrap/kustomize/apps/networking/cloudflared/secret.yaml`.

## DNS Records

The external-dns instance `cloudflare-dns` in `kubernetes/apps/networking/cloudflare-dns/` writes a
Cloudflare record for each `HTTPRoute` on `envoy-external` and for each DNSEndpoint. The Gateway
`envoy-external` sets `external.wyde.network` as the target of its records, so every public hostname
reaches the tunnel. With the `sync` policy, external-dns also deletes the records whose source is
gone. Its TXT records, with the prefix `k8s.<type>-` and the owner `default`, mark the records that
it manages.

The instance `unifi-dns` writes the records of every `HTTPRoute` and every LoadBalancer Service to
the UniFi gateway, so that clients on the LAN reach both Gateways directly instead of through the
tunnel.

## Create the Tunnel

These steps create the tunnel with the [`cloudflared`](https://github.com/cloudflare/cloudflared)
CLI. The first command opens a browser to authorize the CLI for the zone:

```bash
cloudflared tunnel login
cloudflared tunnel create <tunnel-name>
jq -r '.AccountTag, .TunnelID, .TunnelSecret' ~/.cloudflared/<tunnel-id>.json
```

The three values go into `CLOUDFLARE_ACCOUNT_TAG`, `CLOUDFLARE_TUNNEL_ID` and
`CLOUDFLARE_TUNNEL_SECRET`. The credentials file is then deleted, because the cluster reads the
values from 1Password.

## API Tokens

`CLOUDFLARE_DNS_TOKEN` and `CLOUDFLARE_API_TOKEN` are separate tokens, so that each one can be
revoked alone. Each needs the permissions **Zone > DNS > Edit** and **Zone > Zone > Read**, limited
to the zone `wyde.network`.
