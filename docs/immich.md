# Immich

## PostgreSQL

Immich uses its own cluster, `immich-postgres`, from the `cnpg` and `cnpg/vchord` components, which
[cnpg.md](cnpg.md) describes. The role `immich` owns the database and its extensions but is not a
superuser. `kubernetes/apps/default/immich/database/kustomization.yaml` sets the PostgreSQL
parameters of the cluster.

At startup, Immich updates VectorChord when the image in the catalog provides a newer version than
the database runs, and it stops if the update fails. The update of this untrusted extension
requires the superuser, so a change of the VectorChord image in
`kubernetes/apps/cnpg-system/cloudnative-pg/catalog/clusterimagecatalog.yaml` is followed by this
update on the primary instance, which the first command prints:

```bash
kubectl -n default get clusters.postgresql.cnpg.io immich-postgres \
  -o jsonpath='{.status.currentPrimary}'
kubectl -n default exec <primary> -c postgres -- psql -U postgres -d immich \
  -c 'ALTER EXTENSION vchord UPDATE'
```

The version range that Immich supports is `VECTORCHORD_VERSION_RANGE` in
`server/src/constants.ts` of the Immich release.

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
