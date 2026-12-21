# kritika

[kritika](https://github.com/home-operations/kritika) reviews pull requests on GitHub with a
language model. It posts a summary, inline findings and suggested fixes, and it answers a mention of
its GitHub App in a pull request. It runs in `kritika-system` from
`kubernetes/apps/kritika-system/kritika/` with its upstream chart. The [kritika
documentation][kritika-docs] describes the configuration in full.

## Design

- The service creates a Job and a Secret for each review, so kritika runs in a namespace of its own.
  That namespace enforces the Pod Security level `baseline`, which blocks privileged pods and access
  to the host.
- The ValidatingAdmissionPolicies of the chart limit the Jobs and Secrets that the service can
  create to the form of a runner. Its NetworkPolicies, which the chart renders as Cilium policies,
  allow a runner only DNS and the egress gateway of the service, which reaches the public internet
  and no private address.
- The runners run in the gVisor sandbox through the RuntimeClass `gvisor` from
  `kubernetes/apps/kube-system/gvisor/`, which needs the `siderolabs/gvisor` extension in the
  Talos schematic.
- Reviews use Claude Sonnet through the Anthropic API, with Claude Haiku as the fallback. The same
  models score each review from 0 to 5 and rate the risk of the change. The Anthropic API serves no
  embedding model, so the code search uses `voyageai/voyage-code-4` through OpenRouter.
- The Anthropic API reports no cost, so `pricing` in the provider `anthropic` gives the price of
  each model, from which kritika computes the cost of each review. A model without a row there runs,
  but kritika records its calls as unpriced.
- `.kritika.yaml` in the repository root sends Renovate digest, patch and minor updates to Claude
  Haiku, with Claude Sonnet as the fallback, because Claude Sonnet costs 20 times as much per token.
  A title with `!`, which marks a major update or a minor update of a 0.x version, keeps Claude
  Sonnet, and so do the updates of Talos, Kubernetes, networking, Flux, certificates, secrets,
  PostgreSQL and storage.
- Every review loads the skill `kritika-pr-review` from `.agents/skills/` whole. It names the
  changes that need a closer look and says when a review has read enough, because each step of a
  review sends the whole prompt again. The skills in `.claude/skills/` serve Claude Code alone.
- kritika approves a pull request whose score is 5 and whose risk is `low`. The approval only marks
  the pull request, because the ruleset of `main` requires no approval, as [github.md](github.md)
  describes.
- A pull request from a fork is not reviewed, so that nobody else can spend the model budget.
- The gateway caches downloads in an `emptyDir` of the pod.

## Route and Sign-In

The HTTPRoute of the chart publishes `kritika.wyde.network` on `envoy-external`. The dashboard, the
webhook at `/hooks/github` and the badges of the summary comments are therefore public, and GitHub
can show the badges. Gatus checks `/api/v1/meta`.

- GitHub signs each delivery with the webhook secret, and kritika refuses a delivery without a
  valid signature.
- The dashboard signs in only through GitHub, with the client of the GitHub App. The role mapping
  makes the GitHub user `pwyde` the admin. kritika refuses every other GitHub user, because it
  serves no account of theirs.

## Database

kritika uses its own cluster, `kritika-postgres`, on PostgreSQL 19 from the `cnpg` and
`cnpg/vchord` components, which [cnpg.md](cnpg.md) describes. kritika needs two roles and refuses a
superuser for either:

- The role `kritika` owns the database and runs the migrations. Its connection comes from the Secret
  `kritika-postgres-app`, which CloudNativePG creates.
- The role `kritika_app` serves every other request and owns nothing, so that row-level security
  applies. The `DatabaseRole` in `database/databaserole.yaml` creates it with a password from an
  External Secrets `Password` generator. The ExternalSecret `kritika-postgres-runtime` creates the
  password once, because a new password at every refresh would replace the one of the role.

The `Database` resource creates the extensions `vector` and `vchord`, which only a superuser can
create. Its `vchord` version is the version of the VectorChord image that the `ClusterImageCatalog`
mounts for PostgreSQL 19, the VectorChord fork of PGSTY. Renovate updates the image and the version
together, and the operator then updates the extension. Immich runs on PostgreSQL 18 with another
image, so a change of either image leaves the other application alone.

Barman Cloud backs up the cluster to `s3://cloudnative-pg/kritika/`. `postgres-backup` dumps only
the clusters in `default`, because it reads the superuser Secret of each cluster from its own
namespace. GitHub keeps the reviews that kritika posted, and kritika rebuilds its code index. An
empty database starts with every repository turned off, so the **Repositories** page enables them
again.

## Secrets

| 1Password item | Field                               | Purpose                                             |
| -------------- | ----------------------------------- | --------------------------------------------------- |
| `kritika`      | `KRITIKA_GITHUB_APP_CLIENT_ID`      | The client ID of the GitHub App.                    |
| `kritika`      | `KRITIKA_GITHUB_APP_CLIENT_SECRET`  | The client secret of the GitHub App, for sign-in.   |
| `kritika`      | `KRITIKA_GITHUB_APP_PRIVATE_KEY`    | The private key of the GitHub App, in PEM format.   |
| `kritika`      | `KRITIKA_GITHUB_APP_WEBHOOK_SECRET` | The secret with which GitHub signs each delivery.   |
| `kritika`      | `KRITIKA_CODING_AGENT_MCP_TOKEN`    | The API token of a coding agent, for MCP.           |
| `kritika`      | `KRITIKA_ANTHROPIC_API_KEY`         | The key of the Anthropic service account `kritika`. |
| `openrouter`   | `OPENROUTER_KRITIKA_API_KEY`        | The OpenRouter key of kritika, for the embeddings.  |

The credit balance of the Anthropic account caps the spending on reviews, because the Anthropic API
refuses requests once the credits run out. kritika has an OpenRouter key of its own, so its spending
there stays apart from that of memini. The template of the ExternalSecret takes only the fields
that the service reads, so the token of the coding agent stays in 1Password and out of the cluster.

## Set Up the GitHub App

The App `critical-creature` serves kritika. [github.md](github.md#critical-creature) lists its
settings, permissions and events, and [Secrets](#secrets) lists its fields in 1Password. After the
deployment, the App is installed on the account for the selected repositories. On the dashboard at
`https://kritika.wyde.network`, the admin signs in with GitHub, and the **Repositories** page of the
account enables each repository for reviews. The ruleset of `main` requires the check
`Kritika / Review` that the App reports.

## Connect a Coding Agent

kritika serves a read-only [MCP endpoint][kritika-mcp] at `https://kritika.wyde.network/mcp`. A
coding agent reads the reviews, findings and rules there instead of the comments on GitHub, so
findings no longer need to be copied into the agent. The endpoint changes nothing on GitHub.

1. On the dashboard, **Settings > API tokens** creates a token. Its name states the role instead of
   the agent, such as `coding-agent-workstation`, so that it outlasts a change of agent. The token
   reads only the account of the repositories, and an expiry of 90 days or one year limits how long
   a lost token stays valid. The dashboard shows the value once.
2. The value goes into the field `KRITIKA_CODING_AGENT_MCP_TOKEN` of the 1Password item `kritika`,
   as [Secrets](#secrets) lists.
3. This command adds the endpoint to Claude Code in the user scope, so every repository sees it. It
   reads the token from 1Password, so the token appears neither on the screen nor in the shell
   history:

   ```bash
   claude mcp add --transport http -s user kritika https://kritika.wyde.network/mcp \
     -H "Authorization: Bearer $(op read 'op://Kubernetes/kritika/KRITIKA_CODING_AGENT_MCP_TOKEN')"
   ```

   Another agent connects with the same token, such as Codex with
   `codex mcp add kritika --url <url> --bearer-token-env-var <variable>`.

4. The Claude Code extension of VS Code and VSCodium reads the same configuration as the command
   line. **Developer: Reload Window** in the command palette starts a new session, which loads the
   endpoint, and `/mcp` in the chat then lists `kritika` as connected. `claude mcp list` in a
   terminal shows the same.

The token stops working when it expires. A new token replaces it in 1Password, and
`claude mcp remove -s user kritika` followed by the command above stores the new value, because
Claude Code keeps the value and not the reference.

## Review Workflow

A coding agent with the endpoint takes part in each review round:

1. The agent drafts the change, and the owner applies it, commits, pushes and opens the pull
   request. Before a larger change, the agent can read the rules and the findings that keep coming
   up in the same directory, so that the review raises fewer findings.
2. After the review, the owner asks the agent to check kritika on the pull request. The agent
   confirms that the newest completed review covers the head commit, or reports that a review still
   waits or runs.
3. For each open finding, the agent drafts either a fix as a follow-up commit or a reply, and it
   states which one and why.
4. The owner applies and pushes the fixes. A fixed finding needs no reply, because a later review
   that sees the fix marks it addressed. A reply in the thread of the finding, or
   `@<app> dismiss <reason>` with the name of the GitHub App, answers a finding that stays.
5. The next review starts the round again, until the agent reports no open finding and the check
   `Kritika / Review` passes.

Replies and dismissals stay with the owner, because the endpoint is read-only and the agent holds no
token that writes to GitHub.

## Commands

These commands show the state of kritika, its database and the runner Jobs of the reviews:

```bash
flux get ks -n kritika-system
kubectl -n kritika-system get pods,jobs
kubectl -n kritika-system get databases.postgresql.cnpg.io,databaseroles.postgresql.cnpg.io
```

**Advanced > Recent Deliveries** in the settings of the GitHub App shows each delivery. kritika
answers an accepted delivery with HTTP 202 and a delivery with a wrong signature with HTTP 401.

## Upgrades

kritika is under active development, and its configuration can change between releases. Before the
merge of a Renovate pull request for the chart, its [changelog][kritika-changelog] shows the changes
of every release in between. The chart sets the image of the service and of the runners.

[kritika-docs]: https://kritika.home-operations.com/
[kritika-changelog]: https://github.com/home-operations/kritika/blob/main/CHANGELOG.md
[kritika-mcp]: https://kritika.home-operations.com/mcp/
