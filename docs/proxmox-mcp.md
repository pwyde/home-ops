# Proxmox MCP Server

[Proxmox MCP Server][proxmox-mcp] is an MCP server through which an AI agent reads and changes the
Proxmox VE host, such as its guests, storage, firewall and network. It runs in `ai` from
`kubernetes/apps/ai/proxmox-mcp/` with the `app-template` chart.

## Design

- It serves Streamable HTTP at `/mcp` on port 8811. Every request carries the bearer token of a
  client, which `MCP_AUTH_TOKENS` gives a name and a role. The health path `/healthz` needs no
  token, so the readiness probe checks it, and Gatus expects 401 from `/mcp`.
- It signs in to the Proxmox VE host `<proxmox-host>` with the API token of the user
  `proxmox-mcp@pve` and verifies the certificate of the host against the public certificate
  authorities.
- `PROXMOX_TOOLSETS` loads the API areas of a single host. Ceph and SDN serve clusters, and the
  appliances deploy downloaded images without a dry run, so neither loads.
- `PROXMOX_NO_DELETE`, `PROXMOX_NO_SECRETS` and `PROXMOX_NO_GUEST_EXEC` switch off deletes, new
  credentials and commands inside guests. `PROXMOX_DENY_TOOLS` removes the cluster features, the
  power actions of the node, the stop of its services and the changes to users and permissions.
  `PROXMOX_PROTECTED_VMIDS` keeps a protected VM unchanged.
- The `dry_run` tool returns the request of a change with the current and new values and sends
  nothing, so an agent can show a change before it makes it.
- The audit log writes one line for each change to the log of the pod.
- `proxmox-mcp.wyde.network` on `envoy-internal` sends every path to the server.

| 1Password item | Field                 | Purpose                                                                             |
| -------------- | --------------------- | ----------------------------------------------------------------------------------- |
| `proxmox-mcp`  | `PROXMOX_MCP_API_KEY` | The secret of the API token `proxmox-mcp@pve!mcp`.                                  |
| `proxmox-mcp`  | `PROXMOX_MCP_TOKEN`   | The token of the clients, a new random value such as `openssl rand -hex 32` prints. |

An entry of `PROXMOX_DENY_TOOLS` that matches no tool stops the server, and a major version can
rename tools, so the release notes of each update are read before the merge.

## Proxmox VE Setup

The user, its roles and its API token exist before the first deployment. These commands create
them as `root` on `<proxmox-host>`. The role `ProxmoxMCP` grants what the loaded tools need. The
role `ProxmoxMCPNotifications` grants the changes to the notification targets, which Proxmox VE
checks on `/mapping/notifications`:

```bash
pveum role add ProxmoxMCP --privs \
  "Datastore.Allocate,Datastore.AllocateSpace,Datastore.AllocateTemplate,Datastore.Audit,Mapping.Audit,Mapping.Use,Pool.Allocate,Pool.Audit,SDN.Audit,SDN.Use,Sys.AccessNetwork,Sys.Audit,Sys.Modify,Sys.Syslog,VM.Allocate,VM.Audit,VM.Backup,VM.Clone,VM.Config.CDROM,VM.Config.CPU,VM.Config.Cloudinit,VM.Config.Disk,VM.Config.HWType,VM.Config.Memory,VM.Config.Network,VM.Config.Options,VM.GuestAgent.Audit,VM.PowerMgmt,VM.Snapshot,VM.Snapshot.Rollback"
pveum role add ProxmoxMCPNotifications --privs "Mapping.Audit,Mapping.Modify"
pveum user add proxmox-mcp@pve --comment "MCP server in the Kubernetes cluster"
pveum acl modify / --users proxmox-mcp@pve --roles ProxmoxMCP
pveum acl modify /mapping/notifications --users proxmox-mcp@pve \
  --roles ProxmoxMCPNotifications
pveum user token add proxmox-mcp@pve mcp --privsep 0 \
  --comment "proxmox-mcp in the ai namespace"
```

The user has no password, so it cannot sign in, and `--privsep 0` gives the token the permissions
of the user. The last command prints the secret of the token once, which goes into
`PROXMOX_MCP_API_KEY`. A tool that needs a privilege outside the role gets an error from Proxmox
VE, and the role then gains that privilege with `pveum role modify ProxmoxMCP --append 1 --privs`.

