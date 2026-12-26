# Upgrades

Renovate opens a pull request for each update, and a merge to `main` deploys it:

| What                     | Deployed by | When                                                                                           |
| ------------------------ | ----------- | ---------------------------------------------------------------------------------------------- |
| Charts and images        | Flux        | At the GitHub webhook after the merge, at least hourly.                                        |
| Docker stacks on TrueNAS | Doco-CD     | At the GitHub webhook after the merge, at least hourly, without a check or a render before it. |
| Talos and Kubernetes     | tuppr       | After the merge, once the health checks pass.                                                  |

The cluster has a single node, `k8s-1`, so an update that restarts a shared component interrupts
every application that uses it.

## Renovate

Renovate runs hourly through the workflow in [github.md](github.md). `.renovaterc.json5` extends the
presets of home-operations and the local presets in `.renovate/`, which Renovate loads from `main`
on GitHub, so a change to them takes effect only after the merge. Renovate updates image tags and
digests, chart tags, action SHAs and every value under a `# renovate:` comment.

### Groups

| Group                       | Content                                                                                                                 |
| --------------------------- | ----------------------------------------------------------------------------------------------------------------------- |
| `actions-runner-controller` | The runner controller and runner scale set charts.                                                                      |
| `flux-operator`             | The Flux Operator and Flux instance charts.                                                                             |
| `github-actions`            | The minor, patch and digest updates of the GitHub Actions, on Monday mornings, at least three days after their release. |
| `kubernetes`                | The kubelet and the control plane images.                                                                               |

### Merges Without Review

Three kinds of updates merge without review:

- digest updates of the images from `ghcr.io/home-operations/`, after their checks pass;
- minor and patch updates of SearXNG on Monday mornings, after their checks pass;
- updates of the Grafana dashboards from Grafana.com, which Renovate commits to `main` directly.

Every other update waits for the owner. A rule that merges more updates without review requires
confirmation, as the root `AGENTS.md` states.

### Version Limits

`.renovate/overrides.json5` keeps each PostgreSQL image on its major version and
`postgres-backup-local` on 18, caps Meilisearch at the minor version that Karakeep tests and offers
only stable RustFS releases.

### Review

- The `type/*` label of a pull request names the update type. A title with `!` marks a major update
  or a minor update of a 0.x version.
