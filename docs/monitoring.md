# Monitoring

The [`victoria-metrics-k8s-stack`][vm-k8s-stack] chart in
`kubernetes/apps/monitoring/victoria-metrics/` runs the metrics, logs and alerts of the cluster in
the `monitoring` namespace. [grafana-operator](https://grafana.github.io/grafana-operator/) in
`kubernetes/apps/monitoring/grafana-operator/` runs [Grafana](https://grafana.com/).

| Component      | Role                                                                                        | Web interface                                                 |
| -------------- | ------------------------------------------------------------------------------------------- | ------------------------------------------------------------- |
| VMSingle       | Stores the metrics for 7 days on a 20 GiB `openebs-zfspv` volume.                           | `prometheus.wyde.network` and `victoria-metrics.wyde.network` |
| VMAgent        | Scrapes every target every 20 seconds and sends the samples to VMSingle.                    | None                                                          |
| VMAlert        | Evaluates the alert and recording rules.                                                    | None                                                          |
| VMAlertmanager | Groups the alerts and sends them to Pushover.                                               | `alertmanager.wyde.network`                                   |
| VLSingle       | Stores the logs for at most 14 days on a 20 GiB `openebs-zfspv` volume and receives syslog. | `victoria-logs.wyde.network`                                  |
| VLAgent        | Collects the container output of every pod and sends it to VLSingle.                        | None                                                          |
| Grafana        | Shows the dashboards, with the datasources of VMSingle, VLSingle and Alertmanager.          | `grafana.wyde.network`                                        |

Every web interface uses `envoy-internal`. The VictoriaMetrics operator converts the
Prometheus Operator resources `ServiceMonitor`, `PodMonitor`, `Probe`, `ScrapeConfig` and
`PrometheusRule` into its own resources, so applications use the Prometheus Operator kinds, whose
CRDs come from `kubernetes/apps/monitoring/prometheus-operator-crds/`.

## Metrics

| Source                    | Where it is defined                                                                                                                                                                                             |
| ------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Applications              | `serviceMonitor` in the HelmRelease values, a `ServiceMonitor` or a `PodMonitor`.                                                                                                                               |
| Kubernetes and the node   | kube-state-metrics, node-exporter and the control plane jobs of the chart.                                                                                                                                      |
| Hosts outside the cluster | The `ScrapeConfig` resources in `kubernetes/apps/monitoring/victoria-metrics/app/scrapeconfig.yaml`, which [truenas.md](truenas.md) lists for TrueNAS.                                                          |
| Reachability              | The blackbox probes in `kubernetes/apps/monitoring/blackbox-exporter/probes/`: ICMP and HTTP to the devices, TCP to internet services, through the [VPN tunnel](networking.md#vpn-probe) and to NFS on the NAS. |
| UniFi devices             | `unpoller` in `kubernetes/apps/monitoring/unpoller/`.                                                                                                                                                           |
| Disks of the node         | `smartctl-exporter` in `kubernetes/apps/monitoring/smartctl-exporter/`.                                                                                                                                         |

In Grafana, the VictoriaMetrics datasource keeps the name `prometheus` with the UID
`VictoriaMetrics`. The query interface of VMSingle is at
`https://victoria-metrics.wyde.network/vmui`. The address `prometheus.wyde.network` stays, because
RustFS reads the metrics there.

## Logs

VLAgent collects the output of every container in the cluster. It indexes the streams by pod name,
namespace, container name and the label `app.kubernetes.io/name` of the pod. In Grafana, **Explore**
with the datasource `victoria-logs` searches them in LogsQL, and VictoriaLogs has its own interface
at `https://victoria-logs.wyde.network/select/vmui`. These queries show the logs of a namespace, the
lines that contain `error` in the `app` containers of `default` and the logs of one application:

```text
{kubernetes.pod_namespace="cnpg-system"}
{kubernetes.pod_namespace="default", kubernetes.container_name="app"} error
"kubernetes.pod_labels.app.kubernetes.io/name":=joplin
```

The logs of Talos itself are not collected. `talosctl logs <service>` and `talosctl dmesg` read
them on the node.

VLSingle deletes the oldest days of logs when the logs take more than 15 GiB, so that the volume
does not fill up. It checks the usage periodically and always keeps the newest two days, so the logs
can take more than 15 GiB for a while.

### Syslog

VLSingle receives syslog over TCP and UDP on port 5140 at `syslog.wyde.network`, the address
`192.168.20.45` of the LoadBalancer Service `vlsingle-syslog`. It indexes the streams by `hostname`
and `app_name` and reads the timestamps of RFC 3164 messages, which carry no timezone, as
`Europe/Stockholm`. `{hostname="<host>"}` shows the syslog of one host. Each host sends its syslog
there:

| Host       | Setting                                                                                                 |
| ---------- | ------------------------------------------------------------------------------------------------------- |
| UCG        | The remote syslog server of the UniFi Network application: `syslog.wyde.network`, port `5140`.          |
| TrueNAS    | **System > Advanced Settings > Syslog**: server `syslog.wyde.network:5140`, transport UDP.              |
| Proxmox VE | rsyslog with `*.* @@syslog.wyde.network:5140` in `/etc/rsyslog.d/90-remote.conf`, which sends over TCP. |

The alert `SyslogNotShipping` has one rule for each host that logs every hour: `UCG-Fiber`,
`truenas.wyde.network`, `pve`, `ACProPrimary` and `ACProSecondary`. A rule fires when its host sent
no syslog in the last 2 hours and stays active until the host logs again. A host that logs only now
and then, such as a switch, has no rule, and a new host that logs every hour needs a rule of its
own. Messages in the CEF format do not count.

## Dashboards

The chart creates its default dashboards as `GrafanaDashboard` resources, and the HelmRelease also
enables the compute resource, USE method and persistent volume dashboards of the Kubernetes mixin.
An application adds its own `GrafanaDashboard` for the `grafana` instance.

## Alerts

VMAlert evaluates the default rules of the chart, the `PrometheusRule` resources of the applications
and the rules in `kubernetes/apps/monitoring/victoria-metrics/app/prometheusrule.yaml`. The
applications carry their own alerts, such as the SMART alerts of the disks in `smartctl-exporter`,
and the central file holds the rules that belong to no application, such as `OomKilled`, the state
of the ZFS pools and the receive errors and link changes of the network interfaces. The LogsQL rules
of `SyslogNotShipping` in `kubernetes/apps/monitoring/victoria-metrics/rules/vmrule.yaml` reach
VLSingle through vmauth, which sends LogsQL queries there. The Kustomization
`victoria-metrics-rules` applies them after the HelmRelease has installed the CRDs of
VictoriaMetrics. `NetworkReceiveErrors` warns about any receive error of an interface and stays
active for 6 hours after the last one. It turns critical when more than 0.01 percent of the received
packets and more than 100 packets in 15 minutes are errors. The HelmRelease changes two default
rules: `RecordingRulesNoData` leaves out the kube-scheduler quantile rules, which often have no
samples, and `KubeHpaMaxedOut` leaves out HPAs with a minimum of zero. The HPAs of the `zeroscaler`
component hold their maximum whenever the NAS is up.

VMAlertmanager sends every alert except `Watchdog` and `InfoInhibitor` to Pushover. It groups the
alerts by `alertname` and `job` and repeats a firing group every 12 hours. A firing alert has
high priority and a resolved one normal priority. A critical alert suppresses only the warning of
the same alert on the same object, which the labels `namespace`, `instance`, `device`, `mountpoint`
and `persistentvolumeclaim` identify. A critical alert about one host, interface, filesystem or
volume therefore leaves the warnings about the others visible. The ExternalSecret `alertmanager`
reads the Pushover token from the 1Password item `alertmanager` and the user key from the item
`pushover`.

`Watchdog` always fires and goes to no receiver, so nothing reports a failure of the alerting
itself.

### Flux Events

Every namespace includes the `alerts` component in `kubernetes/components/alerts/`:

- The `Provider` `alertmanager` posts the error events of Kustomizations, HelmReleases, sources, the
  Flux instance and the ArtifactGenerator to VMAlertmanager, except transient network errors such
  as failed DNS lookups and timeouts.
- The `Provider` `github-status` reports the result of each Kustomization as a commit status on
  GitHub.

### Silences

Permanent silences are `Silence` resources in
`kubernetes/apps/monitoring/silence-operator/silences/silence.yaml`, which silence-operator keeps in
VMAlertmanager. They silence `NodeMemoryHighUtilization` on the hosts `pve` and `nas`. A temporary
silence is created in the interface of VMAlertmanager.

### Commands

`amtool` runs in the VMAlertmanager pod. These commands list the firing alerts, list the silences
and send a test alert, which reaches Pushover after the group wait of one minute:

```bash
kubectl -n monitoring exec vmalertmanager-victoria-metrics-0 -c alertmanager -- \
  amtool alert query --alertmanager.url=http://localhost:9093
kubectl -n monitoring exec vmalertmanager-victoria-metrics-0 -c alertmanager -- \
  amtool silence query --alertmanager.url=http://localhost:9093
kubectl -n monitoring exec vmalertmanager-victoria-metrics-0 -c alertmanager -- \
  amtool alert add TestAlert severity=warning --annotation=summary="Test alert" \
  --alertmanager.url=http://localhost:9093
```

## Status Page and Badges

- Gatus at `status.wyde.network` checks every `HTTPRoute`, the Services that opt in and the
  connectivity checks in `kubernetes/apps/monitoring/gatus-sidecar/app/resources/config.yaml`.
  `kubernetes/AGENTS.md` describes the annotations. The alert `GatusEndpointDown` fires as critical
  when a check fails for five minutes.
- kromgo serves the badges in `README.md` from VictoriaMetrics queries at `kromgo.wyde.network`.
  It is the only monitoring interface on `envoy-external`, because GitHub loads the badges.

[vm-k8s-stack]: https://docs.victoriametrics.com/helm/victoria-metrics-k8s-stack/
