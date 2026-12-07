# cert-manager

[cert-manager](https://cert-manager.io) requests the TLS certificates of the cluster from Let's
Encrypt and renews them before they expire. It runs in the `cert-manager` namespace, and
`kubernetes/apps/cert-manager/cert-manager/ks.yaml` defines two Flux Kustomizations:

| Kustomization               | Directory       | Content                                                                                                                                         |
| --------------------------- | --------------- | ----------------------------------------------------------------------------------------------------------------------------------------------- |
| `cert-manager`              | `app/`          | The HelmRelease with the CRDs, the two ClusterIssuers, the ExternalSecret with the Cloudflare token, the alert rules and the Grafana dashboard. |
| `cert-manager-certificates` | `certificates/` | The certificate of a host outside the cluster.                                                                                                  |

The `cert-manager` Kustomization waits until the ClusterIssuers are ready, so that the certificates
and every application that depends on it find them. The bootstrap installs cert-manager with its
CRDs before Flux, so the ClusterIssuers apply together with the HelmRelease.

## Issuers

The ClusterIssuers `letsencrypt-production` and `letsencrypt-staging` solve the ACME DNS-01
challenge through Cloudflare. They read `CLOUDFLARE_API_TOKEN` from the Secret
`cloudflare-issuer-secret`, which the ExternalSecret `cloudflare-issuer` builds from the 1Password
item `cloudflare`. [cloudflare.md](cloudflare.md) describes the token.

cert-manager checks whether the challenge records have propagated only through the DNS-over-HTTPS
resolvers of Cloudflare, as `dns01RecursiveNameservers` and `dns01RecursiveNameserversOnly` in the
HelmRelease set.

## Certificates

| Certificate             | Namespace      | Names                            | Issuer                   | Used by                                            |
| ----------------------- | -------------- | -------------------------------- | ------------------------ | -------------------------------------------------- |
| `wyde-network`          | `networking`   | `wyde.network`, `*.wyde.network` | `letsencrypt-production` | The Gateways `envoy-internal` and `envoy-external` |
| `wyde-network-staging`  | `networking`   | `wyde.network`, `*.wyde.network` | `letsencrypt-staging`    | No Gateway                                         |
| `pve-ipmi-wyde-network` | `cert-manager` | `pve-ipmi.wyde.network`          | `letsencrypt-production` | A host outside the cluster                         |

The wildcard certificates live in
`kubernetes/apps/networking/envoy-gateway/config/certificate.yaml`. They use an ECDSA P-256 key,
which cert-manager replaces at every renewal. No manifest copies the certificate of
`pve-ipmi.wyde.network` to that host.

## Monitoring

The chart creates a ServiceMonitor. `app/prometheusrule.yaml` alerts in four cases: cert-manager
is absent, a certificate expires soon, a certificate is not ready or Let's Encrypt limits the
requests.

## Commands

These commands show the state of the certificates and of the requests that renew them:

```bash
kubectl get certificates -A
kubectl -n networking describe certificate wyde-network
kubectl get certificaterequests,orders,challenges -A
```

The [`cmctl`](https://cert-manager.io/docs/reference/cmctl/) CLI, which the repository does not
install, shows a certificate in more detail and renews it at once:

```bash
cmctl status certificate -n networking wyde-network
cmctl renew -n networking wyde-network
```

## References

- [cert-manager documentation](https://cert-manager.io/docs/)
- [Cloudflare DNS-01 solver](https://cert-manager.io/docs/configuration/acme/dns01/cloudflare/)
