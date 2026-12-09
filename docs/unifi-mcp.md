# unifi-mcp

[unifi-network-mcp][unifi-mcp] is an MCP server through which an AI agent reads and changes the
UniFi network. It runs in `ai` from `kubernetes/apps/ai/unifi-mcp/` with the `app-template` chart.

## Design

- It signs in to the UniFi console `unifi.wyde.network` with a local UniFi account for most tools
  and uses its own API key for the tools of the Integration API. It verifies the certificate of the
  console, as unpoller does.
- It serves Streamable HTTP at `/mcp` on port 3000, and every request carries the bearer token
  `UNIFI_MCP_HTTP_AUTH_TOKEN`. `UNIFI_MCP_ALLOWED_HOSTS` lists the hostnames that it accepts in the
  `Host` header.
- A tool that changes the network first returns a preview with a `preview_token`. It runs only when
  the agent repeats the call with the same arguments, `confirm=true` and that token, because
  `UNIFI_NETWORK_REQUIRE_PREVIEW_TOKEN` is `true`.
- `UNIFI_POLICY_NETWORK_DELETE: false` refuses every delete, such as that of a WLAN, a network or a
  firewall rule. The tools that erase data, such as the deletion of a backup or the forgetting of a
  client, also stay off. A [permission variable][unifi-mcp-permissions] of a category, such as
  `UNIFI_POLICY_NETWORK_WLANS_DELETE`, overrides the server-wide one.
- `unifi-mcp.wyde.network` on `envoy-internal` sends every path to the server. The server has no
  health path without the token, so the probes check the TCP port and Gatus expects 401 from
  `/mcp`.

| 1Password item | Field                | Purpose                                                                                                                               |
| -------------- | -------------------- | ------------------------------------------------------------------------------------------------------------------------------------- |
| `unifi-mcp`    | `UNIFI_MCP_API_KEY`  | An API key of the UniFi console for unifi-mcp alone.                                                                                  |
| `unifi-mcp`    | `UNIFI_MCP_USERNAME` | A local account on the UniFi console, not a UI.com account and without MFA.                                                           |
| `unifi-mcp`    | `UNIFI_MCP_PASSWORD` | The password of that account.                                                                                                         |
| `unifi-mcp`    | `UNIFI_MCP_TOKEN`    | The bearer token, a new random value of at least 32 printable ASCII characters without spaces, such as `openssl rand -hex 32` prints. |

The server does not start with a shorter token.

## Connect an Agent

This entry in the `.mcp.json` of a project adds the server to Claude Code. Claude Code reads the
token from the variable `UNIFI_MCP_TOKEN` in its environment, which holds the field
`UNIFI_MCP_TOKEN` of the item `unifi-mcp`, so the configuration contains no token:

```json
{
  "mcpServers": {
    "unifi": {
      "type": "http",
      "url": "https://unifi-mcp.wyde.network/mcp",
      "headers": {
        "Authorization": "Bearer ${UNIFI_MCP_TOKEN}"
      }
    }
  }
}
```

[unifi-mcp]: https://github.com/sirkirby/unifi-network-mcp
[unifi-mcp-permissions]: https://github.com/sirkirby/unifi-network-mcp/blob/main/apps/network/docs/permissions.md
