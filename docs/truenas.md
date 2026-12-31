# TrueNAS

[TrueNAS][truenas] at `nas.wyde.network` serves the NFS shares of the cluster and runs the Docker
Compose stacks in `docker/`. `docker/AGENTS.md` describes how Doco-CD deploys them, and
[rustfs.md](rustfs.md) describes the S3 storage of the stack `03-rustfs`, which holds the backups.

## Network

The TrueNAS VM has two interfaces in the Server network. `enp6s18` holds `192.168.20.15`. `enp6s19`
is the only member of the bridge `br0`, which holds no address and is the parent of the `ipvlan`
network of the stack `01-traefik`, in which Traefik answers at `192.168.20.97`.

Linux answers an ARP request for a local address on every interface by default. Both interfaces
then answered for `192.168.20.15`, and the gateway logged the address moving between their MAC
addresses every few seconds. Two settings under **System > Advanced Settings > Sysctl** limit the
answer to the interface that holds the address:

| Variable                         | Value |
| -------------------------------- | ----- |
| `net.ipv4.conf.all.arp_ignore`   | `1`   |
| `net.ipv4.conf.all.arp_announce` | `2`   |

The settings exist only in the TrueNAS configuration, so a new installation needs them again. The
container of Traefik has its own network namespace and still answers for `192.168.20.97`.

## OpenTofu

The OpenTofu code in [`infra/truenas/tofu/`](../infra/truenas/tofu/) connects to TrueNAS and reads
the pools `hdd-data`, `hdd-media` and `ssd-data`. It manages no setting yet, and a missing pool
stops every plan. The virtual machine itself belongs to
[`infra/proxmox/tofu/`](../infra/proxmox/tofu/).

The provider signs in with an API key of the TrueNAS user `tofu`, and a passphrase encrypts the
state and the saved plans. Both are items of the 1Password vault `Infrastructure`:

| 1Password item       | Field        | Purpose                                                   |
| -------------------- | ------------ | --------------------------------------------------------- |
| `truenas-tofu-token` | `credential` | The API key of the user `tofu`.                           |
| `truenas-tofu-state` | `password`   | The passphrase of the state, with at least 16 characters. |

### Create the User

The API key belongs to TrueNAS, so a new installation needs the user and a new key before the first
plan.

1. Create the group, the user and the privilege under **System > Shell**:

   ```bash
   group="$(midclt call group.create '{"name": "tofu", "gid": 1050, "smb": false}')"
   midclt call user.create "{\"username\": \"tofu\", \"full_name\": \"OpenTofu\", \"uid\": 1050,
     \"group\": ${group}, \"home\": \"/var/empty\", \"shell\": \"/usr/sbin/nologin\",
     \"password_disabled\": true, \"smb\": false}"
   midclt call privilege.create '{"name": "OpenTofu", "local_groups": [1050],
     "roles": ["FULL_ADMIN"], "web_shell": false}'
   ```

2. Select `tofu` under **Credentials > Users**, create a key with **Add API Key** and save it in
   `truenas-tofu-token`. TrueNAS shows the key only once.

> [!IMPORTANT]
> The form under **Credentials > Users** suggests the path of the SMB share `Home` as the home
> directory of a new user. With **Create Home Directory** unticked, TrueNAS then gives the share to
> the new user and removes its ACL. An account without a home directory needs `/var/empty` there.

### Plan and Apply

1. Copy the secret references once on the workstation, and download the provider. The copy names the
   1Password items, so it holds no secrets:

   ```bash
   cd infra/truenas/tofu
   cp tofu.env.example tofu.env
   op run --env-file=tofu.env -- tofu init
   ```

2. Review the plan, and apply it only when it shows the expected changes:

   ```bash
   op run --env-file=tofu.env -- tofu plan -out=truenas.tfplan
   op run --env-file=tofu.env -- tofu apply truenas.tfplan
   ```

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
own included, and only the installation below brings the instance back.

The main instance runs with self-update on. When it deploys a change to its own stack, a copy of its
container replaces it. The copy keeps the environment variables and mounts of the container but not
the files that Compose copies into it, so the poll settings are in `POLL_CONFIG` and the secrets
`1pw_token` and `webhook_secret` mount files on the NAS.

The instance replaces itself only when its service, networks, volumes or image change. The path of a
secret file is not part of the service, so after a change of that path the old container stays in
place with the old file. The container is then removed with `docker rm -f doco-cd`, and the playbook
under [Install or Rebuild](#install-or-rebuild) creates it again.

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

### Install or Rebuild

The playbook in [`infra/truenas/ansible/`](../infra/truenas/ansible/) starts the instance on a new
or rebuilt host, and the instance then keeps itself up to date. The playbook creates the dataset
`ssd-data/Doco-CD` with the two secret files, the network `apps` and the volume `doco-cd_data`.
Where no container `doco-cd` exists, it then runs the bootstrap of Doco-CD, which deploys each stack
in `docker/truenas/` once and exits.

The playbook needs the pool `ssd-data`, a running Docker service and an SSH login of the admin
account, which is a member of the groups `builtin_administrators` and `docker`.

1. Copy the secret references once on the workstation. They name the 1Password items, so the copy
   holds no secrets:

   ```bash
   cd infra/truenas/ansible
   cp secrets.env.example secrets.env
   ```

2. Run the playbook, which waits until the instance is healthy:

   ```bash
   op run --env-file=secrets.env -- ansible-playbook playbooks/site.yaml
   ```

3. Check that the job `dococd` in VictoriaMetrics reports the instance.

### Replace a Secret

After a change of the 1Password token or of the webhook secret in 1Password, the same playbook
rewrites the file of the secret and restarts the instance. The relay in the cluster receives a new
webhook secret through its `ExternalSecret`.

### Networks and Volumes

The stacks use these Docker networks and volumes, and each name states its purpose instead of the
default name of Compose:

| Resource        | Type             | Stack          | Purpose                                                                                                                 |
| --------------- | ---------------- | -------------- | ----------------------------------------------------------------------------------------------------------------------- |
| `apps`          | Network `bridge` | `01-traefik`   | Connects Traefik to Doco-CD and the web interfaces of the other stacks. Created during the install, as described above. |
| `traefik_lan`   | Network `ipvlan` | `01-traefik`   | Gives Traefik the address `192.168.20.97` on `br0`.                                                                     |
| `socket-proxy`  | Network `bridge` | `01-traefik`   | Connects Traefik to its socket proxy, without a route out of the host.                                                  |
| `exporters`     | Network `bridge` | `02-exporters` | Publishes smartctl-exporter. node-exporter and cAdvisor use the host network.                                           |
| `doco-cd`       | Network `bridge` | `doco-cd`      | Publishes the metrics port `9120` of Doco-CD.                                                                           |
| `traefik_certs` | Volume           | `01-traefik`   | Holds the ACME account and the certificates of Traefik in `acme.json`.                                                  |
| `doco-cd_data`  | Volume           | `doco-cd`      | Holds the repository cache and the self-update journal, as described above.                                             |

On a new or rebuilt host, Traefik starts with an empty `traefik_certs` and requests the wildcard
certificate again through the DNS challenge of Cloudflare, which takes about 90 seconds.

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
