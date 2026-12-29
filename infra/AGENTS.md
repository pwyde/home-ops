# Infrastructure

These rules add to the root `AGENTS.md` for everything under `infra/`.

## Layout

Each host has a directory, such as `infra/proxmox/`, with the parts that it needs:

| Directory  | Content                                                                |
| ---------- | ---------------------------------------------------------------------- |
| `ansible/` | Playbooks that configure the operating system and services of the host |
| `tofu/`    | OpenTofu configuration of the settings that the API of the host offers |
| `iso/`     | Answer file and build script of the unattended installation ISO        |

The code describes the host from a fresh installation onward. It holds no step that only repairs
or cleans up the running host, because each reinstall starts from it. Where a step only works in a
fixed order, such as the two passes of OpenTofu, the playbook or the variable that gates it says so.

## How Changes Reach a Host

- Nothing applies `infra/` on a merge: Flux, Doco-CD and tuppr do not read it. After the merge,
  the owner applies the change from the admin workstation with `tofu apply` or `ansible-playbook`,
  each through `op run`.
- Until the owner applies it, `main` and the host differ. `tofu plan` and
  `ansible-playbook site.yaml --check --diff` show the difference, so a pull request states which
  of the two the owner runs after the merge and what they are expected to change.
- An agent runs no command against a host, including `tofu plan`, because each one needs the API
  token or an SSH login of the owner.

## Secrets and Personal Values

- Secrets reach OpenTofu and Ansible only as environment values from `op run`, with the
  `op://` references of `tofu.env` and `secrets.env`, and only the owner runs those commands.
- Personal values, such as e-mail addresses, names and hardware identifiers, are fields of the
  1Password item of the host. `op inject` writes them from `local.yaml.example` to `local.yaml`,
  which Git ignores, and `op run` passes them to OpenTofu as the `TF_VAR_` values of `tofu.env`. A
  new personal value adds its `op://` reference to the `.example` file.
- `terraform.tfstate` and the `*.tfplan` files are encrypted, but they hold API tokens. Git ignores
  them, and an agent never reads, prints, copies or commits them, nor runs `tofu output`,
  `tofu show` or `tofu state`.
- `.terraform.lock.hcl` is committed, because it pins the checksums of the providers.

## Validation

These checks add to the Validation table of the root `AGENTS.md` and run in each host directory
that a change touches. The `Infra` job of `.github/workflows/ci.yaml` and the pre-commit hooks of
`.lefthook.toml` run the same checks.

| Changed files      | Check                                                               |
| ------------------ | ------------------------------------------------------------------- |
| `infra/*/tofu/`    | `tofu fmt -check -diff`                                             |
| `infra/*/tofu/`    | `tofu init -backend=false -lockfile=readonly`, then `tofu validate` |
| `infra/*/ansible/` | `ansible-lint`                                                      |

These checks read no state and contact no host, so they need neither the API token nor the
passphrase of the state. They do not prove that a change applies to the host.

## Data Risks

- A change to the firewall, users, groups, roles, API tokens or permissions in `tofu/` requires
  confirmation, because a wrong value can lock the owner out of the host.
- A change to the network, SSH or boot settings in `ansible/` requires confirmation, because a
  mistake leaves the host reachable only through the remote console of its BMC.
- A change to a backup job, to its retention or to a storage in `tofu/` requires confirmation,
  because retention settings delete backups and a removed storage hides its content.
- `luks.yaml` reformats the partitions of the root pool and runs only once on a fresh
  installation. A change to it or to the role `luks` requires confirmation.
- An agent never runs `tofu destroy`, `tofu apply -replace` or `tofu state rm`.
