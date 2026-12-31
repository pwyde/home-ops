# Docker Compose Stacks

These rules add to the root `AGENTS.md` for everything under `docker/`.

## Deployment Chain

| Component                             | Deployed by                                                                                                            | Compose file                                   |
| ------------------------------------- | ---------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------- |
| `doco-cd`                             | `doco-cd` itself, as the stack `00-doco-cd` that its nested `.doco-cd.yaml` names `doco-cd`, with self-update          | `docker/truenas/00-doco-cd/docker-compose.yml` |
| Each other stack in `docker/truenas/` | `doco-cd`, at each push to `main` through the webhook relay and hourly by poll, through `docker/truenas/.doco-cd.yaml` | `docker/truenas/<stack>/docker-compose.yml`    |

## Stacks

- Auto-discovery treats each directory in `docker/truenas/` as one stack.
- A directory name starts with a number, so that a stack sorts after the stacks that it needs.
- A stack that uses the `apps` network joins it with `external: true`. The playbook in
  `infra/truenas/ansible/` creates it, so that Doco-CD can start on a new host before it deploys
  `01-traefik`.
- A web interface gets Traefik labels with a `Host()` rule on `wyde.network`, the `https`
  entrypoint and TLS, as in `docker/truenas/03-rustfs/docker-compose.yml`.
- Images use the full registry path and a version tag, without a digest.
- A network or volume has a `name` that states its purpose, such as `exporters`. A rename gives it
  a new key and changes the references in the services as well, because Compose keeps a container
  whose service is unchanged on the old resource, and the self-update of `doco-cd` then rolls back.
- A volume that holds data, such as `traefik_certs`, is copied into the new volume before the
  rename is merged, because Docker cannot rename a volume.

## Secrets

A compose file reads a secret as `${VARIABLE}`. The `external_secrets` map in the nested
`.doco-cd.yaml` of the stack resolves each variable from an `op://` reference, and the owner creates
the 1Password field. The root `docker/truenas/.doco-cd.yaml` holds none, because Doco-CD resolves
every inherited reference before it deploys a stack, its own included.

The stack `00-doco-cd` reads its own two secrets from files that the playbook in
`infra/truenas/ansible/` writes. The self-update ignores a changed path of these files, so the owner
then removes the container and runs the playbook again.

## Data Risks

- A change under `docker/truenas/00-doco-cd/` requires confirmation, because a broken Doco-CD
  instance stops every later deployment and needs a manual repair on TrueNAS. The directory is never
  removed, because Doco-CD would then remove its own stack.
- `03-rustfs` serves `s3.wyde.network`, which stores the Kopiur and CloudNativePG backups of the
  cluster, and `01-traefik` routes it. A change to either stack requires confirmation, because a
  failure of either stops every backup.
- The removal or rename of a directory in `docker/truenas/` requires confirmation, because Doco-CD
  deletes the stack of a directory that disappears and creates a new one for a new name.
