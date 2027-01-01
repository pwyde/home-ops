# TrueNAS

[TrueNAS][truenas] at `nas.wyde.network` serves the NFS shares of the cluster and runs the Docker
Compose stacks in `docker/`. `docker/AGENTS.md` describes how Doco-CD deploys them, and
[rustfs.md](rustfs.md) describes the S3 storage of the stack `03-rustfs`, which holds the backups.

## Traefik

Traefik reads the Docker API through the socket proxy of its stack, which passes only the read
requests of the Docker provider. The middlewares in
[`allowlists.yml`](../docker/truenas/01-traefik/config/dynamic/allowlists.yml) limit the dashboard
to the workstation and the phone of the administrator, and the metrics and the webhook of Doco-CD
to the cluster node. A new device of the administrator needs a fixed address in UniFi and an entry
in `allow-admin`.

## Doco-CD

The main Doco-CD instance from
[`docker/truenas/00-doco-cd/docker-compose.yml`](../docker/truenas/00-doco-cd/docker-compose.yml)
runs as the Compose project `doco-cd`. It deploys each stack in `docker/truenas/` when a webhook
reports a push to `main`, as described below, and polls `main` hourly, so that a push whose webhook
fails still deploys.

Auto-discovery deploys the stack of Doco-CD like every other stack. Its nested `.doco-cd.yaml` keeps
the name `doco-cd`, by which the instance finds its own stack, whatever the name of the directory.
The directory stays in place, because Doco-CD removes the stack of a directory that disappears, its
own included, and only a new installation brings the instance back.

The main instance runs with self-update on. When it deploys a change to its own stack, a copy of its
container replaces it. The copy keeps the environment variables and mounts of the container but not
the files that Compose copies into it, so the poll settings are in `POLL_CONFIG` and the secrets
`1pw_token` and `webhook_secret` mount files on the NAS.

The instance replaces itself only when its service, networks, volumes or image change. The path of a
secret file is not part of the service, so after a change of that path the old container stays in
place with the old file until it is installed again.

The volume `doco-cd_data` is external, so that it outlasts every update, and Docker Compose
therefore does not create it. The volume holds only the cache of the repository and the journal of
the self-update, so it starts empty and needs no restore.

### Webhook

Doco-CD is not reachable from the internet, so the relay in
[`kubernetes/apps/default/webhook/`](../kubernetes/apps/default/webhook/) passes each push on:

1. GitHub sends each push to the public route of the relay and signs it with the GitHub secret of
   the 1Password item `webhook`.
2. The relay checks the signature, the event, the repository and the branch, and it ignores every
   other delivery.
3. The relay signs a new request with the Doco-CD secret of the same item and sends it to Doco-CD
   through Traefik, which terminates TLS and routes only the webhook path of Doco-CD.
4. Doco-CD checks the signature, accepts the job and deploys `main` in the background.

The relay is the trust boundary of the webhook: it enforces the repository and the branch, and only
the relay and Doco-CD hold the secret that signs the requests to Doco-CD. The `webhook_filter` of
each stack in `docker/truenas/.doco-cd.yaml` is a second check per stack. The request of the relay
names no commit, so Doco-CD always deploys the head of `main`.