- CI renders the Flux tree with `flate test`, validates the Talos configuration and pulls the new
  images onto the node before the merge, and the `Build Success` and `Pull Request Title` checks
  must pass. kritika reviews each pull request and reports `Kritika / Review`, which must pass as
  well. A pull request without that check waits for a review that the [ruleset](github.md#ruleset)
  describes how to request.
- The `renovate-review` skill in `.claude/skills/` reviews pull requests with Claude Code and
  orders the merges.

Updates that restart nothing merge first, then those that restart single applications. Operators
with `wait: true`, Flux, PostgreSQL, storage, networking and the node merge last and one at a time.
Before the next merge, these commands show that Flux is healthy:

```bash
flux get ks -A --status-selector ready=false
flux get hr -A --status-selector ready=false
```

## Talos and Kubernetes

tuppr in `kubernetes/apps/tuppr-system/tuppr/` upgrades the node. The `TalosUpgrade` `talos` and
the `KubernetesUpgrade` `kubernetes` in `upgrades/` hold the target versions, and Renovate updates
them. The same versions appear in other files, which a pull request changes together:

| Version    | Files                                                                                                                                                                 |
| ---------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Talos      | `talos/cluster.yaml.j2`, `.github/workflows/ci.yaml`, `kubernetes/apps/tuppr-system/tuppr/upgrades/talos.yaml`, `kubernetes/apps/openebs-system/zfs-scrubber/ks.yaml` |
| Kubernetes | `talos/cluster.yaml.j2`, `talos/controlplane.yaml.j2`, `kubernetes/apps/tuppr-system/tuppr/upgrades/kubernetes.yaml`                                                  |

### Before the Merge

- The support matrix of the Talos minor version, in
  `public/talos/v<minor>/getting-started/support-matrix.mdx` of `siderolabs/docs`, lists the
  Kubernetes versions that it supports. A Kubernetes update that the running Talos version does not
  support waits for the Talos update.
- The Talos release must ship every extension in `talos/schematic.yaml.j2`. This command lists the
  extensions of a release:

  ```bash
  curl -fsS https://factory.talos.dev/version/<tag>/extensions/official | jq -r '.[].name'
  ```

### After the Merge

tuppr first checks that every CloudNativePG cluster is healthy, every Dragonfly instance is ready
and no Kopiur snapshot or restore is running.

- **Talos:** tuppr installs the new image and power-cycles the node, which restarts every workload.
  tuppr compares only the Talos version and does not upgrade while the running schematic differs
  from the one in the applied machine configuration. A change to `talos/schematic.yaml.j2`
  therefore takes effect through `mise run //talos:upgrade-node` right after
  `mise run //talos:apply-node`.
- **Kubernetes:** tuppr replaces the control plane components and the kubelet, and the API server is
  briefly unavailable.

After a reboot, Flux reports failures until the admission webhooks run again. It retries every two
minutes. These commands show the result of the upgrade and the health of the cluster:

```bash
kubectl get talosupgrades,kubernetesupgrades
kubectl get nodes -o wide
flux get ks -A --status-selector ready=false
flux get hr -A --status-selector ready=false
kubectl get clusters.postgresql.cnpg.io -A
```

`mise run //talos:upgrade-node <node>` and `mise run //talos:upgrade-k8s <version>` upgrade by
hand, but they skip the health checks of tuppr. `upgrade-node` also skips the drain, which the
PodDisruptionBudgets of the PostgreSQL primaries block on a single node.

A rebuild of the node, after a reset or a complete wipe of its disks, follows
[Cluster Rebuild](rebuild.md).

## PostgreSQL

A minor or digest update of `ghcr.io/cloudnative-pg/postgresql` changes the image in the
`ClusterImageCatalog` and restarts every cluster of that major version with a switchover, as
[cnpg.md](cnpg.md) describes. A new major version is a one-way data upgrade that the owner decides
for each application. The catalog lists the new major version with pgvector and VectorChord images
for it, and the application raises `CNPG_MAJOR`:

- An existing cluster then upgrades in place, which CloudNativePG runs offline with `pg_upgrade`.
  The extensions of both images must support the upgrade.
- A cluster whose data the application can rebuild can start empty instead. Its Flux Kustomization
  is suspended before the merge, so that Flux does not start the upgrade in place. The `Cluster` and
  its `ScheduledBackup` are deleted, and the Kustomization resumes with `cnpg/initdb`. The new
  `ScheduledBackup` takes a base backup at once, because the old one keeps its status and would wait
  for its next schedule. After that backup, `cnpg/initdb` goes, as [cnpg.md](cnpg.md) describes. The
  new cluster creates its `<app>-postgres-app` Secret anew, and Reloader, which runs here without
  `reloadOnCreate`, restarts an application only when a Secret changes, not when it is created. Once
  the new `Cluster` is ready and the Secret exists, the application therefore restarts by hand with
  `kubectl -n <namespace> rollout restart deployment/<app>`, such as
  `kubectl -n kritika-system rollout restart deployment/kritika`, so that it reads the new password
  and creates its schema.

A change of the VectorChord image in the catalog restarts the clusters of that major version with a
switchover as well. When the new image keeps its files in other folders than the old one, the former
primary can stay in `CrashLoopBackOff` with `could not access file "vchord"`, because it reads the
new configuration but still mounts the old image. The operator then waits and does not replace that
pod. After `kubectl get clusters.postgresql.cnpg.io -A` shows the new primary as healthy, the owner
deletes the pod, and the operator recreates it on its volume with the new image.

Each major version archives to its own backup folder. The `postgres-backup-local` image follows the
newest major version in `default`, because `pg_dump` does not dump a newer server.

## Field Managers of the Bootstrap

The bootstrap installs Cilium, CoreDNS, cert-manager, External Secrets, 1Password Connect and the
Flux Operator with helmfile, whose field manager `helm` keeps its fields after Flux adopts the
releases. A Flux upgrade that removes such a field then fails with an error such as
`Required value`, and Flux retries it every five minutes. The last stage of
`mise run //bootstrap:cluster`, which also runs alone as `mise run //bootstrap:field-managers`,
removes the field manager `helm` from every object that Flux also manages, apart from Secrets, and
lists each object that it skips. After that, a failed upgrade resumes with
`flux reconcile helmrelease <name> -n <namespace> --reset`.
