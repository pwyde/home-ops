# TrueNAS SCALE

## Reporting

As of TrueNAS SCALE 23.10 the reporting system was changed to [Netdata](https://github.com/netdata/netdata). The built-in reporting mechanism is limited to [Graphite](https://grafana.com/oss/graphite/) time-series database.

[truenas-graphite-to-prometheus](https://github.com/Supporterino/truenas-graphite-to-prometheus) maps the Graphite metrics format to Prometheus.

### Deploy Graphite Exporter

1. In the TrueNAS admin web UI go to **Apps** > **Discover Apps** > **Custom App**.
2. Install application (container) with the following options:
   - Application Name: `graphite-exporter`
   - Repository: `ghcr.io/supporterino/truenas-graphite-to-prometheus`
   - Tag: `latest`
   - Pull Policy: `Pull the image if it is not already present on the host`
   - Restart Policy: `Always`
   - Ports:
     - Container Port: `9109`
     - Host Port: `9109`
     - Protocol: `TCP`
     - Container Port: `9108`
     - Host Port: `9108`
     - Protocol: `TCP`

### Create Graphite Reporting Exporter

1. In the TrueNAS admin web UI go to **Reporting** > **Exporters** > **Add**.
2. Create reporting exporter with the following configuration:
   - Name: `Graphite Reporting Exporter`
   - Type: `GRAPHITE`
   - Enabled: `true`
   - Destination IP: `localhost`
   - Destination Port: `9109`
   - Prefix: `truenas`
   - Namespace: `nas`
   - Update Every: `15`
   - Buffer On Failures: `10`
   - Send Names Instead Of IDs: `true`
   - Matching Charts: `*`

### Create Scrape Configuration in Prometheus

Create the following scrape in Prometheus.

```yaml
apiVersion: monitoring.coreos.com/v1alpha1
kind: ScrapeConfig
metadata:
  name: &name graphite-exporter
spec:
  staticConfigs:
    - targets:
        - nas.${SECRET_DOMAIN}:9108
  metricsPath: /metrics
  relabelings:
    - action: replace
      targetLabel: job
      replacement: *name
```

## NFS Availability

Every application with a `type: nfs` volume includes the `zeroscaler` component. Its
HorizontalPodAutoscaler scales the Deployment of the application to zero replicas while the blackbox
probe `nfs_probe` cannot connect to port 2049 on `nas.wyde.network`, and back to one replica when
the NFS server answers again. `prometheus-adapter` in
`kubernetes/apps/monitoring/prometheus-adapter/` serves the highest probe result of the last minute
as the external metric `probe_success`.

The `postgres-backup` CronJobs also write to NFS, but an HPA cannot scale a CronJob, so their runs
fail while the NAS is down. The `KubeHpaMaxedOut` alert is silenced, because these HPAs run at their
maximum of one replica whenever the NAS is up.

## Docker Containers

### Doco-CD on TrueNAS SCALE

Deploy the [`docker/.doco-cd/docker-compose.updater.yaml`](../docker/.doco-cd/docker-compose.updater.yaml) file using the TrueNAS SCALE UI.

The UI-managed application is the bootstrap updater. Do not deploy [`docker-compose.app.yaml`](../docker/.doco-cd/docker-compose.app.yaml) through the UI which is the main Doco-CD instance and is deployed by the updater using `.doco-cd.updater.yaml` in [this](../docker/.doco-cd) directory.
