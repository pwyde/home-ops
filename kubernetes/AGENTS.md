# Kubernetes

These rules add to the root `AGENTS.md` for everything under `kubernetes/`: the applications in
`apps/` and the shared components in `components/`.

## Key Technologies

Each row names the tool for a need and what an application does to use it.

| Need        | Tool                  | Convention                                                                              |
| ----------- | --------------------- | --------------------------------------------------------------------------------------- |
| Web access  | Envoy Gateway         | A `route` to `envoy-internal`, which serves the wildcard certificate.                   |
| DNS         | external-dns          | UniFi records for every HTTPRoute, Cloudflare records only for `envoy-external`.        |
| Fixed IPs   | Cilium                | A `LoadBalancer` Service with an `lb-pool` address in `lbipam.cilium.io/ips`.           |
| Secrets     | External Secrets      | An `ExternalSecret` that reads 1Password.                                               |
| Volumes     | OpenEBS, Kopiur       | The `kopiur/backup` component, or the `pvc` component without a backup.                 |
| Bulk data   | TrueNAS NFS           | A `type: nfs` volume on `nas.wyde.network` and the `zeroscaler` component.              |
| PostgreSQL  | CloudNativePG         | The `cnpg` component, whose `<app>-postgres-app` Secret holds the connection.           |
| Redis cache | Dragonfly             | The `dragonfly` component, whose `<app>-dragonfly` Secret holds `password` and `uri`.   |
| Monitoring  | VictoriaMetrics stack | `serviceMonitor` in the HelmRelease values and a `PrometheusRule` for alerts.           |
| Dashboards  | grafana-operator      | A `GrafanaDashboard` with `allowCrossNamespaceImport: true` and the `grafana` instance. |
| Devices     | Device plugins        | `amd.com/gpu: 1` for the GPU and `squat.ai/tun: "1"` for a VPN tunnel.                  |

## Flux Entry Point

The Flux instance in `kubernetes/apps/flux-system/flux-operator/instance/` syncs `kubernetes/apps/`
through its root Kustomization, `flux-system`. A patch in its `kustomize.patches` gives every child
Kustomization `retryInterval: 2m` and every HelmRelease in it `crds: CreateReplace` and
`upgrade.cleanupOnFail`, so a change there reaches every application. The patch sets no upgrade
strategy, so the `DefaultToRetryOnFailure` feature gate of helm-controller retries a failed upgrade
every five minutes instead of rolling it back. A second patch gives the root itself
`retryInterval: 2m`, because after a node reboot it fails until the admission webhooks are up.

This patch replaces `spec.patches` in every child Kustomization, so the `ks.yaml` of an application
sets no `patches` and no `retryInterval`. A patch for the resources of an application, including
those that a component adds, belongs in its `app/kustomization.yaml`.

The root reads the `flux-system` GitRepository. Every other Flux Kustomization reads an
`ExternalArtifact`, which the `ArtifactGenerator` in
`kubernetes/apps/flux-system/artifactgenerator.yaml` builds for each directory
`kubernetes/apps/<namespace>/<app>` in the namespace of that directory. An artifact holds that
directory and `kubernetes/components`, so a Kustomization reads no other files. An artifact changes
only with these files, so a merge reconciles the applications whose directory it changes, and every
application when it changes a component.

## Layout

- A new application runs in `default` and follows a neighboring application there. A namespace of
  its own is only for an operator or cluster infrastructure, such as `cnpg-system`, `networking` or
  `kopiur-system`, or for an application that creates Jobs and Secrets, such as `kritika-system`.
  The memory and the MCP servers of AI agents run in `ai`.
  Every file in `app/` joins `app/kustomization.yaml`.
- `kubernetes/apps/<namespace>/kustomization.yaml` lists the `alerts` component, the `kopiur/secret`
  component in a namespace with backups and the `namespace` component, then each `./<app>/ks.yaml`
  in alphabetical order under the `# Flux-Kustomizations` comment.
- Flux Kustomizations and HelmReleases omit `metadata.namespace`. The namespace `kustomization.yaml`
  sets it, and `spec.targetNamespace` in `ks.yaml` sets the namespace of the workload.
- The Flux Kustomization of an application sets `interval: 1h`, `prune: true` and `wait: false`.
  `wait: true` belongs to the operators that other Kustomizations depend on.
- The `sourceRef` of an application Kustomization is `kind: ExternalArtifact` with the name of its
  directory, such as `joplin` for `joplin-database`.
