# Immich

## PostgreSQL

Immich uses its own cluster, `immich-postgres`, from the `cnpg` and `cnpg/vchord` components, which
[cnpg.md](cnpg.md) describes. The role `immich` owns the database and its extensions but is not a
superuser. `kubernetes/apps/default/immich/database/kustomization.yaml` sets the PostgreSQL
parameters of the cluster.

### Extensions

The `Database` resource in `kubernetes/apps/default/immich/database/database.yaml` declares the
extensions `earthdistance`, `vector` and `vchord`, which only a superuser can create, together with
`cube`, which `earthdistance` needs. The operator creates them as the superuser, and the
`immich-database` Kustomization waits until it has applied the resource, so Immich starts only after
its extensions exist. Immich creates its trusted extensions `pg_trgm`, `unaccent` and `uuid-ossp`
itself.

### Supported Versions

[Pre-existing Postgres](https://docs.immich.app/administration/postgres-standalone) in the Immich
documentation lists the versions that Immich supports, and Immich refuses to start with a
VectorChord version outside its range:

| Component   | Supported versions | Source in this repository                                    |
| ----------- | ------------------ | ------------------------------------------------------------ |
| PostgreSQL  | >= 14, < 20        | `CNPG_MAJOR` and the `ClusterImageCatalog`                   |
| VectorChord | >= 0.3, < 2.0      | The extension image of major 18 in the `ClusterImageCatalog` |
| pgvector    | >= 0.7, < 0.9      | The PostgreSQL image, so an update of it can change pgvector |

### Update VectorChord

A change of the VectorChord image of major 18 in
`kubernetes/apps/cnpg-system/cloudnative-pg/catalog/clusterimagecatalog.yaml` gives the instances a
newer version than the database runs. Immich then tries to update the extension, fails without
superuser rights and refuses to start. The `Database` resource pins no version, because an update
also requires a rebuild of the vector indexes. These commands update the extension and rebuild the
indexes on the primary instance, which the first command prints. Immich starts at its next restart,
which Kubernetes retries with a growing delay:

```bash
kubectl -n default get clusters.postgresql.cnpg.io immich-postgres \
  -o jsonpath='{.status.currentPrimary}'
kubectl -n default exec <primary> -c postgres -- psql -U postgres -d immich \
  -c 'ALTER EXTENSION vchord UPDATE' -c 'REINDEX INDEX face_index' -c 'REINDEX INDEX clip_index'
```

### Backups

The automated database backups of Immich are disabled in its configuration, because they need a
superuser for `pg_dumpall`. `postgres-backup` dumps the database instead, as [cnpg.md](cnpg.md)
describes.

## Response Time During Smart Search

By default, Immich loads the machine learning model into memory upon the first search after startup.
For larger models, this may result in a delay of a few seconds. After a default idle period of 300
seconds, the model is unloaded to conserve memory.

To ensure the model remains constantly in memory, set the environment variable
`MACHINE_LEARNING_MODEL_TTL: 0` in the machine learning container configuration.

To reduce initial loading time, the environment variable
`MACHINE_LEARNING_PRELOAD__CLIP: <model-name>` can be used to preload the specified model during
startup. Once preloaded, the model remains in memory for the entire runtime of Immich, without being
unloaded due to inactivity. This behavior results in continuous RAM usage, as the model remains
loaded even after periods of idleness.

Preloading models is recommended if sufficient RAM is available, as it improves search performance
and reduces latency.
