<div align="center">

<img src="./docs/assets/img/home-ops.png" alt="Home Operations logo" width="200px" height="200px"/>

# <img src="https://fonts.gstatic.com/s/e/notoemoji/latest/1f680/512.gif" alt="🚀" width="16" height="16"> My Home Operations Repository <img src="https://fonts.gstatic.com/s/e/notoemoji/latest/1f480/512.gif" alt="💀" width="16" height="16">

... a GitOps-driven homelab managed with [Flux](https://github.com/fluxcd/flux2),
[Renovate](https://github.com/renovatebot/renovate) and
[GitHub Actions](https://github.com/features/actions)
<img src="https://fonts.gstatic.com/s/e/notoemoji/latest/1f916/512.gif" alt="🤖" width="16"
height="16">

</div>

<div align="center">

[![Talos](https://kromgo.wyde.network/badges/talos_version)](https://talos.dev)&nbsp;
[![Kubernetes](https://kromgo.wyde.network/badges/kubernetes_version)](https://kubernetes.io)&nbsp;
[![Flux](https://kromgo.wyde.network/badges/flux_version)](https://fluxcd.io)&nbsp;
[![Pull Requests](https://img.shields.io/github/issues-pr/pwyde/home-ops?label=&logo=github&style=flat-square&color=blue)](https://github.com/pwyde/home-ops/pulls)&nbsp;
[![Renovate](https://img.shields.io/github/actions/workflow/status/pwyde/home-ops/renovate.yaml?branch=main&label=&logo=renovate&logoColor=white&style=flat-square&color=blue)](https://github.com/pwyde/home-ops/actions/workflows/renovate.yaml)

</div>

<div align="center">

[![Age](https://kromgo.wyde.network/badges/cluster_birth_age)](https://github.com/home-operations/kromgo)&nbsp;
[![Uptime](https://kromgo.wyde.network/badges/cluster_uptime_age)](https://github.com/home-operations/kromgo)&nbsp;
[![Nodes](https://kromgo.wyde.network/badges/cluster_node_count)](https://github.com/home-operations/kromgo)&nbsp;
[![Pods](https://kromgo.wyde.network/badges/cluster_pod_count)](https://github.com/home-operations/kromgo)&nbsp;
[![CPU](https://kromgo.wyde.network/badges/cluster_cpu_usage)](https://github.com/home-operations/kromgo)&nbsp;
[![Memory](https://kromgo.wyde.network/badges/cluster_memory_usage)](https://github.com/home-operations/kromgo)&nbsp;
[![Alerts](https://kromgo.wyde.network/badges/cluster_alert_count)](https://github.com/home-operations/kromgo)

</div>

---

## <img src="https://fonts.gstatic.com/s/e/notoemoji/latest/270f_fe0f/512.gif" alt="✏" width="16" height="16"> Overview

This monorepo is the single source of truth for the home infrastructure and its single-node
Kubernetes cluster, which it manages as Infrastructure as Code (IaC) through GitOps.

The cluster is automated with the following tools:

- [Talos Linux](https://github.com/siderolabs/talos) — Immutable, API-driven operating system that
  runs nothing but Kubernetes.
- [Flux](https://github.com/fluxcd/flux2) — Continuous reconciliation of the cluster with this
  repository.
- [Renovate](https://github.com/renovatebot/renovate) — Automated dependency updates across the
  repository.
- [GitHub Actions](https://github.com/features/actions) — Validation of every pull request.

Every change goes through Git, and a merge to `main` deploys it, so the environment stays
reproducible.

---

## <img src="https://fonts.gstatic.com/s/e/notoemoji/latest/1f4e6/512.webp" alt="📦" width="20" height="20"> Repository Structure

```text
📁 bootstrap     # One-time bootstrap of the cluster (helmfile + kustomize)
📁 docker        # Docker Compose stacks on TrueNAS SCALE, deployed by Doco-CD
📁 docs          # Operational notes for services and external dependencies
📁 kubernetes    # Everything Flux reconciles
├─📁 apps        # Workloads, grouped by namespace
└─📁 components  # Reusable Kustomize components (alerts, kopiur, etc.)
📁 talos         # Talos machine configuration templates and node patches
```

---

## <img src="https://fonts.gstatic.com/s/e/notoemoji/latest/1f3a1/512.webp" alt="🎡" width="20" height="20"> Cluster

The cluster runs [Talos Linux](https://www.talos.dev/), an immutable Linux distribution built for
[Kubernetes](https://kubernetes.io/), on a bare-metal
[Minisforum MS-A2](https://minisforumpc.eu/products/ms-a2-mini-pc) mini PC.
[OpenEBS](https://openebs.io/) provides persistent storage, and bulk media lives on
[TrueNAS SCALE](https://www.truenas.com/truenas-scale) over NFS.

### Core Components

- [actions-runner-controller](https://github.com/actions/actions-runner-controller) — Self-hosted
  GitHub Actions runners for CI workflows.
- [cert-manager](https://github.com/cert-manager/cert-manager) — Automated TLS certificate
  management.
- [cilium](https://github.com/cilium/cilium) — Container networking powered by
  [eBPF](https://ebpf.io).
- [cloudflared](https://github.com/cloudflare/cloudflared) — Cloudflare Tunnel for public access to
  selected services.
- [envoy-gateway](https://github.com/envoyproxy/gateway) — Gateway API implementation for internal
  and external traffic.
- [external-dns](https://github.com/kubernetes-sigs/external-dns) — Automated DNS records for each
  `HTTPRoute`.
- [external-secrets](https://github.com/external-secrets/external-secrets) — Kubernetes secrets
  from 1Password through [1Password Connect](https://github.com/1Password/connect).
- [kopiur](https://github.com/home-operations/kopiur) — Backup and restore of persistent volume
  claims with [kopia](https://kopia.io/).
- [openebs](https://openebs.io/) — Local persistent storage on
  [hostpath](https://openebs.io/docs/user-guides/local-storage-user-guide/local-pv-hostpath/hostpath-overview)
  and [ZFS](https://openebs.io/docs/user-guides/local-storage-user-guide/local-pv-zfs/zfs-overview)
  volumes.
- [spegel](https://github.com/spegel-org/spegel) — Stateless cluster-local OCI registry mirror.

---

## <img src="https://fonts.gstatic.com/s/e/notoemoji/latest/1fa84/512.gif" alt="🪄" width="16" height="16"> GitOps

[Flux](https://fluxcd.io/) watches the [kubernetes](./kubernetes) directory and reconciles the
cluster with the configuration in this repository.

The Flux Operator runs the root Kustomization `flux-system`, which applies `kubernetes/apps`. Each
namespace directory there has a `kustomization.yaml` that adds shared components, such as the
namespace and its alerts, and lists the `ks.yaml` of each application. A `ks.yaml` holds the Flux
`Kustomization` of one application, which deploys its `HelmRelease` and any other manifests that
the application needs.

[Renovate](https://github.com/renovatebot/renovate) watches the repository for dependency updates
and opens a pull request for each one. After the pull request is reviewed and merged, Flux applies
the change to the cluster.

### Deployment Workflow

The diagram below shows how Flux deploys an application and orders it after its dependencies.

Most dependencies are declared between Flux `Kustomization` resources, with `dependsOn` in
`ks.yaml`. A `HelmRelease` can also depend on another `HelmRelease`, but that case is rare here.

Flux reconciles a resource only after all of its dependencies are deployed and report a healthy
state.

In the example below, `atuin` depends on `openebs`, which provides its storage class, and on
`kopiur`, which restores and backs up its data. Both set `wait: true`, so they report a healthy
state only after their workloads are ready. Flux then applies the `atuin` Kustomization from its
`ExternalArtifact`: the `HelmRelease` and, through the `kopiur/backup` component, a
`PersistentVolumeClaim` with its `Restore`, `SnapshotPolicy` and `SnapshotSchedule`. The claim
stays pending until the `Restore` fills it from the latest snapshot, or leaves it empty when none
exists, and the pod of `atuin` starts once the claim is bound.

```mermaid
flowchart TD
    classDef source fill:#6D4C41,stroke:#3E2723,stroke-width:3px,color:#fff,font-weight:bold
    classDef kustom fill:#43A047,stroke:#2E7D32,stroke-width:3px,color:#fff,font-weight:bold
    classDef helm fill:#1976D2,stroke:#0D47A1,stroke-width:3px,color:#fff,font-weight:bold
    classDef kopiur fill:#F57C00,stroke:#E65100,stroke-width:3px,color:#fff,font-weight:bold

    git["📂 GitRepository<br/>flux-system"]:::source
    gen["⚙️ ArtifactGenerator<br/>apps"]:::source
    art["📄 ExternalArtifact<br/>atuin"]:::source
    root["📦 Kustomization<br/>flux-system"]:::kustom
    openebs["📦 Kustomization<br/>openebs"]:::kustom
    kopiur["📦 Kustomization<br/>kopiur"]:::kustom
    ks["📦 Kustomization<br/>atuin"]:::kustom
    hr["🎯 HelmRelease<br/>atuin"]:::helm
    app["🚀 Deployment, Service<br/>and HTTPRoute atuin"]:::helm
    restore["♻️ Restore<br/>atuin"]:::kopiur
    pvc["💾 PersistentVolumeClaim<br/>atuin"]:::kopiur
    backup["🗓️ SnapshotPolicy and<br/>SnapshotSchedule atuin"]:::kopiur

    git -->|kubernetes/apps| root
    git -->|kubernetes/apps/default/atuin| gen
    gen -->|Generates| art
    root -->|Creates| openebs
    root -->|Creates| kopiur
    root -->|Creates| ks
    ks -.->|Depends on| openebs
    ks -.->|Depends on| kopiur
    art -->|Source of| ks
    ks -->|Creates| hr
    ks -->|Creates| restore
    ks -->|Creates| pvc
    ks -->|Creates| backup
    hr -->|Installs| app
    restore -->|Fills from the latest snapshot| pvc
    app -->|Mounts| pvc
    backup -->|Backs up daily| pvc
```

---

## <img src="https://fonts.gstatic.com/s/e/notoemoji/latest/1f30e/512.webp" alt="🌎" width="20" height="20"> Networking

Web services run behind [Envoy Gateway](https://github.com/envoyproxy/gateway), which provides two
Gateways: `envoy-internal` for services on the home network and `envoy-external` for public
services, which Cloudflare Tunnel forwards to it.

### Topology

The network runs on UniFi. The UniFi Cloud Gateway Fiber routes between the networks and the
internet, a USW Aggregation switch forms the 10G backbone, and a USW Pro 24 PoE switch connects the
access points and the other wired devices. The Kubernetes node and the NAS each connect to the
backbone over two 10G links in an LACP bond.

```mermaid
flowchart LR
    classDef edge fill:#6D4C41,stroke:#3E2723,stroke-width:3px,color:#fff,font-weight:bold
    classDef unifi fill:#1976D2,stroke:#0D47A1,stroke-width:3px,color:#fff,font-weight:bold
    classDef host fill:#43A047,stroke:#2E7D32,stroke-width:3px,color:#fff,font-weight:bold
    classDef client fill:#757575,stroke:#424242,stroke-width:3px,color:#fff,font-weight:bold

    wan["🌐 Internet"]:::edge
    ucg["🛡️ UCG Fiber"]:::unifi
    agg["🔀 USW Aggregation"]:::unifi
    nas["🗄️ NAS"]:::host
    pro["🔌 USW Pro 24 PoE"]:::unifi
    k8s["☸️ Kubernetes node"]:::host
    wired["💻 Wired clients"]:::client
    ap["📶 2x AC Pro"]:::unifi
    wifi["📱 Wi-Fi clients"]:::client

    wan --- ucg
    ucg ---|10 GbE| agg
    agg ---|2x 10 GbE LACP| nas
    agg ---|10 GbE| pro
    agg ---|2x 10 GbE LACP| k8s
    pro ---|GbE| wired
    pro ---|GbE PoE+| ap
    ap -.-|Wi-Fi| wifi

    linkStyle default stroke:#1976D2,stroke-width:2px
    linkStyle 7 stroke:#43A047,stroke-width:2px,stroke-dasharray:5 5
```

The node and the NAS are in the Server network. Cilium assigns `LoadBalancer` addresses from the
same network and announces them to the gateway with BGP and to local hosts with ARP.

| Network    | VLAN | Subnet          |
| ---------- | ---- | --------------- |
| Default    | 1    | 192.168.1.0/24  |
| Management | 10   | 192.168.10.0/24 |
| Server     | 20   | 192.168.20.0/24 |
| Home       | 30   | 192.168.30.0/24 |
| Kids       | 40   | 192.168.40.0/24 |
| Camera     | 50   | 192.168.50.0/24 |
| IoT        | 60   | 192.168.60.0/24 |
| Storage    | 100  | VLAN only       |
| Guest      | 200  | 172.16.200.0/24 |

### DNS

The cluster runs two [ExternalDNS](https://github.com/kubernetes-sigs/external-dns) instances:

- `unifi-dns` creates a private DNS record on the UniFi Cloud Gateway Fiber for every `HTTPRoute`,
  through the
  [ExternalDNS UniFi webhook](https://github.com/home-operations/external-dns-unifi-webhook/)
  provider.
- `cloudflare-dns` creates a public DNS record in Cloudflare only for the routes on
  `envoy-external`.

The Gateway that a route references therefore decides whether its name resolves only on the home
network or also on the internet.

---

## <img src="https://fonts.gstatic.com/s/e/notoemoji/latest/1f329_fe0f/512.gif" alt="🌩" width="16" height="16"> Cloud Dependencies

Most services are self-hosted, but a few critical components rely on cloud services, especially
during a bootstrap.

| Service                                   | Purpose                                                                | Cost             |
| ----------------------------------------- | ---------------------------------------------------------------------- | ---------------- |
| [1Password](https://1password.com/)       | Secret management via [External Secrets](https://external-secrets.io/) | ~€40/yr          |
| [Cloudflare](https://www.cloudflare.com/) | DNS and public access via Cloudflare Tunnel                            | Free             |
| [GitHub](https://github.com/)             | Repository hosting and CI/CD                                           | Free             |
| [Mailgun](https://mailgun.com/)           | Email delivery for applications and TrueNAS SCALE                      | Free (Flex Plan) |
| [Name.com](https://www.name.com/)         | Domain registration                                                    | ~€55/yr          |
| [Pushover](https://pushover.net/)         | Infrastructure alerts and notifications                                | $5 (one-time)    |
| [Tailscale](https://tailscale.com/)       | Private remote access                                                  | Free             |
|                                           |                                                                        | **~€8/mo**       |

---

## <img src="https://fonts.gstatic.com/s/e/notoemoji/latest/2699_fe0f/512.gif" alt="⚙" width="16" height="16"> Hardware

| Device                    | Count | OS Disk    | Data Disk                        | RAM   | OS            | Function             |
| ------------------------- | ----- | ---------- | -------------------------------- | ----- | ------------- | -------------------- |
| Minisforum MS-A2          | 1     | 1.92TB M.2 | 3.84TB U.2                       | 96GB  | Talos         | Kubernetes           |
| Inter-Tech 4U-4416        | 1     | 2x1TB M.2  | 2x1TB SSD, 4x12TB HDD, 4x8TB HDD | 256GB | TrueNAS SCALE | NFS & Backup Storage |
| PiKVM V4 Plus             | 1     | -          | -                                | -     | -             | KVM for Kubernetes   |
| UniFi Cloud Gateway Fiber | 1     | -          | -                                | -     | UniFi OS      | Firewall & Router    |
| UniFi USW Aggregation     | 1     | -          | -                                | -     | UniFi         | 10G SFP+ Switch      |
| UniFi USW Pro 24 PoE      | 1     | -          | -                                | -     | UniFi         | 1GbE PoE+ Switch     |
| UniFi AC Pro              | 2     | -          | -                                | -     | UniFi         | Wi-Fi 5 Access Point |

### Minisforum MS-A2 Build

- **CPU**: AMD Ryzen™ 9 9955HX
- **RAM**: [Crucial 96GB (2x48GB) DDR5-5600 SODIMM
  CT2K48G56C46S5](https://www.crucial.com/memory/ddr5/CT2K48G56C46S5)
- **M.2 Storage**: [Samsung PM9A3 1.92TB M.2 22110 NVMe PCIe 4.0 x4
  MZ1L21T9HCLS](https://semiconductor.samsung.com/ssd/datacenter-ssd/pm9a3/)
- **U.2 Storage**: [Samsung PM9A3 3.84TB U.2 NVMe PCIe 4.0 x4
  MZQL23T8HCLS](https://semiconductor.samsung.com/ssd/datacenter-ssd/pm9a3/)
- **Case**: [Minisforum MS-A2](https://minisforumpc.eu/products/ms-a2-mini-pc)

### Inter-Tech 4U-4416 Build

- **CPU**: AMD EPYC™ 7002 (Rome)
- **RAM**: [Samsung 256GB (8x32GB) DDR4-2666 ECC RDIMM
  M393A4K40CB2-CTD](https://semiconductor.samsung.com/dram/module/rdimm/m393a4k40cb2-ctd/)
- **Motherboard**: [Supermicro
  H12SSL-i](https://www.supermicro.com/en/products/motherboard/H12SSL-i)
- **M.2 Storage**: [Samsung 980 PRO 1TB M.2 2280 NVMe PCIe 4.0 x4
  MZ-V8P1T0BW](https://www.samsung.com/uk/memory-storage/nvme-ssd/980-pro-pcle-4-0-nvme-m-2-ssd-1tb-mz-v8p1t0bw/)
- **SSD Storage**: [WD Red SA500 NAS 1TB SATA SSD
  WDS100T1R0A](https://www.sandisk.com/products/ssd/internal-ssd/wd-red-sata-2-5-ssd?sku=WDS100T1R0A-68A4W0)
- **HDD Storage**: [WD Red Pro 12TB SATA 7200 RPM 256MB Cache
  WD120EFBX](https://www.westerndigital.com/en-ie/products/internal-drives/wd-red-pro-sata-hdd)
- **HDD Storage**: [WD Red Plus 8TB SATA 5400 RPM 256MB Cache
  WD80EFAX](https://www.westerndigital.com/en-ie/products/internal-drives/wd-red-plus-sata-3-5-hdd)
- **Storage Controller**: [ServeRAID M1215 SAS/SATA
  Controller](https://lenovopress.com/tips1174-serveraid-m1215)
- **Case**: [Inter-Tech 4U-4416](https://www.inter-tech.de/productdetails-142/4U-4416_EN.html)

---

## <img src="https://fonts.gstatic.com/s/e/notoemoji/latest/1f918/512.gif" alt="🤘" width="16" height="16"> Thanks

A special thanks to the [Home Operations](https://discord.gg/home-operations) Discord community for
their insights and inspiration. Many ideas stem from shared clusters under the
[k8s-at-home](https://github.com/topics/k8s-at-home) GitHub topic and the
[Kubesearch](https://kubesearch.dev/) tool.

---

## <img src="https://fonts.gstatic.com/s/e/notoemoji/latest/2696_fe0f/512.gif" alt="⚖" width="16" height="16"> License

See [LICENSE](./LICENSE).
