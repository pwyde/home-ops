# Kopiur

[Kopiur](https://github.com/home-operations/kopiur) backs up the persistent volumes of the
applications as snapshots in a kopia repository and restores a volume when its PVC is created. It
replaced VolSync in a migration that ended on 2026-12-01. This document describes the design, the
manual snapshots and restores, and the migration.

## Design

| Part        | Where                                             | What it does                                                                                                                     |
| ----------- | ------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------- |
| Operator    | `kubernetes/apps/kopiur-system/kopiur/app`        | The controller and the admission webhook from the published chart.                                                               |
| Console     | `kubernetes/apps/kopiur-system/kopiur/app`        | The web console at `kopiur.wyde.network` on `envoy-internal`.                                                                    |
| Repository  | `kubernetes/apps/kopiur-system/kopiur/repository` | The `ClusterRepository` `nas`, one kopia repository for every app.                                                               |
| Credentials | `kubernetes/components/kopiur/secret`             | The Secret `kopiur-secret` from the 1Password item `kopiur`.                                                                     |
| Backup      | `kubernetes/components/kopiur/backup`             | The PVC of the app, the `Restore` that fills it when it is new, and the `SnapshotPolicy` and `SnapshotSchedule` that back it up. |

The repository lives in the bucket `kopiur` on `s3.wyde.network`, which the RustFS stack in
`docker/truenas/03-rustfs` serves, as [rustfs.md](rustfs.md) describes. Kopia encrypts it with
`KOPIA_PASSWORD`, so the backups cannot be read without that password.

The movers, the Jobs that run kopia, run in the namespace of the application and read
`kopiur-secret` from that namespace. Each namespace that backs up an application therefore lists the
`kopiur/secret` component in its `kustomization.yaml` and appears in `allowedNamespaces` of the
`ClusterRepository`. So does `kopiur-system`, because the operator creates the `Maintenance` of the
repository there, which compacts it and deletes the data of expired snapshots. Kopiur offers two
alternatives, which this repository does not use:

- Credential projection copies the Secret into a namespace for each run, but it lets the operator
  create, change and delete Secrets in every namespace.
- Central execution runs the movers in `kopiur-system`, but it needs the alpha feature gate
  `CrossNamespaceVolumeDataSource` in the Talos configuration.

The `kopiur/backup` component takes these variables from `postBuild.substitute` in `ks.yaml`:

| Variable               | Default                | Meaning                                          |
| ---------------------- | ---------------------- | ------------------------------------------------ |
| `APP`                  | none                   | The name of the PVC, the policy and the restore. |
| `KOPIUR_CAPACITY`      | `1Gi`                  | The size of the PVC.                             |
| `KOPIUR_ACCESSMODES`   | `ReadWriteOnce`        | The access mode of the PVC.                      |
| `KOPIUR_STORAGECLASS`  | `openebs-zfspv`        | The storage class of the PVC.                    |
| `KOPIUR_SNAPSHOTCLASS` | `openebs-zfs-snapshot` | The class of the snapshot that a backup reads.   |
| `KOPIUR_PUID`          | `1000`                 | The user that owns the data.                     |
| `KOPIUR_PGID`          | `1000`                 | The group that owns the data.                    |

Each application takes a snapshot every night at a fixed minute between 02:00 and 03:00 in
Europe/Stockholm. The repository keeps seven daily snapshots per application, verifies them quickly
once a week and runs at most two movers at a time on the single node.

A new PVC with a `dataSourceRef` to its `Restore` receives the latest snapshot, or an empty volume
when the repository holds none. Kopiur restores into a new volume and hands it to the PVC, so the
volume is no ZFS clone of a snapshot.

The console has no login, because `envoy-internal` has none. Every visitor uses the identity
`kopiur-ui-anonymous` with the role `kopiur-ui-user`. That role reads every Kopiur object and
patches policies and repositories. It also takes, deletes and restores snapshots, and deleting a
snapshot deletes its data. The owner accepted on 2026-12-01 that anyone on the LAN has this access.
The file browser stays off, because its role grants the repository credentials of a namespace.

## Snapshots and Restores

`just kube snapshot` takes a manual snapshot of every application, `just kube snapshot <ns>` of each
application in a namespace and `just kube snapshot <ns> <app>` of one application. Because
`keepDaily` keeps one snapshot per day, a manual snapshot replaces the scheduled snapshot of the
same day. Deleting a `Snapshot` deletes its data, so a manual snapshot stays until the retention
removes it.

`just kube restore <ns> <app>` replaces the PVC of an application with its latest snapshot, and
`just kube restore <ns> <app> <previous>` with the snapshot that `previous` counts back from the
latest. The recipe stops Flux and the application, sets `offset` in the `Restore` to `previous` and
creates the new PVC itself while Flux is suspended, so that the claim reads the offset before Flux
applies the `Restore` again. It then removes the offset, starts Flux and the application and prints
the command that deletes the old volume, which keeps the replaced data until then.

### Test Restore

A restore into a separate PVC tests the latest snapshot of an application without touching the
application. The mover and the pod run as the owner of the data, which is UID and GID 1000 unless
`KOPIUR_PUID` and `KOPIUR_PGID` in the `ks.yaml` of the application say otherwise, and the capacity
is at least that of the PVC of the application. This example restores `recyclarr`:

```bash
app=recyclarr
kubectl apply -f - <<EOF
apiVersion: kopiur.home-operations.com/v1alpha1
kind: Restore
metadata:
  name: ${app}-test
  namespace: default
spec:
  mover:
    podSecurityContext:
      fsGroup: 1000
    securityContext:
      runAsUser: 1000
      runAsGroup: 1000
  source:
    fromPolicy:
      name: ${app}
  target:
    pvc:
      name: ${app}-test
      capacity: 1Gi
      storageClassName: openebs-zfspv
EOF
kubectl -n default wait --for=condition=Ready "restore/${app}-test" --timeout=15m
```

A pod then counts the restored files and bytes. It starts only after the restore, because it lists
the volume once, and a volume that the mover has not yet written is empty. The second command
prints the same counts from the statistics of the snapshot, and the two results match:

```bash
kubectl apply -f - <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: ${app}-test
  namespace: default
spec:
  containers:
    - name: ls
      image: docker.io/library/busybox:1.37
      command: ["ls", "-laR", "/data"]
      securityContext:
        allowPrivilegeEscalation: false
        capabilities: { drop: ["ALL"] }
      volumeMounts:
        - name: data
          mountPath: /data
          readOnly: true
  restartPolicy: Never
  securityContext:
    runAsNonRoot: true
    runAsUser: 1000
    runAsGroup: 1000
    seccompProfile: { type: RuntimeDefault }
  volumes:
    - name: data
      persistentVolumeClaim:
        claimName: ${app}-test
EOF
kubectl -n default wait --for=jsonpath='{.status.phase}'=Succeeded "pod/${app}-test"
kubectl -n default logs "${app}-test" \
  | awk '/^-/ {n++; b += $5} END {print n " files, " b " bytes"}'
id=$(kubectl -n default get restore "${app}-test" \
  -o jsonpath='{.status.resolved.kopiaSnapshotID}')
kubectl -n default get snapshots.kopiur.home-operations.com -o json | jq -r --arg id "$id" \
  '.items[] | select(.status.snapshot.kopiaSnapshotID == $id) | .status.stats
  | "\([.filesNew, .filesModified, .filesUnchanged] | add) files, \(.sizeBytes) bytes"'
kubectl -n default delete "pod/${app}-test" "restore/${app}-test" "pvc/${app}-test"
```

### Orphaned Snapshots

Kopiur deletes the data of a snapshot when the retention removes it. When a `SnapshotPolicy` is
deleted, for example with its namespace, Kopiur deletes its `Snapshot` objects but keeps their data
in the repository. No retention covers such orphaned snapshots, and Kopiur never deletes them,
because it never deletes snapshots that it did not create. It shows them only as `Snapshot` objects
with `origin: discovered` and `deletionPolicy: Retain`, and only when their identity names an
allowed namespace.

The `ClusterRepository` counts every snapshot in the repository, so a count above the number of
`Snapshot` objects points to orphans. A catalog scan refreshes the count first:

```bash
kubectl annotate clusterrepository nas --overwrite \
  kopiur.home-operations.com/catalog-scan-requested-at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
kubectl get clusterrepository nas -o jsonpath='{.status.storageStats.snapshotCount}{"\n"}'
kubectl get snapshots.kopiur.home-operations.com -A --no-headers | wc -l
```

Kopia itself lists and deletes orphans, in a Job with the mover image of Kopiur and the Secret
`kopiur-secret`. This function runs such a Job with the kopia arguments as a JSON array and prints
the output of kopia:

```bash
image="$(kubectl -n kopiur-system get deploy kopiur-controller -o jsonpath=\
'{.spec.template.spec.containers[0].env[?(@.name=="KOPIUR_MOVER_IMAGE")].value}')"
kopia_job() {
  kubectl apply -f - >/dev/null <<EOF
apiVersion: batch/v1
kind: Job
metadata:
  name: $1
  namespace: kopiur-system
spec:
  backoffLimit: 0
  template:
    spec:
      automountServiceAccountToken: false
      restartPolicy: Never
      securityContext:
        runAsNonRoot: true
        runAsUser: 65532
        runAsGroup: 65532
        fsGroup: 65532
      initContainers:
        - &kopia
          name: connect
          image: ${image}
          command: ["/usr/local/bin/kopia"]
          args: ["repository", "connect", "s3", "--bucket=kopiur", "--endpoint=s3.wyde.network",
            "--region=eu-north-1", "--override-hostname=orphan-cleanup"]
          env:
            - { name: KOPIA_CONFIG_PATH, value: /work/repository.config }
            - { name: KOPIA_CACHE_DIRECTORY, value: /work/cache }
            - { name: KOPIA_LOG_DIR, value: /work/logs }
            - { name: KOPIA_CHECK_FOR_UPDATES, value: "false" }
          envFrom:
            - secretRef: { name: kopiur-secret }
          securityContext:
            allowPrivilegeEscalation: false
            capabilities: { drop: ["ALL"] }
          volumeMounts:
            - { name: work, mountPath: /work }
      containers:
        - <<: *kopia
          name: kopia
          args: $2
      volumes:
        - { name: work, emptyDir: {} }
EOF
  kubectl -n kopiur-system wait --for=condition=Complete "job/$1" --timeout=10m >/dev/null
  kubectl -n kopiur-system logs "job/$1" -c kopia
  kubectl -n kopiur-system delete "job/$1" >/dev/null
}
```

The first call lists every snapshot with its manifest ID and identity, and orphans are those whose
manifest ID belongs to no `Snapshot` object. The deletion uses manifest IDs only, because a root
object ID also matches every other snapshot of identical data. `snapshot delete` without `--delete`
only prints what it would delete, so the second call checks the list before the third deletes:

```bash
kopia_job kopia-list '["snapshot", "list", "--all", "--json"]' \
  | jq -r '.[]? | [.id, "\(.source.userName)@\(.source.host)", .startTime] | @tsv'
kubectl get snapshots.kopiur.home-operations.com -A -o jsonpath='{..kopiaSnapshotID}'
kopia_job kopia-dry-run '["snapshot", "delete", "<id>", "<id>"]'
kopia_job kopia-delete '["snapshot", "delete", "--delete", "<id>", "<id>"]'
```

A catalog scan afterward shows the new count, and the next full maintenance frees the data that
only the deleted snapshots used.

## Migration

The migration ended on 2026-12-01. Its steps remain as a record. They name the component
`kopiur/restore`, which the component `kopiur/backup` contains since the migration.

Two facts shape the migration:

- VolSync stores restic repositories, which kopia cannot read. The Kopiur repository starts empty,
  and VolSync keeps running until every application has switched.
- The `dataSourceRef` of a bound PVC cannot change. An application switches by deleting its PVC and
  restoring it from Kopiur, so each switch is also a restore test.

### Prerequisites

1. Create the bucket `kopiur` in RustFS and the user `kopiur` with the policy `kopiur-private`, as
   [rustfs.md](rustfs.md) describes.
2. Create the 1Password item `kopiur` in the `Kubernetes` vault with the fields `KOPIA_PASSWORD`,
   `S3_ACCESS_KEY` with the name of that user and `S3_SECRET_KEY` with its password. The kopia
   password is new and long, and it never changes, because kopia sets it when it creates the
   repository.
3. Confirm the security effect of step 1. The chart adds ClusterRoles and a ClusterRoleBinding with
   which the operator reads every Secret in the cluster and creates Secrets for its webhook
   certificate. Its two admission webhooks fail closed, but only for objects of the API group
   `kopiur.home-operations.com`.

### Step 1: Install the Operator and the Repository

The pull request adds `kubernetes/apps/kopiur-system/`, the three components and this document. No
application uses the components yet. After the merge, these commands show that the operator runs
and that the repository is connected. `Ready` does not cover maintenance, so the last command
prints the maintenance condition, which must be `True`:

```bash
flux get ks -n kopiur-system
kubectl -n kopiur-system get deploy,pods
kubectl wait --for=condition=Ready clusterrepository/nas --timeout=5m
kubectl get clusterrepository nas \
  -o jsonpath='{.status.conditions[?(@.type=="MaintenanceConfigured")].status}{"\n"}'
```

### Step 2: Back Up in Parallel

The pull request adds the `kopiur/secret` component to the namespaces `database`, `downloads`,
`media` and `self-hosted`. It adds the `kopiur/backup` component and a `dependsOn` entry for
`kopiur` to the 16 applications, and `KOPIUR_PUID` and `KOPIUR_PGID` where VolSync has its own
values. The PVCs and VolSync stay as they are.

Each schedule takes its first snapshot when it is created, two at a time, and then one every night.
These commands list the policies and the snapshots:

```bash
kubectl get snapshotpolicies,snapshotschedules -A
kubectl get snapshots.kopiur.home-operations.com -A
```

A restore into a separate PVC tests a snapshot without touching the application. This example
restores the latest snapshot of `recyclarr` and waits until the mover has written it:

```bash
kubectl apply -f - <<'EOF'
apiVersion: kopiur.home-operations.com/v1alpha1
kind: Restore
metadata:
  name: recyclarr-test
  namespace: downloads
spec:
  mover:
    podSecurityContext:
      fsGroup: 1000
    securityContext:
      runAsUser: 1000
      runAsGroup: 1000
  source:
    fromPolicy:
      name: recyclarr
  target:
    pvc:
      name: recyclarr-test
      capacity: 1Gi
      storageClassName: openebs-zfspv
EOF
kubectl -n downloads wait --for=condition=Ready restore/recyclarr-test --timeout=15m
```

A pod then counts the restored files and bytes. It starts only after the restore, because it lists
the volume once, and a volume that the mover has not yet written is empty. The second command
prints the same counts from the statistics of the snapshot, and the two results match:

```bash
kubectl apply -f - <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: recyclarr-test
  namespace: downloads
spec:
  containers:
    - name: ls
      image: docker.io/library/busybox:1.37
      command: ["ls", "-laR", "/data"]
      securityContext:
        allowPrivilegeEscalation: false
        capabilities: { drop: ["ALL"] }
      volumeMounts:
        - name: data
          mountPath: /data
          readOnly: true
  restartPolicy: Never
  securityContext:
    runAsNonRoot: true
    runAsUser: 1000
    runAsGroup: 1000
    seccompProfile: { type: RuntimeDefault }
  volumes:
    - name: data
      persistentVolumeClaim:
        claimName: recyclarr-test
EOF
kubectl -n downloads wait --for=jsonpath='{.status.phase}'=Succeeded pod/recyclarr-test
kubectl -n downloads logs recyclarr-test \
  | awk '/^-/ {n++; b += $5} END {print n " files, " b " bytes"}'
id=$(kubectl -n downloads get restore recyclarr-test \
  -o jsonpath='{.status.resolved.kopiaSnapshotID}')
kubectl -n downloads get snapshots.kopiur.home-operations.com -o json | jq -r --arg id "$id" \
  '.items[] | select(.status.snapshot.kopiaSnapshotID == $id) | .status.stats
  | "\([.filesNew, .filesModified, .filesUnchanged] | add) files, \(.sizeBytes) bytes"'
kubectl -n downloads delete pod/recyclarr-test restore/recyclarr-test pvc/recyclarr-test
```

Step 3 starts after a successful test restore. The owner accepted on 2026-12-01 that it starts
before the first nightly snapshot.

### Step 3: Switch Each Application

The applications switch one at a time, small and simple ones first, such as `recyclarr`,
`prowlarr` and `bazarr`, and `jellyfin` and `nextcloud` last. Each switch stops the application for
a few minutes. The items use `<app>` and `<ns>` for the application and its namespace.

1. Prepare a pull request for `kubernetes/apps/<ns>/<app>/ks.yaml`, but do not merge it yet:
   - replace `../../../../components/volsync` with `../../../../components/kopiur/restore`;
   - remove the `dependsOn` entry for `volsync`;
   - rename `VOLSYNC_CAPACITY` to `KOPIUR_CAPACITY` and remove `VOLSYNC_PUID` and `VOLSYNC_PGID`.

2. Check that the pool has room for a second copy of the volume during the switch, and whether the
   volume is a ZFS clone. On 2026-12-01, only the volume of `seerr` was a clone.

   ```bash
   pod="$(kubectl -n openebs-system get pods -o name | grep zfs-localpv-node)"
   zfs() { kubectl -n openebs-system exec "${pod#pod/}" -c openebs-zfs-plugin -- zfs "$@"; }
   pv="$(kubectl -n <ns> get pvc <app> -o jsonpath='{.spec.volumeName}')"
   zfs list -o name,used,avail,origin "zfspv-pool/${pv}"
   ```

3. Stop Flux and the application. The second command shows the controllers of the application. A
   CronJob that mounts the PVC, such as `recyclarr` or `nextcloud-cron`, is suspended instead of
   scaled. The last command prints the pods that still use the PVC, and it prints nothing before
   the next item starts.

   ```bash
   flux suspend ks <app> -n <ns> && flux suspend hr <app> -n <ns>
   kubectl -n <ns> get deploy,statefulset,cronjob -l app.kubernetes.io/name=<app>
   kubectl -n <ns> scale deploy <app> --replicas=0
   kubectl -n <ns> patch cronjob <cronjob> -p '{"spec":{"suspend":true}}'
   kubectl -n <ns> get pods -o json | jq -r --arg pvc <app> '.items[]
     | select(.status.phase == "Pending" or .status.phase == "Running")
     | select([.spec.volumes[]?.persistentVolumeClaim.claimName] | index($pvc)) | .metadata.name'
   ```

4. Take a last backup with both tools. The VolSync backup is the fallback until VolSync is
   removed. Its manual trigger pauses the schedule, which does not matter, because the switch
   removes the `ReplicationSource`. The Kopiur snapshot stays: deleting it would delete its data,
   and the retention removes it later. Because `keepDaily` keeps one snapshot per day, it also
   replaces the scheduled snapshot of the same day, so that it is the only copy of that day.

   ```bash
   kubectl -n <ns> patch replicationsource <app> --type merge \
     -p '{"spec":{"trigger":{"manual":"switch"}}}'
   kubectl apply -f - <<'EOF'
   apiVersion: kopiur.home-operations.com/v1alpha1
   kind: Snapshot
   metadata:
     name: <app>-switch
     namespace: <ns>
   spec:
     policyRef:
       name: <app>
   EOF
   kubectl -n <ns> wait --for=condition=Ready snapshot.kopiur.home-operations.com/<app>-switch \
     --timeout=30m
   kubectl -n <ns> get replicationsource <app> -o jsonpath='{.status.lastManualSync}'
   ```

5. Keep the old volume and delete the PVC. The PV keeps its data until item 9. Kubernetes also
   counts a finished pod of a CronJob as a user of the PVC, so the second command deletes those pods
   first, because the deletion of the PVC waits for them.

   ```bash
   kubectl patch pv "${pv}" -p '{"spec":{"persistentVolumeReclaimPolicy":"Retain"}}'
   kubectl -n <ns> get pods -o json | jq -r --arg pvc <app> '.items[]
     | select(.status.phase == "Succeeded" or .status.phase == "Failed")
     | select([.spec.volumes[]?.persistentVolumeClaim.claimName] | index($pvc)) | .metadata.name' \
     | xargs -r kubectl -n <ns> delete pod
   kubectl -n <ns> delete pvc <app>
   ```

6. Merge the pull request and resume the Kustomization. Flux creates the new PVC and the `Restore`
   fills it from the last snapshot. Flux also prunes the `ReplicationSource`, the
   `ReplicationDestination` and the VolSync Secret of the application.

   ```bash
   flux resume ks <app> -n <ns>
   kubectl -n <ns> get restore <app> -o jsonpath='{.status.claims}'
   kubectl -n <ns> wait --for=jsonpath='{.status.phase}'=Bound pvc/<app> --timeout=30m
   ```

7. Start the application and test it. Flux does not correct the replicas or the suspended CronJob,
   because no HelmRelease uses drift detection.

   ```bash
   flux resume hr <app> -n <ns>
   kubectl -n <ns> scale deploy <app> --replicas=1
   kubectl -n <ns> patch cronjob <cronjob> -p '{"spec":{"suspend":false}}'
   ```

8. If the application does not work, stop it and suspend Flux again. The old PV still holds the
   data: delete the new PVC, remove `spec.claimRef` from the old PV and create the PVC `<app>` by
   hand, with `spec.volumeName` set to the old PV and without `dataSourceRef`. Flux stays
   suspended until the application switches again. The VolSync backup of item 4 is the second
   fallback.

9. When the application works, delete the old volume. The volume of `seerr` was a ZFS clone of a
   VolSync restore snapshot, so its deletion also lets OpenEBS delete that snapshot.

   ```bash
   kubectl delete pv "${pv}"
   kubectl -n openebs-system delete zfsvolumes.zfs.openebs.io "${pv}"
   ```

### Step 4: Remove VolSync

Step 4 starts when every application has switched. The owner accepted on 2026-12-01 that it starts
before Kopiur holds seven daily snapshots of each application. Its pull request removes:

- `kubernetes/apps/volsync-system/volsync/`, with the chart, which deletes the admission policy,
  the alert rules and the dashboard but keeps the VolSync CRDs, because the chart marks them with
  `helm.sh/resource-policy: keep`;
- `kubernetes/components/volsync/`;
- `docs/openebs.md`, which describes only the ZFS clones of VolSync restores;
- the VolSync parts of `AGENTS.md`, `kubernetes/AGENTS.md`, `docker/AGENTS.md`, `README.md` and
  `.claude/`, which requires confirmation;
- the VolSync recipes in `kubernetes/mod.just`, which the recipes `restore` and `snapshot` for
  Kopiur replace.

The snapshot-controller stays in `volsync-system`. Its chart owns the VolumeSnapshot CRDs, so a move
to another namespace would uninstall the release and delete the CRDs with every VolumeSnapshot. A
later rename of the namespace first marks the CRDs with `helm.sh/resource-policy: keep`. The
snapshot-controller moved to `kube-system` with the chart of home-operations on 2026-12-01, after
its old release had marked the CRDs that way. Flux does not prune namespaces, so the empty namespace
`volsync-system` is deleted by hand.

After the merge, the owner deletes the two VolSync CRDs, which no longer hold any objects:

```bash
kubectl delete crd replicationsources.volsync.backube replicationdestinations.volsync.backube
```

The owner deleted the bucket `volsync` with the restic repositories and its access key on
2026-12-06. The 1Password item `volsync` is no longer used.
