# TrueNAS SCALE

TrueNAS SCALE at `nas.wyde.network` serves the NFS shares of the cluster and runs the Docker
Compose stacks in `docker/`. `docker/AGENTS.md` describes how Doco-CD deploys them, and
[rustfs.md](rustfs.md) describes the S3 storage of the stack `03-rustfs`, which holds the backups.

## Doco-CD

The TrueNAS SCALE UI deploys only
[`docker/.doco-cd/docker-compose.updater.yaml`](../docker/.doco-cd/docker-compose.updater.yaml),
the bootstrap updater. The updater deploys the main Doco-CD instance from
[`docker-compose.app.yaml`](../docker/.doco-cd/docker-compose.app.yaml) through
`.doco-cd.updater.yaml` in the same directory, so that file is never deployed through the UI. The
main instance then deploys each stack in `docker/truenas/`.

## Monitoring

VictoriaMetrics in the cluster scrapes TrueNAS through the `ScrapeConfig` resources in
`kubernetes/apps/monitoring/victoria-metrics/app/scrapeconfig.yaml`:

| Job                 | Target                         | Source                                                                    |
| ------------------- | ------------------------------ | ------------------------------------------------------------------------- |
| `node-exporter`     | `nas.wyde.network:9100`        | The stack `02-exporters`.                                                 |
| `smartctl-exporter` | `nas.wyde.network:9633`        | The stack `02-exporters`.                                                 |
| `cadvisor`          | `nas.wyde.network:8080`        | The stack `02-exporters`, for the containers of every stack.              |
| `dococd`            | `nas.wyde.network:9120`        | The main Doco-CD instance.                                                |
| `traefik`           | `https://traefik.wyde.network` | The stack `01-traefik`.                                                   |
| `rustfs`            | `https://otel.wyde.network`    | The stack `02-otel-collector`, which converts the OTLP metrics of RustFS. |

The same file scrapes node-exporter and smartctl-exporter on other hosts outside the cluster.

## NFS Availability

Every application with a `type: nfs` volume includes the `zeroscaler` component. Its
HorizontalPodAutoscaler scales the Deployment of the application to zero replicas while the blackbox
probe `nfs_probe` cannot connect to port 2049 on `nas.wyde.network`, and back to one replica when
the NFS server answers again. `prometheus-adapter` in
`kubernetes/apps/monitoring/prometheus-adapter/` serves the highest probe result of the last minute
as the external metric `probe_success`.

The `postgres-backup` CronJobs also write to NFS, but an HPA cannot scale a CronJob, so their runs
fail while the NAS is down. The `KubeHpaMaxedOut` alert leaves out these HPAs, because they run at
their maximum of one replica whenever the NAS is up, as [monitoring.md](monitoring.md) describes.

An HPA with `minReplicas: 0` scales a Deployment up again after it is scaled to zero by hand. The
restores in [cnpg.md](cnpg.md) therefore suspend the Kustomization of such an application and
delete its HPA first.
