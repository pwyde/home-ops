# Talos Linux

These rules add to the root `AGENTS.md` for everything under `talos/`.

## Templates

| File                          | Content                                                             |
| ----------------------------- | ------------------------------------------------------------------- |
| `cluster.yaml.j2`             | Configuration that every node shares                                |
| `controlplane.yaml.j2`        | Configuration of the control plane, with etcd and the API server    |
| `networking.yaml.j2`          | Bond and DHCP configuration, also embedded in the schematic         |
| `nodes/<role>/<node>.yaml.j2` | Node patch with the install disk, the ZFS key and the volumes       |
| `schematic.yaml.j2`           | Image Factory schematic with kernel arguments and system extensions |

The certificates, keys and tokens of the cluster come from the secrets bundle of
`talosctl gen secrets`, which the 1Password document `talos` holds. `cluster.yaml.j2` and the file
of the role read it as template data, and only the ZFS key in the node file is an `op://`
reference. `mise run //talos:render-config <node>` patches `cluster.yaml.j2` with
`networking.yaml.j2`, the node file and the file of the role that the directory of the node names.

The node file writes the ZFS key with the deprecated `machine.files` to `/var/etc/zfs/zfs.key`,
because the service of the ZFS extension mounts `/var` but not `/etc` and loads the key at boot.

`mise run //bootstrap:gen-secrets` replaces the bundle, after which a running cluster no longer
accepts the rendered configuration. `talosconfig` and the `*.iso` images in `talos/` are local
outputs of `mise run //talos:gen-talosconfig` and `mise run //talos:download-image`. Git ignores
them, and agents never edit or delete them.

## How Changes Reach the Node

- Flux does not apply `talos/`. A template change reaches the node only through
  `mise run //talos:apply-node <node>`, which reboots the node when the change requires it.
- A change to `schematic.yaml.j2` or `networking.yaml.j2` changes the schematic ID and with it
  the installer image in `UnattendedInstallConfig`. The node boots the new image only after
  `mise run //talos:upgrade-node <node>`, because tuppr compares only the Talos version and does not
  upgrade while the running schematic differs from the configured one.
- Talos and Kubernetes upgrades go through tuppr, which first checks the health of the
  CloudNativePG and Dragonfly clusters and waits for running Kopiur snapshots and restores.
  `mise run //talos:upgrade-node` and `mise run //talos:upgrade-k8s` skip those checks.

## Data Risks

- `mise run //talos:reset-node` wipes `STATE`, `EPHEMERAL`, `local-hostpath` and `openebs-zpool`,
  which destroys every volume on the node.
- `mise run //bootstrap:zfs-destroy <node>` drains the node and destroys the ZFS pool with every
  volume in it.
- A change to a disk selector or to a `VolumeConfig`, `UserVolumeConfig` or `RawVolumeConfig`
  requires confirmation, because these volumes hold the node data and the ZFS pool.
- A change to `cluster.yaml.j2` requires confirmation, because it sets the Talos version, the
  installer image and the kubelet of every node.

## Validation

`mise run //talos:validate` renders the configuration of every node with a generated secrets bundle
and checks it with `talosctl validate`, so it reads no secret and runs after every template change.
Every warning fails the check except the deprecation of `machine.files`. The `Talos` job of CI runs
the same check on every pull request.
