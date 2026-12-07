# memini

[memini](https://github.com/eleboucher/memini) is a shared memory for AI agents. An agent stores and
recalls memories through its MCP endpoint or its REST API. It runs in `default` from
`kubernetes/apps/default/memini/` with its official chart.

## Design

- The chart runs memini as a StatefulSet and pins the image digest of its release, so a chart
  update also updates memini. It adds the dashboard `memini` and the alerts `MeminiRecallDegraded`
  and `MeminiEmbedErrors`.
- memini keeps its memories in the SQLite database `/data/memini.db` on its `kopiur/backup` volume,
  which UID and GID 65532 own.
- It computes embeddings with the model `openai/text-embedding-3-small` through OpenRouter.
  `MEMINI_EMBED_DIMS` must match the model, because memini does not refuse a wrong dimension but
  corrupts the store.
- `MEMINI_API_KEY` is the admin key. Without it, memini accepts every request. The web interface
  signs in with a key, and the `memini key` command creates a named key for each agent, as
  [API keys][memini-keys] describes.
- `memini.wyde.network` on `envoy-internal` sends `/mcp` and `/v1` to the API on port 8080 and
  every other path to the web interface on port 8081. Gatus checks only the web interface. The
  metrics on port 9090 need no key and stay inside the cluster.

| 1Password item | Field                | Purpose                                      |
| -------------- | -------------------- | -------------------------------------------- |
| `memini`       | `MEMINI_API_KEY`     | The admin key, a new random value.           |
| `openrouter`   | `OPENROUTER_API_KEY` | The OpenRouter key, which kritika also uses. |

## Connect an Agent

This command adds memini to Claude Code as an MCP server with the admin key or a named key:

```bash
claude mcp add --transport http memini https://memini.wyde.network/mcp \
  --header "Authorization: Bearer <key>"
```

The memini plugin for Claude Code adds hooks that store and recall memories during a session. It
reads the server from `MEMINI_BASE_URL` and the key from `MEMINI_API_KEY` in the environment of the
agent. These commands in Claude Code install it:

```text
/plugin marketplace add eleboucher/memini
/plugin install memini
```

## Change the Embedding Model

memini records the model of its vectors and refuses to start with another model. A change of
`MEMINI_EMBED_MODEL` therefore also sets `MEMINI_REEMBED_ON_MODEL_CHANGE: true`, with which memini
embeds every memory again when it starts, and a later change removes that variable. A new dimension
needs a new store, which `memini export` and `memini import` fill, as [Solo laptop][memini-solo]
describes.

[memini-keys]: https://github.com/eleboucher/memini/blob/main/docs/api-keys.md
[memini-solo]: https://github.com/eleboucher/memini/blob/main/docs/guides/solo-laptop.md
