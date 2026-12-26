# kopiur

[kopiur](https://github.com/home-operations/kopiur) backs up the persistent volumes of the
applications as snapshots in a kopia repository and restores a volume when its PVC is created. This
document describes the design and the manual snapshots and restores.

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

The console on `envoy-internal` acts with the role `kopiur-ui-user`, which reads every Kopiur
object, patches policies and repositories, and takes, deletes and restores snapshots. Deleting a
snapshot deletes its data. The file browser stays off.

## Snapshots and Restores

`mise run //kubernetes:snapshot` takes a manual snapshot of every application,
`mise run //kubernetes:snapshot <ns>` of each application in a namespace and
`mise run //kubernetes:snapshot <ns> <app>` of one application. Because `keepDaily` keeps one
snapshot per day, a manual snapshot replaces the scheduled snapshot of the same day. Deleting a
`Snapshot` deletes its data, so a manual snapshot stays until the retention removes it.

`mise run //kubernetes:restore <ns> <app>` replaces the PVC of an application with its latest
snapshot, and `mise run //kubernetes:restore <ns> <app> <previous>` with the snapshot that
`previous` counts back from the latest. The task stops Flux and the application, sets `offset` in
the `Restore` to `previous` and creates the new PVC itself while Flux is suspended, so that the
claim reads the offset before Flux applies the `Restore` again. It then removes the offset, starts
Flux and the application and prints the command that deletes the old volume, which keeps the
replaced data until then.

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