- An application with a second Flux Kustomization, such as an operator and its resources, defines
  both in one `ks.yaml`. The second one has its own directory next to `app/`, such as `cluster/`,
  `config/` or `database/`, and lists in `dependsOn` the Kustomization whose CRDs it uses.

## Components

`kubernetes/components/` holds the Kustomize components. `cnpg`, `dragonfly`, `kopiur/backup`,
`pvc` and `zeroscaler` reach every application that uses them, and `kopiur/secret` every namespace
with backups.

## Dependencies

A Flux Kustomization lists in `dependsOn` what its application needs:

| Need                          | `dependsOn` entries                                                   |
| ----------------------------- | --------------------------------------------------------------------- |
| The `kopiur/backup` component | `kopiur` in `kopiur-system` and `openebs` in `openebs-system`         |
| The `cnpg` component          | `cloudnative-pg-catalog` and `cloudnative-pg-plugin` in `cnpg-system` |
| The `dragonfly` component     | `dragonfly-operator` in `dragonfly-system`                            |

A `healthCheckExprs` entry takes effect only for the objects in `healthChecks`, or for every object
with `wait: true`, as for the ClusterIssuers in `kubernetes/apps/cert-manager/cert-manager/ks.yaml`.
An application with the `dragonfly` component lists its `<app>-dragonfly` instance in
`healthChecks` with the expression in `kubernetes/apps/default/immich/ks.yaml`, because Dragonfly
reports its readiness in `status.phase`. The Kustomization with the `cnpg` component lists its
`<app>-postgres` cluster with the expression in `kubernetes/apps/default/joplin/ks.yaml`, because
kstatus does not read the `Ready` condition of a `Cluster`.

## Persistent Data

- Persistent data uses the `kopiur/backup` component, as in
  `kubernetes/apps/default/karakeep/ks.yaml`. `docs/kopiur.md` describes the design, the
  backups and the restores.
- The component names the PVC, the `Restore`, the `SnapshotPolicy` and the `SnapshotSchedule` after
  `APP`. In `ks.yaml`, `APP: *app` refers to `metadata.name: &app <app>`, and the HelmRelease mounts
  the claim with `existingClaim: "{{ .Release.Name }}"`.
- `docs/kopiur.md` lists the other variables and their defaults. An application whose data is not
  owned by UID and GID 1000 sets `KOPIUR_PUID` and `KOPIUR_PGID` to its owner.
- The movers read the credentials from the namespace of the application. A namespace with backups
  therefore lists the `kopiur/secret` component and appears in `allowedNamespaces` of the
  `ClusterRepository` in `kubernetes/apps/kopiur-system/kopiur/repository/`.
- A PVC without a backup uses the `pvc` component.
- Kopiur reads each backup from a VolumeSnapshot. The snapshot-controller in `kube-system` installs
  the VolumeSnapshot CRDs from the `crds/` directory of its chart, which Helm never deletes.

## HelmReleases

- Applications use the bjw-s `app-template` chart, except `forgejo`, `kritika`, `memini`,
  `nextcloud` and `recyclarr`, which use their official charts. Operators and cluster infrastructure
  use their upstream charts.
- A HelmRelease defines its chart source with `chart.kind: OCIRepository`, and `chart.spec.ref.tag`
  pins the chart. Container images use `tag@sha256:<digest>`, unless the chart pins the image of
  its own release, as for `memini`. The image of `forgejo` uses only a tag, because its chart
  appends a suffix that breaks a tag with a digest.
- A controller that reads a Secret or ConfigMap carries `reloader.stakater.com/auto: "true"`, so
  that it restarts when they change.
- Probes follow `kubernetes/apps/default/sonarr/app/helmrelease.yaml`. Liveness uses the default
  TCP check with `periodSeconds: 30`, `timeoutSeconds: 5` and `failureThreshold: 5`, so that a
  slow response does not restart the pod. Readiness uses a custom `httpGet` on the health path of
  the application with `timeoutSeconds: 5` and `failureThreshold: 5`, or the default TCP check
  with these values when the application has no health path. Startup uses the default check with
  `failureThreshold: 30`.
- The default probes check the primary port of the primary Service, which is the first port by
  name unless a port sets `primary: true`. Another container in the same pod defines custom probes
  on its own port, as `chrome` and `meilisearch` in
  `kubernetes/apps/default/karakeep/app/helmrelease.yaml`.
