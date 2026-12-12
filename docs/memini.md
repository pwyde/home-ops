# memini

[memini](https://github.com/eleboucher/memini) is a shared memory for AI agents. An agent stores and
recalls memories through its MCP endpoint or its REST API, so that what one session learns is still
known in the next session, in another repository or in another agent. It runs in `ai` from
`kubernetes/apps/ai/memini/` with its official chart.

## Purpose

An agent starts each session without the context of earlier sessions. memini keeps the knowledge
that the repository does not record, and the agent recalls it when it becomes relevant:

- decisions and their reasons, such as an alternative that the owner declined;
- preferences and corrections of the owner, which apply to every later session;
- conventions, quirks of the environment and commands that are not obvious;
- the state of work that spans several sessions, as a handoff for the next session.

memini does not replace the repository. Git, the manifests and `docs/` remain the source of truth,
and the `AGENTS.md` files take precedence over a recalled memory. A memory therefore holds nothing
that the repository already records, no task progress that only matters to one session and no secret
or credential.

## Concepts

- **Namespace:** each memory lives in exactly one namespace, a path such as `owner/repo`. A recall
  also reads the ancestors of its namespace, the personal namespace of the key and the namespaces
  that a link adds, so shared knowledge sits higher in the tree.
- **Tier:** `working` and `episodic` hold short-lived observations and summaries of sessions, which
  expire. `semantic` holds durable facts and `procedural` durable instructions, which do not expire.
  From ancestors, the personal namespace and links, a recall reads only these two durable tiers.
- **Visibility:** a write lands in the namespace of the session by default. `personal` sends a
  durable memory to the personal namespace of the key, and the name of an ancestor sends it up the
  tree.
- **Briefing:** a session opens with a briefing of pinned memories, durable facts, procedures and
  recent activity. Its `Scope:` line shows the namespaces that the session reads.
- **Handoff:** a longer prompt that one session leaves for the next. The briefing shows a pointer to
  it, and recall never returns it.

The [glossary][memini-glossary], [tiers][memini-tiers] and [scopes][memini-scopes] describe these
concepts in full.

## Design

- The chart runs memini as a Deployment and pins the image digest of its release, so a chart
  update also updates memini. It adds the dashboard `memini` and the alerts `MeminiRecallDegraded`
  and `MeminiEmbedErrors`.
- memini keeps its memories in its own cluster, `memini-postgres`, on PostgreSQL 19 from the `cnpg`
  and `cnpg/vchord` components, which [cnpg.md](cnpg.md) describes. The `Database` resource in
  `database/database.yaml` creates the extensions `vector` and `vchord`, which only a superuser can
  create, and memini reads its connection from the Secret `memini-postgres-app`.
- It computes embeddings with the model `openai/text-embedding-3-small` through OpenRouter.
  `MEMINI_EMBED_DIMS` must match the model, because memini does not refuse a wrong dimension but
  corrupts the store.
- `MEMINI_API_KEY` is the admin key, and every request needs a key. The web interface signs in with
  a key, and each agent uses a named key of its own, as [API keys][memini-keys] describes.
- `MEMINI_CLIENT_DEFAULTS` sets `namespace_scope` to `owner_tree`, so a client that derives the
  namespace from the Git remote uses `owner/repo`, and `owner` becomes an ancestor of every
  repository of that owner.
- `memini.wyde.network` on `envoy-internal` sends `/mcp` and `/v1` to the API on port 8080 and
  every other path to the web interface on port 8081. Gatus checks only the web interface. The
  metrics on port 9090 stay inside the cluster.

| 1Password item | Field                 | Purpose                                      |
| -------------- | --------------------- | -------------------------------------------- |
| `memini`       | `MEMINI_API_KEY`      | The admin key, a new random value.           |
| `memini`       | `CLAUDE_CODE_API_KEY` | The named key of Claude Code.                |
| `openrouter`   | `OPENROUTER_API_KEY`  | The OpenRouter key, which kritika also uses. |

## Connect an Agent

This command adds memini to Claude Code as an MCP server in the user scope. It reads the named key
from 1Password, so the key appears neither on the screen nor in the shell history:

```bash
claude mcp add --transport http -s user memini https://memini.wyde.network/mcp \
  --header "Authorization: Bearer $(op read 'op://Kubernetes/memini/CLAUDE_CODE_API_KEY')"
```

The memini plugin for Claude Code adds hooks that recall memories at the start of a session and
before each prompt and that save a summary of each session. It reads the server from
`MEMINI_BASE_URL` and the key from `MEMINI_API_KEY` in the environment of the agent. These commands
in Claude Code install it:

```text
/plugin marketplace add eleboucher/memini
/plugin install memini
```

Other agents that support MCP, such as Codex, Cursor or opencode, connect to the same endpoint with
a named key of their own, as the [README][memini-readme] of memini describes.

## Use Across Repositories

Each repository keeps its memories in a namespace of its own, so that the memories of one
repository do not appear in another. Knowledge that applies to several repositories sits higher in
the tree:

| Knowledge                                       | Namespace                                                       |
| ----------------------------------------------- | --------------------------------------------------------------- |
| A decision or convention of one repository      | The namespace of the repository, the default.                   |
| A convention for every repository of one owner  | The ancestor `owner`, through `visibility`.                     |
| A preference of the owner that applies anywhere | The personal namespace of the key, through `visibility`.        |
| Knowledge of a sibling repository               | A link from one namespace to the other, with `memini link add`. |

A repository gets its namespace in one of two ways:

- **Header:** a second MCP entry in the local scope of the repository sends `X-Memini-Namespace`
  with a fixed name. This repository uses that entry:

  ```bash
  claude mcp add --transport http -s local memini https://memini.wyde.network/mcp \
    --header "Authorization: Bearer $(op read 'op://Kubernetes/memini/CLAUDE_CODE_API_KEY')" \
    --header "X-Memini-Namespace: <namespace>"
  ```

- **Derivation:** without a header, the plugin derives `owner/repo` from the Git remote, and
  `/memini:namespace` pins another name for the repository on the server.

A repository uses one of the two ways only, because two names for the same repository split its
memories between two namespaces. The `Scope:` line of the briefing, `/memini:status` in the plugin
and the view **Read set** in the web interface show which namespaces a session reads.

## Standard Operations

The commands with `kubectl exec` run the CLI in the pod against the live store, so a command that
changes keys or namespaces is a live change.

### Store, Correct and Remove Memories

An agent stores a memory with `memory_remember`, finds it with `memory_recall` and changes or
removes it with `memory_update` and `memory_forget`. A correction replaces the wrong memory instead
of adding a second one, so that recall does not return both. The tag `pinned` shows a memory in
every briefing, which suits a standing rule. The views **Browse** and **Search** of the web
interface show, edit and delete the same memories, and **Activity** shows which key read or wrote
what.

### Manage API Keys

A named key identifies an agent, and its home binding sets the personal namespace of that agent.
The secret of a new or rotated key appears only once, so it goes straight into a field of the
1Password item `memini`:

```bash
kubectl -n ai exec deploy/memini -c main -- memini key ls
kubectl -n ai exec deploy/memini -c main -- memini key add <name> --home personal/<name>
kubectl -n ai exec deploy/memini -c main -- memini key rm <name>
```

`memini key add` with the name of an existing key rotates its secret and keeps its bindings. The
view **Keys** of the web interface does the same with the admin key.

### Inspect and Repair Namespaces

A namespace exists as long as a memory carries it, so a namespace with a typing error appears as a
separate namespace. `memini namespace list` lists the namespaces with their counts, and
`memini namespace move <from> <to>` moves every memory of one namespace into another:

```bash
kubectl -n ai exec deploy/memini -c main -- memini namespace list
kubectl -n ai exec deploy/memini -c main -- memini namespace move <from> <to>
```

`memini doctor` diagnoses a mismatch between the namespaces of the hooks and of the MCP tools.

### Maintenance

memini expires short-lived memories, promotes memories that agents recall often and demotes durable
memories that nobody recalls. The view **Health** of the web interface runs `fsck`, which removes
expired memories, and `dedup`, which merges near-duplicates after a dry run. Neither runs on its
own.

### Back Up and Restore

The pods of memini hold no state, so the backups of `memini-postgres` that [cnpg.md](cnpg.md)
describes cover every memory, key and link. `memini export` writes the memories as portable JSON
without vectors, and `memini import` loads such a file into another store and embeds it again, as
[Import and export][memini-import-export] describes.

## Change the Embedding Model

memini records the model of its vectors and refuses to start with another model. A change of
`MEMINI_EMBED_MODEL` therefore also sets `MEMINI_REEMBED_ON_MODEL_CHANGE: true`, with which memini
embeds every memory again when it starts, and a later change removes that variable. A new dimension
needs a new store, which `memini export` and `memini import` fill, as [Solo laptop][memini-solo]
describes.

[memini-glossary]: https://github.com/eleboucher/memini/blob/main/docs/glossary.md
[memini-import-export]: https://github.com/eleboucher/memini/blob/main/docs/operations/import-export.md
[memini-keys]: https://github.com/eleboucher/memini/blob/main/docs/api-keys.md
[memini-readme]: https://github.com/eleboucher/memini/blob/main/README.md
[memini-scopes]: https://github.com/eleboucher/memini/blob/main/docs/scopes.md
[memini-solo]: https://github.com/eleboucher/memini/blob/main/docs/guides/solo-laptop.md
[memini-tiers]: https://github.com/eleboucher/memini/blob/main/docs/tiers.md
