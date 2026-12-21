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
- `MEMINI_DISTILL_ON_WRITE` is `false`, so memini keeps the turn captures of the plugin but builds
  no facts from them at write time. Without an LLM, that extraction stored copies of agent replies
  and prompts as permanent facts. Promotion of often recalled captures still runs:
  `MEMINI_EXTRACT_STRICT` makes its heuristic extractor stricter, and
  `MEMINI_PROMOTE_WHOLE_MAX_CHARS` set to `0` stops it from storing a short capture verbatim as a
  fact.
- `memini.wyde.network` on `envoy-internal` sends `/mcp` and `/v1` to the API on port 8080 and
  every other path to the web interface on port 8081. Gatus checks only the web interface. The
  metrics on port 9090 stay inside the cluster.

| 1Password item | Field                       | Purpose                                           |
| -------------- | --------------------------- | ------------------------------------------------- |
| `memini`       | `MEMINI_API_KEY`            | The admin key, a new random value.                |
| `memini`       | `CLAUDE_CODE_API_KEY`       | The named key of Claude Code.                     |
| `openrouter`   | `OPENROUTER_MEMINI_API_KEY` | The OpenRouter key of memini, for the embeddings. |

## Connect Claude Code

Claude Code connects through the memini plugin. The plugin registers the MCP server and adds hooks
that recall memories at the start of a session and before each prompt and that save a summary of
each session. The command-line client and the extension for VS Code or VSCodium read the same
configuration directory, `~/.claude` or the one in `CLAUDE_CONFIG_DIR`, so one setup serves both,
as long as the editor starts with the same `CLAUDE_CONFIG_DIR` as the shell.

1. Remove every memini MCP entry that was added by hand, with `claude mcp remove memini -s user`
   and with `-s local` in each repository that has one. Claude Code skips the server of the plugin
   while another entry points at the same URL and reports `MCP server "memini" skipped`.
2. Set the server in the user settings of Claude Code, `settings.json` in the configuration
   directory. Without it, the plugin connects to `http://localhost:8080` and fails:

   ```json
   {
     "env": {
       "MEMINI_BASE_URL": "https://memini.wyde.network"
     }
   }
   ```

3. Install the plugin with these commands in Claude Code:

   ```text
   /plugin marketplace add eleboucher/memini
   /plugin install memini
   ```

4. Open `/plugin`, select memini, choose **Configure options** and enter the value of
   `CLAUDE_CODE_API_KEY` in the field **memini API key**. Claude Code keeps it in its secure
   storage. The admin key does not belong there, because the plugin only reads and writes memories.
5. Start a new session. Its briefing shows the line `Scope: pwyde/home-ops ← personal/<name>`, and
   `claude mcp list` shows `plugin:memini:memini` as connected.

### How the Plugin Uses the Key

- The hooks receive the key from the plugin option. `MEMINI_API_KEY` in the environment takes
  precedence over the option, so the workstation does not set it.
- Claude Code starts the MCP header helper of a plugin without the environment of the session. The
  hook at the start of a session therefore copies the key into `~/.config/memini/credentials`, with
  mode `0600` and one entry per server URL, and the helper reads it there. The MCP tools thus work
  only after a session has started against that URL, and a new key takes effect in the next
  session.
- `/memini:status` and `/memini:namespace` run their scripts through the shell tool, which receives
  no key. They therefore report `server unreachable`, an unset `api_key` and the local name
  `home-ops`, while the hooks and the MCP tools work. The briefing and `claude mcp list` show the
  real state.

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

The server derives the namespace of a repository from its Git remote as `owner/repo`, so this
repository uses `pwyde/home-ops` on every workstation and in every client. A repository therefore
sets no namespace of its own: no `X-Memini-Namespace` header, no `MEMINI_NAMESPACE` and no pin. A
pin with `/memini:namespace` suits only a directory without a Git remote. A second name for the
same repository splits its memories between two namespaces, so that a recall in one misses the
other. An earlier MCP entry with a fixed header did that, and a namespace move merged the two
namespaces again.

The key decides the rest:

- The home namespace of the key, `personal/<name>`, is the personal namespace. Every recall reads
  it, and a memory with `visibility: personal` lands there.
- The default namespace of the key stays empty. The server uses it only where it derives no name,
  and the derivation from the Git remote takes precedence.
- The key of Claude Code is neither an admin key nor read-only, because it writes memories but
  manages no keys.

The `Scope:` line of the briefing and the view **Read set** in the web interface show which
namespaces a session reads.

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
`memini namespace move` moves every memory of one namespace into another, after a dry run:

```bash
kubectl -n ai exec deploy/memini -c main -- memini namespace list
kubectl -n ai exec deploy/memini -c main -- \
  memini namespace move --from <from> --to <to> --dry-run
kubectl -n ai exec deploy/memini -c main -- \
  memini namespace move --from <from> --to <to>
```

The view **Namespaces** of the web interface does the same with the admin key, through the drawer
of a namespace, with a dry run first.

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