- A web interface gets a `route` in the HelmRelease values, with the hostname
  `"{{ .Release.Name }}.wyde.network"` and the parent `envoy-internal` in the `networking`
  namespace.
- gatus-sidecar monitors every HTTPRoute. On a route, a `gatus.home-operations.com/endpoint`
  annotation changes the check and `gatus.home-operations.com/enabled: "false"` turns it off. A
  Service is monitored only with `gatus.home-operations.com/enabled: "true"`.

## Secrets and Databases

- An application's `ExternalSecret` in `externalsecret.yaml` has the target name `<app>-secret`,
  unless a chart or another resource expects a fixed name. It extracts the 1Password item named
  after the application, plus shared items such as `cloudflare` or `pushover`, and builds the
  environment variables in `target.template.data`.
- The owner creates 1Password items and fields. The completion report names each field that a
  change requires.
- An application that supports SQLite keeps its database on its `kopiur/backup` volume, as the
  Servarr apps, Bazarr and Atuin do. PostgreSQL serves the applications that require it.
- An application that needs PostgreSQL gets its own cluster, `<app>-postgres`, from the `cnpg`
  component, as in `kubernetes/apps/default/joplin/ks.yaml`. A second Flux Kustomization,
  `<app>-database`, applies the component to a `database/` directory, and the application
  Kustomization depends on it. `docs/cnpg.md` describes the variables, the
  bootstrap and the backups.
- An extension that only a superuser can create, such as VectorChord, goes into a `Database`
  resource in `database/database.yaml`, which the `<app>-database` Kustomization also checks, as in
  `kubernetes/apps/default/immich/`. VectorChord also needs the `cnpg/vchord` component. A patch for
  the cluster of one application, such as the parameters of `immich`, belongs in
  `database/kustomization.yaml`.
- The application reads its connection, such as `host`, `dbname`, `username` and `password` or
  `uri`, from the `<app>-postgres-app` Secret, which CloudNativePG creates for the database owner.
  Each application migrates its own schema; the repository contains no migrations.
- A new cluster starts with the `cnpg/initdb` component. It is removed after the first base backup,
  which the `PostgresInitdbBootstrap` alert reports, so that a rebuilt cluster restores from its
  backup.

## Data Risks

- CloudNativePG `Cluster`, `ObjectStore` and `ScheduledBackup` resources, the `postgres-backup`
  dumps, the `kopiur` components, the Kopiur `ClusterRepository`, the snapshot-controller, the
  OpenEBS `VolumeSnapshotClass`, PVC sizes and storage classes, and the `prune` and `deletionPolicy`
  settings.
- The Flux instance and the `ArtifactGenerator` in `kubernetes/apps/flux-system/`, because every
  Flux Kustomization and HelmRelease depends on them.
- The `alerts` and `namespace` components, because every namespace includes them.
- The rename, move or removal of an application, because Flux prunes its old resources and Kopiur
  finds snapshots by namespace and application name, so a renamed or moved volume restores empty.
- A version change in `kubernetes/apps/tuppr-system/tuppr/upgrades/`, which upgrades the node after
  the merge.

## Validation

`FLATE_PATH` in `.mise/config.toml` points `flate` at `kubernetes/apps`, as the root `AGENTS.md`
does with `-p`. A render from the repository root fails, because `bootstrap/kustomize/apps` declares
the same namespaces. `flate` warns about conflicting producers for every object, because the entry
path and the root Kustomization both produce it; the warnings are expected.

Render a single Flux Kustomization offline, or the output of the HelmReleases in a namespace, with a
directory name under `kubernetes/apps/` as `<namespace>`. `flate build hr` finds no HelmRelease
behind an `ExternalArtifact` (home-operations/flate#1771), so `build all` with filters renders the
chart output, such as `--only-kinds Deployment,HTTPRoute`:

```bash
flate build ks --namespace <namespace> --output yaml <kustomization>
flate build all --namespace <namespace> --only-kinds <kinds> --output yaml
```

`flate diff` renders only the changed Kustomizations. When a change touches the source or
`dependsOn` of a Kustomization or the chart source of a HelmRelease, it can report whole objects as
added or removed that do not change. A full render of both revisions, each in its own clone, shows
the real change. The commands run from the repository root, because mise does not run tools inside
an untrusted clone:

```bash
flate build all -p <base-clone>/kubernetes/apps --output yaml > base.yaml
flate build all -p <head-clone>/kubernetes/apps --output yaml > head.yaml
diff base.yaml head.yaml
```
