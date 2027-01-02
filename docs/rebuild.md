# Cluster Rebuild

A rebuild tears down `k8s-1` and bootstraps the cluster again from Git, 1Password and the backups.
Every application stops from the teardown until Flux, Kopiur and CloudNativePG have restored it.

## Reset or Complete Wipe

| Teardown      | Command                                                            | Talos on the disk | Boot from |
| ------------- | ------------------------------------------------------------------ | ----------------- | --------- |
| Reset         | `mise run //talos:reset-node k8s-1`                                | Kept              | Disk      |
| Complete wipe | `talosctl reset` with `--wipe-mode all` and `--user-disks-to-wipe` | Removed           | ISO       |

- The reset wipes the volumes `STATE`, `EPHEMERAL`, `local-hostpath` and `openebs-zpool` and keeps
  the installed Talos image with its schematic. It covers most rebuilds.
- The complete wipe erases the system disk and the disk of the ZFS pool, so Talos installs again
  from the ISO. It suits a changed disk layout.
- A node that no longer boots cannot run either command. The boot menu of the ISO has the entry
  **Reset system disk** for it, which erases the system disk, keeps the disk of the ZFS pool and
  reboots. The rebuild then continues under [Boot](#boot) as after a complete wipe.

## Preparation

The cluster still runs during these steps.

1. Merge no pull request until the rebuild ends. kritika runs in the cluster, so `Kritika / Review`
   stays pending while the cluster is down.
2. Update the local copy to the current `main`. The bootstrap renders the Talos configuration and
   installs the first applications from the working tree, while Flux then deploys `main` from
   GitHub. The last command prints nothing when the working tree has no uncommitted changes:

   ```bash
   git switch main
   git pull
   git status --short
   ```

3. Check the configuration. Both commands must finish without an error, and the second prints
   secrets, so its output is discarded:

   ```bash
   mise run //talos:validate
   mise run //talos:render-config k8s-1 >/dev/null && echo "render OK"
   ```

4. Download the ISO for a complete wipe, with the Talos version from `talos/cluster.yaml.j2`. It
   lands in `talos/`:

   ```bash
   mise run //talos:download-image <version>
   ```

5. Take fresh backups. Every new Kopiur snapshot must show `Succeeded`, and every PostgreSQL
   cluster `condition met`:

   ```bash
   mise run //kubernetes:snapshot
   kubectl get snapshots.kopiur.home-operations.com -A --sort-by=.metadata.creationTimestamp
   kubectl wait clusters.postgresql.cnpg.io -A --all --for=condition=ContinuousArchiving
   ```

   [kopiur.md](kopiur.md) and [cnpg.md](cnpg.md) describe the backups.

## Teardown

There is no way back after the first step.

1. Drain the node and destroy the ZFS pool. Every application stops:

   ```bash
   mise run //bootstrap:zfs-destroy k8s-1
   ```

2. Reset or wipe the node with one of the two commands below. It powers off afterward.
   - **Reset:**

     ```bash
     mise run //talos:reset-node k8s-1
     ```

   - **Complete wipe:** find the disk of the ZFS pool, which `parentLocation` names, such as
     `/dev/nvme0n1`, and pass it as a user disk. Talos refuses the system disk there, and
     `--wipe-mode all` without partition labels wipes the system disk as a whole:

     ```bash
     talosctl -n k8s-1 get volumestatus r-openebs-zpool -o yaml | grep parentLocation
     talosctl -n k8s-1 reset --graceful=false --wipe-mode all --user-disks-to-wipe <disk>
     ```

## New Secrets

This part is optional. It replaces the certificates and keys of the cluster, which a reset or a
complete wipe allows, because no running node uses them afterward.

1. To keep the old bundle, rename the 1Password document `talos` in the vault `Kubernetes` to
   `talos-old`. The vault must also hold the item `zfs` with the key of the pool.
2. Create the bundle and the matching `talos/talosconfig`, and answer `yes` at both prompts:

   ```bash
   mise run //bootstrap:gen-secrets
   mise run //talos:gen-talosconfig
   ```

3. Delete `talos-old` after a few days without problems.

## Boot

- **After a reset**, boot `k8s-1` from its disk, with the boot menu entry `Talos (<version>)`. An
  ISO boot halts before it loads any configuration while Talos is on the disk, so the node gets no
  address.
- **After a complete wipe**, attach the ISO from the preparation through the KVM and boot from it.
  After the bootstrap applies the configuration, Talos installs itself on the disk and reboots. If
  the node boots the ISO again, it halts for the same reason: detach the ISO and boot from the disk.

In both cases the node starts in maintenance mode with its address from the early configuration
in the schematic. This command must list both disks:

```bash
talosctl -n k8s-1 get disks --insecure
```

## Bootstrap

1. Run the bootstrap. It applies the configuration, bootstraps Kubernetes, creates the ZFS pool and
   installs Cilium, the base applications and Flux:

   ```bash
   mise run //bootstrap:cluster
   ```

   If a command of the next step fails on a DNS lookup of a `wyde.network` name, the workstation
   still caches a failed answer from the teardown. Flush the cache and run the command again:

   ```bash
   resolvectl flush-caches
   ```

2. Wait until Flux, the Kopiur restores and the PostgreSQL clusters are ready:

   ```bash
   flux get ks -A
   kubectl get restores.kopiur.home-operations.com -A
   kubectl get clusters.postgresql.cnpg.io -A
   ```

## Schematic

The node must run the schematic that `talos/schematic.yaml.j2` defines, or the next tuppr upgrade
fails. A reset keeps the schematic of the last install, so it differs when `schematic.yaml.j2` or
`networking.yaml.j2` changed since then. A complete wipe installs the current schematic.

1. Compare the ID that the repository defines with the `schematic` line on the node:

   ```bash
   mise run //talos:schematic-id
   talosctl -n k8s-1 get extensions
   ```

2. Only if the IDs differ, install the image of the configuration. The node reboots once:

   ```bash
   mise run //talos:upgrade-node k8s-1
   ```

   The task skips the drain, because the PodDisruptionBudgets of the PostgreSQL primaries block it
   on a single node. If `kubectl get node k8s-1` still shows `SchedulingDisabled` afterward, run
   `kubectl uncordon k8s-1`.

## Checks

1. The node is `Ready` and schedulable, and no pod is pending or failing:

   ```bash
   kubectl get node k8s-1
   kubectl get pods -A --field-selector=status.phase!=Running,status.phase!=Succeeded
   ```

2. Every ZFS volume is `Ready`:

   ```bash
   kubectl get zfsvolumes.zfs.openebs.io -A \
       -o custom-columns='NAME:.metadata.name,STATE:.status.state'
   ```

3. The pool and every dataset in it are encrypted, and the key is loaded. The first command shows
   `aes-256-gcm`, `hex`, `file:///var/etc/zfs/zfs.key` and `available`, the second shows
   `zfspv-pool` as the encryption root of every volume, and the third lists each dataset without
   encryption:

   ```bash
   mise run //bootstrap:node-exec k8s-1 \
       'exec chroot /host zfs get encryption,keyformat,keylocation,keystatus zfspv-pool'
   mise run //bootstrap:node-exec k8s-1 \
       'exec chroot /host zfs list -r -o name,encryption,encryptionroot,keystatus zfspv-pool'
   mise run //bootstrap:node-exec k8s-1 \
       'chroot /host zfs list -H -r -o encryption,name zfspv-pool | grep "^off" ||
       echo "Every dataset is encrypted"'
   ```

4. A reboot test proves that the pool unlocks without help. The ZFS service loads the key only when
   it imports the pool at boot, and the pool of a rebuild did not exist yet at the first boot, so
   the log shows `1 / 1 keys successfully loaded` only after this reboot:

   ```bash
   mise run //talos:reboot-node k8s-1
   talosctl -n k8s-1 logs ext-zfs-service | grep keys
   ```

   If the volumes stay locked after the reboot, this loads the key by hand until the cause is fixed:

   ```bash
   mise run //bootstrap:node-exec k8s-1 'exec chroot /host zfs load-key -a'
   ```
