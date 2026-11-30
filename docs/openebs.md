# OpenEBS

OpenEBS ZFS LocalPV provides the persistent volumes of the cluster as datasets in the ZFS pool
`zfspv-pool` on the node `k8s-1`. This document describes how VolSync restores depend on ZFS clones
and how to repair volumes and snapshots that OpenEBS cannot delete.

## Volumes That VolSync Restores

The `volsync` component creates the PVC of an application with a `dataSourceRef` to its
`ReplicationDestination`. A restore runs in three steps:

1. VolSync restores the backup into a temporary volume and takes a VolumeSnapshot of it. The
   `ReplicationDestination` keeps that VolumeSnapshot as its `latestImage`.
2. OpenEBS creates the PVC of the application as a ZFS clone of the snapshot.
3. VolSync deletes the temporary PVC. OpenEBS keeps its dataset, without a PV, as long as the
   snapshot exists.

The volume of the application therefore depends on the restore snapshot. When an application is
removed, Flux deletes the clone, the snapshot and the temporary volume together, and OpenEBS retries
the deletion of the snapshot until the clone is gone. When only the VolumeSnapshots are deleted and
the application keeps running, the deletion cannot finish.

## Stuck Volumes and Snapshots

### Symptoms

- `ZFSVolume` and `ZFSSnapshot` objects in `openebs-system` keep a `deletionTimestamp`.
- OpenEBS repeats the events `DestroyFailed` and `SnapshotDestroyFailed` with the message
  `filesystem has dependent clones` or `snapshot has dependent clones`.

The second command lists the stuck volumes. The events stay visible for about an hour after the last
attempt, so they can still appear after a repair.

```bash
kubectl -n openebs-system get events --field-selector reason=DestroyFailed
kubectl -n openebs-system get zfsvolumes.zfs.openebs.io \
  -o jsonpath='{range .items[?(@.metadata.deletionTimestamp)]}{.metadata.name}{"\n"}{end}'
```

### Repair

`zfs promote` reverses the dependency: the live clone takes over the snapshot, and the old volume
becomes a clone of it. OpenEBS can then delete the old volume. It treats the snapshot under its old
name as deleted, so the moved snapshot stays under the live volume until it is deleted by hand.

A promote charges the moved snapshot to the quota of the live volume, which OpenEBS sets to the size
of the PVC. The repair therefore lifts the quota and restores the exact value afterward. OpenEBS
sets the quota only when it creates or resizes a volume.

The repair changes only ZFS metadata and the moved snapshot, so the applications keep running. It
runs outside 02:45-03:45 UTC, because VolSync takes its backup snapshots at 03:00 UTC. The steps run
in bash, once for each stuck volume `pvc-<old>`:

1. Define a function that runs `zfs` in the OpenEBS node plugin.

   ```bash
   pod="$(kubectl -n openebs-system get pods -o name | grep zfs-localpv-node)"
   zfs() { kubectl -n openebs-system exec "${pod#pod/}" -c openebs-zfs-plugin -- zfs "$@"; }
   ```

2. Find the live clone, whose origin is the stuck snapshot, and read the name of that snapshot.

   ```bash
   old="pvc-<old>"
   zfs list -H -o name,origin -r zfspv-pool | grep "${old}@"
   clone="zfspv-pool/pvc-<live>"
   snap="$(zfs get -H -o value origin "${clone}")"
   snap="${snap#*@}"
   ```

3. Lift the quota and promote the clone.

   ```bash
   quota="$(zfs get -H -p -o value quota "${clone}")"
   zfs set quota=none "${clone}"
   zfs promote "${clone}"
   ```

4. Wait until OpenEBS has deleted the old volume and its snapshot. Both commands report `NotFound`
   after about 30 seconds.

   ```bash
   kubectl -n openebs-system get zfsvolumes.zfs.openebs.io "${old}"
   kubectl -n openebs-system get zfssnapshots.zfs.openebs.io "${snap}"
   ```

5. Delete the moved snapshot after a dry run, which lists only that snapshot and the space that it
   frees.

   ```bash
   zfs destroy -nv "${clone}@${snap}"
   zfs destroy "${clone}@${snap}"
   ```

6. Restore the quota and confirm that the volume has no origin and its original quota.

   ```bash
   zfs set "quota=${quota}" "${clone}"
   zfs get -H -p -o value origin,quota "${clone}"
   ```

## History

On 2026-07-19 the migration of the snapshot-controller, commit `6937c8ff`, which was reverted six
minutes later, deleted all VolumeSnapshots. The volumes of 16 applications, restored on 2026-07-18,
were clones of those snapshots, so 16 old volumes and snapshots stayed in deletion until 2026-11-30.
The removal of Jellyseerr freed one pair, and the repair above freed the other 15, about 3.2 GB of
the 33 GB that the pool used. Since then, `kubernetes/AGENTS.md` requires confirmation for changes
to the snapshot-controller and the `VolumeSnapshotClass`.