### Privileges

The role `ProxmoxMCP` holds these privileges on `/`:

| Privilege                                                                                        | Purpose                                                                                    |
| ------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------ |
| `Datastore.Allocate`, `Datastore.AllocateSpace`, `Datastore.AllocateTemplate`, `Datastore.Audit` | Storage definitions, volumes, ISO images, templates and backups.                           |
| `Mapping.Audit`, `Mapping.Use`                                                                   | Reading resource mappings and using them in guests, such as a PCI device.                  |
| `Pool.Allocate`, `Pool.Audit`                                                                    | Resource pools.                                                                            |
| `SDN.Audit`, `SDN.Use`                                                                           | Reading the network and attaching guests to a bridge.                                      |
| `Sys.AccessNetwork`                                                                              | Downloading ISO images and templates from a URL.                                           |
| `Sys.Audit`, `Sys.Syslog`                                                                        | Reading the status, the configuration and the logs of the node.                            |
| `Sys.Modify`                                                                                     | Network, firewall, DNS, time, repositories, services, certificates, disks and backup jobs. |
| `VM.Audit`, `VM.Allocate`, `VM.Clone`, `VM.Config.*`, `VM.Backup`                                | Reading, creating, cloning, configuring and backing up guests.                             |
| `VM.PowerMgmt`, `VM.Snapshot`, `VM.Snapshot.Rollback`                                            | Starting and stopping guests and managing their snapshots.                                 |
| `VM.GuestAgent.Audit`                                                                            | Reading the addresses and the operating system of a guest through its agent.               |

`VM.Config.*` stands for `VM.Config.CDROM`, `VM.Config.CPU`, `VM.Config.Cloudinit`,
`VM.Config.Disk`, `VM.Config.HWType`, `VM.Config.Memory`, `VM.Config.Network` and
`VM.Config.Options`. These privileges stay out of the role:

| Privilege                                                                                                         | Grants                                                                                                | In a Cluster                                |
| ----------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------- | ------------------------------------------- |
| `Sys.PowerMgmt`                                                                                                   | Shutting down and rebooting the node.                                                                 | Stays out.                                  |
| `Sys.Console`                                                                                                     | The shell of the node.                                                                                | Needed for HA resources and rules.          |
| `VM.Migrate`                                                                                                      | Moving a guest to another node.                                                                       | Needed for migration.                       |
| `VM.Replicate`                                                                                                    | Replicating the disks of a guest to another node.                                                     | Needed for replication.                     |
| `Sys.Incoming`                                                                                                    | Receiving a guest from another cluster.                                                               | Needed only for migration between clusters. |
| `SDN.Allocate`                                                                                                    | Changing SDN zones and VNets.                                                                         | Needed for SDN.                             |
| `VM.Console`                                                                                                      | The console of a guest.                                                                               | Stays out.                                  |
| `VM.GuestAgent.Unrestricted`, `VM.GuestAgent.FileRead`, `VM.GuestAgent.FileWrite`, `VM.GuestAgent.FileSystemMgmt` | Commands and files inside a guest.                                                                    | Stays out.                                  |
| `Mapping.Modify`                                                                                                  | Changing resource mappings, which `ProxmoxMCPNotifications` grants only for the notification targets. | Stays out.                                  |
| `User.Modify`, `Group.Allocate`, `Realm.Allocate`, `Realm.AllocateUser`, `Permissions.Modify`                     | Users, groups, realms and permissions.                                                                | Stays out.                                  |

Ceph needs no further privilege, because `Sys.Modify` and `Sys.Audit` cover it. A cluster also
adds `ceph` and `sdn` to `PROXMOX_TOOLSETS` and removes the HA, replication and migration tools
from `PROXMOX_DENY_TOOLS`.

## Connect an Agent

This command adds the server to Claude Code in the user scope. It reads the bearer token from
1Password, so the token appears neither on the screen nor in the shell history:

```bash
claude mcp add --transport http -s user proxmox https://proxmox-mcp.wyde.network/mcp \
  --header "Authorization: Bearer $(op read 'op://Kubernetes/proxmox-mcp/PROXMOX_MCP_TOKEN')"
```

[proxmox-mcp]: https://github.com/ry-ops/proxmox-mcp-server
