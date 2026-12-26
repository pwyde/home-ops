# Dragonfly

The [Dragonfly](https://www.dragonflydb.io/) operator in `kubernetes/apps/dragonfly-system/` runs
one Dragonfly instance for each application that needs a Redis cache. The `dragonfly` component in
`kubernetes/components/dragonfly/` creates the instance `<app>-dragonfly` in the namespace of the
application, together with a Secret of the same name. The Secret holds a generated `password` and
the `uri` `redis://:<password>@<app>-dragonfly:6379`. External Secrets generates the password once,
so no 1Password item exists for it.

## Instances

Each instance runs one replica with one thread and a memory limit of 512 MiB. It writes a snapshot
every minute to a 1 GiB `openebs-zfspv` volume, so that its data survives a restart. Kopiur does
not back up these volumes, because they hold only cache and queue data.

The `PodMonitor` in `kubernetes/apps/dragonfly-system/dragonfly-operator/app/` scrapes every
instance, and the dashboard of the operator chart shows them in Grafana. Gatus checks each instance
as `<app>-dragonfly` in the `infrastructure` group.

## Undeclared Keys

Every instance allows undeclared keys with the `--default_lua_flags=allow-undeclared-keys`
argument. Dragonfly disables access to undeclared keys in scripts by default, because it can lead to
suboptimal performance. [Immich](../kubernetes/apps/default/immich/) manages its job queues through
BullMQ, which requires undeclared keys.

For more information, refer to the
[Dragonfly documentation](https://www.dragonflydb.io/docs/integrations/bullmq#using-undeclared-keys-not-optimized)
and the [Immich documentation](https://docs.immich.app/developer/architecture#redis).
