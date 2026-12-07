# kritika

[kritika](https://github.com/home-operations/kritika) reviews pull requests on GitHub with a
language model. It posts a summary, inline findings and suggested fixes, and it answers a mention of
its GitHub App in a pull request. It runs in `kritika-system` from
`kubernetes/apps/kritika-system/kritika/` with its upstream chart. The [kritika
documentation][kritika-docs] describes the configuration in full.

## Design

- The service creates a Job and a Secret for each review, and its Role reaches every Secret in its
  namespace, so kritika runs in a namespace of its own. That namespace enforces the Pod Security
  level `baseline`, which blocks privileged pods and access to the host, because the cluster
  enforces no level elsewhere.
- The ValidatingAdmissionPolicies of the chart limit the Jobs and Secrets that the service can
  create to the form of a runner. Its NetworkPolicies, which the chart renders as Cilium policies,
  allow a runner only DNS and the egress gateway of the service, which reaches the public internet
  and no private address.
- Cilium drops the reply of a Service backend on the same node as a new flow, because the cluster
  combines netkit, endpoint routes and host-namespace socket load balancing
  ([cilium/cilium#47913][cilium-47913]). `app/ciliumnetworkpolicy.yaml` therefore lets in the
  replies of DNS, the database and the API server to the service, and of DNS and the service to the
  runners. It can go once a Cilium release fixes the issue.
- The runners have no sandboxed runtime such as gVisor, which needs a Talos system extension and a
  reboot of the node.
- Reviews use the OpenRouter alias of GPT Sol, with Claude Opus as the fallback. Claude Sonnet, with
  GPT Sol as the fallback, scores each review from 0 to 5 and rates the risk of the change, so a
  model of another vendor checks the review. The code search uses the embedding model
  `voyageai/voyage-code-4`.
- kritika approves a pull request whose score is 5 and whose risk is `low`. The approval only marks
  the pull request, because the ruleset of `main` requires no approval, as [github.md](github.md)
  describes.
- A pull request from a fork is not reviewed, so that nobody else can spend the model budget.
- The gateway caches downloads in an `emptyDir` of the pod.

## Route and Sign-In

The HTTPRoute of the chart publishes `kritika.wyde.network` on `envoy-external`. The dashboard, the
webhook at `/hooks/github` and the badges of the summary comments are therefore public, and GitHub
can show the badges. Gatus checks `/api/v1/meta`, which answers without a sign-in.

- GitHub signs each delivery with the webhook secret, and kritika refuses a delivery without a
  valid signature.
- The dashboard signs in only through GitHub, with the client of the GitHub App. The role mapping
  makes the GitHub user `pwyde` the admin. kritika refuses every other GitHub user, because it
  serves no account of theirs.
- The dashboard has no admin password. Behind Envoy, every client reaches kritika from the same
  address, so ten wrong passwords from anyone would lock every client out for 15 minutes.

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
mounts for PostgreSQL 19, the fork of PGSTY. Renovate updates the image and the version together,
and the operator then updates the extension. Immich runs on PostgreSQL 18 with another image, so a
change of either image leaves the other application alone.

Barman Cloud backs up the cluster to `s3://cloudnative-pg/kritika/`. `postgres-backup` dumps only
the clusters in `default`, because it reads the superuser Secret of each cluster from its own
namespace. GitHub keeps the reviews that kritika posted, and kritika rebuilds its code index. An
empty database starts with every repository turned off, so the **Repositories** page enables them
again.

## Secrets

| 1Password item | Field                               | Purpose                                           |
| -------------- | ----------------------------------- | ------------------------------------------------- |
| `kritika`      | `KRITIKA_GITHUB_APP_CLIENT_ID`      | The client ID of the GitHub App.                  |
| `kritika`      | `KRITIKA_GITHUB_APP_CLIENT_SECRET`  | The client secret of the GitHub App, for sign-in. |
| `kritika`      | `KRITIKA_GITHUB_APP_PRIVATE_KEY`    | The private key of the GitHub App, in PEM format. |
| `kritika`      | `KRITIKA_GITHUB_APP_WEBHOOK_SECRET` | The secret with which GitHub signs each delivery. |
| `openrouter`   | `OPENROUTER_API_KEY`                | The OpenRouter key, which memini also uses.       |

A credit limit on the OpenRouter key caps the spending of both applications.

## Set Up the GitHub App

The App is created under **Settings > Developer settings > GitHub Apps** of the account that
`config.apps.github.accounts` names:

1. Set the homepage URL to `https://kritika.wyde.network` and the webhook URL to
   `https://kritika.wyde.network/hooks/github`, with `KRITIKA_GITHUB_APP_WEBHOOK_SECRET` as the
   webhook secret.
2. Under **Identifying and authorizing users**, set the **Redirect URI** to
   `https://kritika.wyde.network/auth/callback/github`. **Request user authorization (OAuth) during
   installation** and **Enable Device Flow** stay off.
3. Grant the permissions in the table below, and subscribe to the events **Pull request**, **Pull
   request review comment**, **Pull request review thread**, **Issue comment**, **Push** and
   **Repository**.
4. Allow the installation only on this account, so that the App stays private.
5. Save the client ID in `KRITIKA_GITHUB_APP_CLIENT_ID`. Generate a client secret and save it in
   `KRITIKA_GITHUB_APP_CLIENT_SECRET`. Generate a private key, save it in
   `KRITIKA_GITHUB_APP_PRIVATE_KEY` and delete the downloaded file.

| Permission      | Access         | Reason                                                    |
| --------------- | -------------- | --------------------------------------------------------- |
| Contents        | Read-only      | Write access lets the App resolve threads and push fixes. |
| Metadata        | Read-only      | GitHub requires it.                                       |
| Pull requests   | Read and write | kritika posts its reviews and answers.                    |
| Issues          | Read-only      | Write access only adds reactions to comments.             |
| Commit statuses | Read and write | kritika reports the state of a review on the commit.      |

After the deployment, the App is installed on the account for the selected repositories. On the
dashboard at `https://kritika.wyde.network`, the admin signs in with GitHub, and the
**Repositories** page of the account enables each repository for reviews. The ruleset of `main`
requires the check `Kritika / Review` that the App reports, as [github.md](github.md) describes.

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

[cilium-47913]: https://github.com/cilium/cilium/issues/47913
[kritika-docs]: https://kritika.home-operations.com/
[kritika-changelog]: https://github.com/home-operations/kritika/blob/main/CHANGELOG.md
