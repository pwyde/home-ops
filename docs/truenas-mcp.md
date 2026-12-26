# TrueNAS MCP

[TrueNAS MCP][truenas-mcp] is an MCP server through which an AI agent reads the state of TrueNAS,
such as its pools, datasets, shares, apps and alerts. It runs in `ai` from
`kubernetes/apps/ai/truenas-mcp/` with the `app-template` chart.

## Design

- The server speaks MCP only over stdio. [supergateway][supergateway] runs it and serves it as
  Streamable HTTP at `/mcp`, with one server process for each client session. An init container
  copies the installed server from its own image, which Renovate updates.
- Every request carries an API key, as a bearer token or in the `X-API-Key` header. The health
  path `/healthz` needs no key, so the readiness probe checks it, and Gatus expects 401 from
  `/mcp`.
- `readOnly` in the config leaves every tool that changes TrueNAS out of the tool list. The server
  signs in to `nas.wyde.network` with the API key of a TrueNAS user that has only the read-only
  administrator role.
- `resources/config.json` holds the config without a key, and the server reads the key from its
  environment. The init container copies the config to a volume of the server user, because the
  server expects a config file that only its owner may read.
- `truenas-mcp.wyde.network` on `envoy-internal` sends every path to the gateway.

| 1Password item | Field                 | Purpose                                                                               |
| -------------- | --------------------- | ------------------------------------------------------------------------------------- |
| `truenas-mcp`  | `TRUENAS_MCP_API_KEY` | An API key of the TrueNAS user `truenas-mcp` for this server alone.                   |
| `truenas-mcp`  | `TRUENAS_MCP_TOKEN`   | The API key of the clients, a new random value such as `openssl rand -hex 32` prints. |

The server is in early access, and a new minor version can change its config or its tools, so the
release notes of each update are read before the merge.

## Connect an Agent

This command adds the server to Claude Code in the user scope. It reads the API key from
1Password, so the key appears neither on the screen nor in the shell history:

```bash
claude mcp add --transport http -s user truenas https://truenas-mcp.wyde.network/mcp \
  --header "Authorization: Bearer $(op read 'op://Kubernetes/truenas-mcp/TRUENAS_MCP_TOKEN')"
```

[truenas-mcp]: https://github.com/truenas/mcp
[supergateway]: https://github.com/supercorp-ai/supergateway