The relay answers GitHub only after Doco-CD has accepted the job, so **Recent Deliveries** in
GitHub shows a failed forward as a failed delivery, and the log of the relay shows the reason.
[github.md](github.md#repository-webhooks) lists the settings of the webhook in GitHub.

The name under which Traefik serves Doco-CD is a static record on the gateway, like the other names
that Traefik serves on the NAS.

### Networks and Volumes

The stacks use these Docker networks and volumes, and each name states its purpose instead of the
default name of Compose:

| Resource        | Type             | Stack          | Purpose                                                                                                            |
| --------------- | ---------------- | -------------- | ------------------------------------------------------------------------------------------------------------------ |
| `apps`          | Network `bridge` | `01-traefik`   | Connects Traefik to Doco-CD and the web interfaces of the other stacks. Created before the first start of Doco-CD. |
| `traefik_lan`   | Network `ipvlan` | `01-traefik`   | Gives Traefik the address `192.168.20.97` on `br0`.                                                                |
| `socket-proxy`  | Network `bridge` | `01-traefik`   | Connects Traefik to its socket proxy, without a route out of the host.                                             |
| `exporters`     | Network `bridge` | `02-exporters` | Publishes smartctl-exporter. node-exporter and cAdvisor use the host network.                                      |
| `doco-cd`       | Network `bridge` | `doco-cd`      | Publishes the metrics port `9120` of Doco-CD.                                                                      |
| `traefik_certs` | Volume           | `01-traefik`   | Holds the ACME account and the certificates of Traefik in `acme.json`.                                             |
| `doco-cd_data`  | Volume           | `doco-cd`      | Holds the repository cache and the self-update journal, as described above.                                        |

On a new or rebuilt host, Traefik starts with an empty `traefik_certs` and requests the wildcard
certificate again through the DNS challenge of Cloudflare, which takes about 90 seconds.

## Ansible Playbook

The playbook
[`infra/truenas/ansible/playbooks/site.yaml`](../infra/truenas/ansible/playbooks/site.yaml) installs
Doco-CD on TrueNAS, which cannot deploy itself the first time. It runs from the workstation and
changes only what differs from the code:

1. It creates the dataset for the secret files of Doco-CD and writes both files from 1Password.
2. It creates the network `apps` and the volume `doco-cd_data`.
3. If no container `doco-cd` exists, it starts the bootstrap of Doco-CD, which deploys every stack
   in `docker/truenas/` once.
4. If a secret file changed, it restarts Doco-CD.
5. It waits until Doco-CD is healthy.

Doco-CD updates itself and the other stacks afterwards, so the playbook runs again only in these
cases:

| Case                                                      | Before the Run                                                                      |
| --------------------------------------------------------- | ----------------------------------------------------------------------------------- |
| TrueNAS is installed again                                | Nothing                                                                             |
| A secret of Doco-CD changed in 1Password                  | Nothing                                                                             |
| The path of a secret file changed in the stack of Doco-CD | Merge the change, update the local `main` and run `docker rm -f doco-cd` on TrueNAS |
| The role `doco_cd` or its variables changed               | Merge the change and update the local `main`                                        |

### Requirements

- The workstation has Ansible and the 1Password CLI `op`, which is signed in.
- TrueNAS has the pool `ssd-data` and a running Docker service.
- The account `admin_user` in
  [`truenas.yaml`](../infra/truenas/ansible/inventory/host_vars/truenas.yaml) can log in to TrueNAS
  over SSH, administer it and use Docker.

### Run the Playbook

1. Open the directory of the playbook in the clone of this repository:

   ```bash
   cd infra/truenas/ansible
   ```

2. Create `secrets.env` once. It holds only references to 1Password, and Git ignores it:

   ```bash
   cp secrets.env.example secrets.env
   ```

3. On an existing installation, show what the playbook would change, without changing it:

   ```bash
   op run --env-file=secrets.env -- ansible-playbook playbooks/site.yaml --check --diff
   ```

4. Run the playbook:

   ```bash
   op run --env-file=secrets.env -- ansible-playbook playbooks/site.yaml
   ```

5. Read the last line of the output. `failed=0` and `unreachable=0` mean that the run succeeded, and
   `changed` counts the changes.

6. Check that the target `dococd` under [Monitoring](#monitoring) is up.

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
as the external metric `probe_success`. The HPAs of the component run at their maximum of one
replica whenever the NAS is up, so the `KubeHpaMaxedOut` alert leaves out every HPA with
`minReplicas: 0`, as [monitoring.md](monitoring.md#alerts) describes.

The `postgres-backup` CronJobs also write to NFS, but an HPA cannot scale a CronJob, so their runs
fail while the NAS is down.

An HPA with `minReplicas: 0` scales a Deployment up again after it is scaled to zero by hand. The
restores in [cnpg.md](cnpg.md) therefore suspend the Kustomization of such an application and
delete its HPA first.

[truenas]: https://www.truenas.com/truenas-community-edition/
