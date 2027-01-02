# CloudNativePG

The [CloudNativePG](https://cloudnative-pg.io/) operator and the [Barman Cloud plugin][barman-cloud]
run in `cnpg-system`. Each application that needs PostgreSQL gets its own cluster from the `cnpg`
component in `kubernetes/components/cnpg/`.

## Design

- The `ClusterImageCatalog` `postgresql-minimal` in
  `kubernetes/apps/cnpg-system/cloudnative-pg/catalog/` maps each PostgreSQL major version to a
  minimal image of CloudNativePG and provides pgvector and VectorChord as extension images. The
  minimal images contain no pgvector, which comes from `ghcr.io/cloudnative-pg/pgvector` instead,
  and lack the additional locales of the standard images, which no database needs, because every
  database uses the locale `C`. For VectorChord, major 18 mounts the image of tensorchord. Major 19
  mounts `ghcr.io/pgsty/cnpg/vchord` from PGSTY, because tensorchord builds no VectorChord for
  PostgreSQL 19. PGSTY maintains a fork of VectorChord 1.1.1 with its own versions from 1.2.0 on.
  Its tags append the major version, such as `1.5.0-19`, which a Renovate rule strips for the
  version pins.
- `CNPG_MAJOR` selects the major version of each cluster, so each cluster moves to another major
  version on its own. Immich, Joplin and Nextcloud run on 18, and kritika and memini run on 19.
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
  `postgres-backup` dumps each cluster in `default` as the superuser with its Secret
  `<app>-postgres-superuser`.
- The `cnpg/vchord` sub-component loads pgvector and VectorChord from the extension images that the
  catalog provides for the major version, because VectorChord needs the types of pgvector.
- An application whose extension only a superuser can create declares it in a `Database` resource
  in `database/database.yaml`, and the operator creates the extension as the superuser, as
  [immich.md](immich.md) describes.

## Prerequisites

1. RustFS holds the bucket `cloudnative-pg` and the user `cloudnative-pg` with the policy
   `cloudnative-pg-private`, which reaches only this bucket, as [rustfs.md](rustfs.md) describes.
   Barman uploads the WAL files and base backups, aborts an upload in parts that fails, reads them
   for a recovery and deletes them for the retention. The policy therefore allows `s3:ListBucket`
   and `s3:GetBucketLocation` on the bucket and `s3:GetObject`, `s3:PutObject`, `s3:DeleteObject`
   and `s3:AbortMultipartUpload` on its objects.
2. The 1Password item `cloudnative-pg` in the `Kubernetes` vault holds the name of that user in
   `POSTGRES_S3_ACCESS_KEY` and its password in `POSTGRES_S3_SECRET_KEY`. It also holds the name of
   the superuser, `postgres`, in `POSTGRES_SUPER_USER` and its password in `POSTGRES_SUPER_PASS`.

## Variables

The `<app>-database` Kustomization sets these variables in `postBuild.substitute`:

| Variable        | Default | Purpose                                                                          |
| --------------- | ------- | -------------------------------------------------------------------------------- |
| `APP`           | none    | Names every resource and the database.                                           |
| `CNPG_MAJOR`    | none    | Selects the image in the catalog and the backup folder `pg<major>`.              |
| `CNPG_CAPACITY` | `5Gi`   | Requests each volume on `openebs-hostpath`, which neither enforces nor grows it. |

## Bootstrap

A cluster bootstraps only when it is created. The component bootstraps by default with `recovery`
from the backup of the cluster in `s3://cloudnative-pg/<app>/pg<major>/`, so a deleted cluster
returns with its data up to the last archived WAL file. Its `cnpg.io/skipEmptyWalArchiveCheck`
annotation lets the restored cluster archive into the folder that already holds its backups.

The `cnpg/initdb` sub-component replaces the recovery for the first creation with an empty database
`<app>` that the role `<app>` owns. It removes the annotation, so that the cluster refuses to
archive into a folder that already holds WAL. It is removed after the first base backup, which the
`ScheduledBackup` takes at once. The `PostgresInitdbBootstrap` alert fires one hour after that
backup while the component remains. The removal changes only how a rebuilt cluster bootstraps; the
running cluster is not affected.

## Add a Database to an Application

`kubernetes/apps/default/joplin/` is the example.

1. Create `database/kustomization.yaml` next to `app/` with `resources: []`, or with a `Database`
   resource when the application needs an extension that only a superuser can create.
2. Add the `<app>-database` Kustomization to `ks.yaml` with the components `cnpg` and
   `cnpg/initdb`, the dependencies, the health check and the variables. The application
   Kustomization depends on `<app>-database`.
3. Read the connection from the `<app>-postgres-app` Secret in the HelmRelease.
4. For a cluster in `default`, add a controller to `kubernetes/apps/default/postgres-backup/`, and
   add `<app>-database` to the `dependsOn` of its Kustomization. `postgres-backup` reads the
   superuser Secret from its own namespace, so it dumps no cluster in another namespace, such as
   `kritika-postgres`.
5. Add the cluster to `kubernetes/apps/default/pgadmin/app/resources/config.json`.
6. After the first base backup, remove `cnpg/initdb` from `ks.yaml`.

## Backups

- Barman Cloud takes a base backup daily at 04:00 and archives every WAL file to
  `s3://cloudnative-pg/<app>/pg<major>/` on RustFS at `https://s3.wyde.network`, compressed with
  zstd and kept for 7 days.
- `postgres-backup` dumps each database in `default` daily at 02:00 to
  `/mnt/hdd-data/Backups/PostgreSQL` on the NAS. A logical dump restores a single database, also
  into another PostgreSQL major version.

Each cluster prints `True` when WAL archiving works:

```bash
kubectl get clusters.postgresql.cnpg.io -A -o json | jq -r '.items[] | [.metadata.name,
  (.status.conditions[] | select(.type == "ContinuousArchiving") | .status)] | @tsv'
```

## Restore

Both restores stop the application first. HelmReleases have no drift detection, so a Deployment
that is scaled to zero stays there until the next Helm upgrade. An application with the
`zeroscaler` component scales up again on its own, so its Kustomization is suspended and its HPA
deleted first:

```bash
flux suspend kustomization <app> -n default
kubectl -n default delete hpa <app>
kubectl -n default scale deployment <app> --replicas 0
```

After the restore, `flux resume kustomization <app> -n default` recreates the HPA, which starts
the application again. An application without the component starts again with
`kubectl -n default scale deployment <app> --replicas 1`.

The CronJob `nextcloud-cron` also uses the database of Nextcloud, so a restore of that database
suspends it first. After the restore, the same command with `false` starts it again:

```bash
kubectl -n default patch cronjob nextcloud-cron -p '{"spec":{"suspend":true}}'
```

### Rebuild a Cluster from Its Backup

The default bootstrap restores a deleted cluster. Deleting the `Cluster` also deletes its volumes.

```bash
kubectl -n default delete clusters.postgresql.cnpg.io <app>-postgres
flux reconcile kustomization <app>-database -n default
```

For a point in time, a temporary patch in `database/kustomization.yaml` adds
`recoveryTarget.targetTime` to `spec.bootstrap.recovery` before the reconcile.

### Restore a Database from a Dump

The dump replaces the database. The first command prints the name of the primary instance, which
the other commands use as `<primary>`.

```bash
kubectl -n default get clusters.postgresql.cnpg.io <app>-postgres \
  -o jsonpath='{.status.currentPrimary}'
kubectl -n default exec <primary> -c postgres -- psql -U postgres \
  -c 'DROP DATABASE <app> WITH (FORCE)' -c 'CREATE DATABASE <app> OWNER <app>'
gunzip -c <dump>.sql.gz \
  | kubectl -n default exec -i <primary> -c postgres -- psql -U postgres -d <app>
```

A dump of Immich needs the command below instead of the last one. It changes the search path in the
dump, as the [Immich documentation][immich-restore] describes, and loads nothing when a statement
fails:

```bash
gunzip -c <dump>.sql.gz \
  | sed "s/config('search_path', '', false)/config('search_path', 'public, pg_catalog', true)/" \
  | kubectl -n default exec -i <primary> -c postgres -- \
    psql -U postgres -d immich --single-transaction --set ON_ERROR_STOP=on
```

[barman-cloud]: https://cloudnative-pg.io/plugin-barman-cloud/
[immich-restore]: https://docs.immich.app/administration/backup-and-restore/
