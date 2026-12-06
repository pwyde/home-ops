# CloudNativePG

The CloudNativePG operator and the Barman Cloud plugin run in `cnpg-system`. Each application that
needs PostgreSQL gets its own cluster from the `cnpg` component in `kubernetes/components/cnpg/`.
The former shared clusters `pg18-cluster` and `pg18-immich` in `database` keep the copies from
before the move until they are removed.

## Design

- The `ClusterImageCatalog` `postgresql` in `kubernetes/apps/cnpg-system/cloudnative-pg/catalog/`
  maps each PostgreSQL major version to an image and provides VectorChord as an extension image.
- The component creates the `Cluster` `<app>-postgres` in the namespace of the application, with
  its `ObjectStore`, `ScheduledBackup` and `PodMonitor`, and the ExternalSecrets
  `<app>-postgres-s3` and `<app>-postgres-superuser` from the `cloudnative-pg` 1Password item.
- Each cluster runs two instances with synchronous replication and `dataDurability: preferred`, so
  writes continue while the standby is down. An update of the image or the operator restarts the
  standby first and then switches the primary over to it, so the application reconnects once.
- Both instances run on `k8s-1`, so they protect against a failed pod but not against a failed
  node. The backups protect the data.
- CloudNativePG creates the Secret `<app>-postgres-app` with `host`, `dbname`, `username`,
  `password` and `uri` of the database owner, which the application reads.
- The superuser is enabled with the password from the `cloudnative-pg` item, because
  `postgres-backup` in `database` dumps every cluster as the superuser.
- The `cnpg/vchord` sub-component loads VectorChord from the extension image that the catalog
  provides for the major version. `docs/immich.md` describes how the extension is updated.

## Variables

The `<app>-database` Kustomization sets these variables in `postBuild.substitute`:

| Variable             | Default | Purpose                                                                          |
| -------------------- | ------- | -------------------------------------------------------------------------------- |
| `APP`                | none    | Names every resource and the database.                                           |
| `CNPG_MAJOR`         | none    | Selects the image in the catalog and the backup folder `pg<major>`.              |
| `CNPG_CAPACITY`      | `5Gi`   | Requests each volume on `openebs-hostpath`, which neither enforces nor grows it. |
| `CNPG_IMPORT_SOURCE` | none    | Names the shared cluster in `database` that `cnpg/import` copies from.           |

## Bootstrap

A cluster bootstraps only when it is created. The component bootstraps by default with `recovery`
from the backup of the cluster in `s3://cloudnative-pg/<app>/pg<major>/`, so a deleted cluster
returns with its data up to the last archived WAL file. Its `cnpg.io/skipEmptyWalArchiveCheck`
annotation lets the restored cluster archive into the folder that already holds its backups.

Two sub-components replace the recovery for the first creation:

- `cnpg/initdb` creates an empty database `<app>` that the role `<app>` owns.
- `cnpg/import` includes `cnpg/initdb` and copies the database `<app>` from `CNPG_IMPORT_SOURCE`
  with a microservice import, which connects as the superuser. The restore makes the role `<app>`
  a superuser until it ends, so that it can create the extensions of the database, and the role
  then owns them. Settings of the source database, such as `ALTER DATABASE ... SET`, are not
  copied.

Both remove the annotation, so that the cluster refuses to archive into a folder that already holds
WAL. Each is removed after the first base backup, which the `ScheduledBackup` takes at once. The
`PostgresInitdbBootstrap` alert fires one hour after that backup while the component remains. The
removal changes only how a rebuilt cluster bootstraps; the running cluster is not affected.

## Add a Database to an Application

`kubernetes/apps/default/joplin/` is the example.

1. Create `database/kustomization.yaml` next to `app/` with `resources: []`.
2. Add the `<app>-database` Kustomization to `ks.yaml` with the components `cnpg` and
   `cnpg/initdb`, the dependencies, the health check and the variables. The application
   Kustomization depends on `<app>-database`.
3. Read the connection from the `<app>-postgres-app` Secret in the HelmRelease.
4. Add a controller for the cluster to `kubernetes/apps/database/postgres-backup/`.
5. After the first base backup, remove `cnpg/initdb` from `ks.yaml`.

## Move a Database from a Shared Cluster

The import copies the database at one point in time, so the application stops first.

1. Scale the application to zero and suspend its CronJobs. HelmReleases have no drift detection,
   so both stay that way until the Helm upgrade in step 3 resets them. The HPA of the `zeroscaler`
   component would scale the application up again, so it is deleted first, and the application
   Kustomization recreates it in step 3.

   ```bash
   kubectl -n default delete hpa <app>
   kubectl -n default scale deployment <app> --replicas 0
   kubectl -n default patch cronjob <cronjob> -p '{"spec":{"suspend":true}}'
   ```

2. Merge a change that adds `<app>-database` with the components `cnpg` and `cnpg/import`, points
   the application at the `<app>-postgres-app` Secret and moves its dump in `postgres-backup` to the
   new cluster. An application that keeps the connection in its own configuration also gets an
   override, such as the `NC_` variables for the `config.php` of Nextcloud in
   `kubernetes/apps/default/nextcloud/app/helmrelease.yaml`.
3. Flux creates the cluster, and the import job copies the database. When the cluster is ready, the
   application Kustomization upgrades the HelmRelease, which starts the application again.
4. After the first base backup, remove `cnpg/import` from `ks.yaml`.

The database on the shared cluster stays until the shared cluster is removed.

## Backups

- Barman Cloud takes a base backup daily at 04:00 and archives every WAL file to
  `s3://cloudnative-pg/<app>/pg<major>/` on RustFS at `https://s3.wyde.network`, compressed with
  zstd and kept for 7 days.
- `postgres-backup` dumps each database daily at 02:00 to `/mnt/hdd-data/Backups/PostgreSQL` on the
  NAS. A logical dump restores a single database, also into another PostgreSQL major version.

Each cluster prints `True` when WAL archiving works:

```bash
kubectl get clusters.postgresql.cnpg.io -A -o json | jq -r '.items[] | [.metadata.name,
  (.status.conditions[] | select(.type == "ContinuousArchiving") | .status)] | @tsv'
```

## Restore

### Rebuild a Cluster from Its Backup

The default bootstrap restores a deleted cluster. Deleting the `Cluster` also deletes its volumes.

```bash
kubectl -n default scale deployment <app> --replicas 0
kubectl -n default delete clusters.postgresql.cnpg.io <app>-postgres
flux reconcile kustomization <app>-database -n default
```

For a point in time, a temporary patch in `database/kustomization.yaml` adds
`recoveryTarget.targetTime` to `spec.bootstrap.recovery` before the reconcile. A Helm upgrade or
`kubectl -n default scale deployment <app> --replicas 1` starts the application again.

### Restore a Database from a Dump

The dump replaces the database, so the application stops first. The first command prints the name
of the primary instance, which the other commands use as `<primary>`.

```bash
kubectl -n default get clusters.postgresql.cnpg.io <app>-postgres \
  -o jsonpath='{.status.currentPrimary}'
kubectl -n default scale deployment <app> --replicas 0
kubectl -n default exec <primary> -c postgres -- psql -U postgres \
  -c 'DROP DATABASE <app> WITH (FORCE)' -c 'CREATE DATABASE <app> OWNER <app>'
gunzip -c <dump>.sql.gz \
  | kubectl -n default exec -i <primary> -c postgres -- psql -U postgres -d <app>
kubectl -n default scale deployment <app> --replicas 1
```
