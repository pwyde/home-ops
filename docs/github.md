# GitHub

[GitHub](https://github.com/) hosts this repository and runs its workflows. Its webhooks tell Flux
and Doco-CD about each push. This document describes the workflows, the settings of the repository,
its GitHub Apps, its webhooks and the credentials that they use.

## Workflows

| Workflow           | File                                | Runs                                                              | What it does                                                                                                                                |
| ------------------ | ----------------------------------- | ----------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------- |
| CI                 | `.github/workflows/ci.yaml`         | On a push to `main`, on every pull request and by hand            | Renders the Flux tree, validates the Talos configuration, pulls new images onto the node, audits the workflows and reports `Build Success`. |
| Labeler            | `.github/workflows/labeler.yaml`    | On a pull request to `main` and by hand                           | Labels the pull request by the paths in `.github/labeler.yaml`.                                                                             |
| Label Sync         | `.github/workflows/label-sync.yaml` | Daily, on a change to `.github/labels.yaml` and by hand           | Makes the labels of the repository match `.github/labels.yaml`.                                                                             |
| Pull Request Title | `.github/workflows/pr-title.yaml`   | On a pull request to `main` and when its title changes            | Checks that the title follows `type[(scope)][!]: subject`.                                                                                  |
| Renovate           | `.github/workflows/renovate.yaml`   | Hourly at minute 20, on a change to its configuration and by hand | Runs Renovate, which opens the update pull requests.                                                                                        |

### CI

- **Image Pull - Extract Images** lists the images that a pull request adds, with `flate diff
  images`.
- **Image Pull - Pull Images** pulls each of these images onto `k8s-1` with `talosctl image pull`,
  so that the deployment after the merge does not wait for the download. It runs on the
  self-hosted runner `home-ops-runner`, and only for a pull request from a branch of this
  repository.
- **Flate** renders every Flux Kustomization and HelmRelease in `kubernetes/apps` with
  `flate test`, so that a change that breaks a render fails the pull request. It reports a suspended
  Kustomization or HelmRelease as skipped instead of rendering it. It runs on a runner of GitHub and
  needs no secret.
- **Talos** validates the configuration of every node with `mise run //talos:validate`, which uses a
  generated secrets bundle, so that a template change that breaks the configuration fails the pull
  request. It installs `talosctl` at the version of `TALOS_VERSION` in the workflow, runs on a
  runner of GitHub and needs no secret.
- **Zizmor** audits the workflows.
- **Build Success** fails when any other job failed or was cancelled. The ruleset of `main`
  requires this check.

A change to a job that runs on the runner requires confirmation, as the root `AGENTS.md` states.
Its manifests live in `kubernetes/apps/actions-runner-system/actions-runner-controller/runners/`.
The runner starts a pod only when a job arrives, and the `CiliumNetworkPolicy` `home-ops-runner`
lets the pod reach no private address except the cluster and `k8s-1`.

### Label Sync

Label Sync deletes every label that `.github/labels.yaml` does not list. Its job grants the
`GITHUB_TOKEN` the permission `issues: write` itself, so the default workflow permissions of the
repository stay read-only.

### Pull Request Title

A squash merge makes the title of a pull request the subject on `main`, as [Pull Request
Settings](#pull-request-settings) describes. The job **Pull Request Title** therefore fails on a
title that does not follow `type[(scope)][!]: subject` with a type from the root `AGENTS.md`. It
checks only this form, not the other rules for the first line. The workflow runs again when the
title changes, because CI does not, and the ruleset of `main` requires the check.

## Ruleset

The ruleset `Main` under **Settings > Rules > Rulesets** protects the default branch:

| Setting                                          | Value                                                                                                              |
| ------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------ |
| Enforcement status                               | Active                                                                                                             |
| Target branches                                  | Default branch                                                                                                     |
| Bypass list                                      | **Repository admin** and the App `deploy-demon`, both **Always allow**                                             |
| Restrict deletions                               | On                                                                                                                 |
| Block force pushes                               | On                                                                                                                 |
| Require status checks to pass                    | `Build Success` and `Pull Request Title` from **GitHub Actions** and `Kritika / Review` from **critical-creature** |
| Require branches to be up to date before merging | Off                                                                                                                |

- kritika reports `Kritika / Review` when a review completes, as [kritika.md](kritika.md)
  describes. The source of the check is the App, so that no other workflow or App can report it. A
  pull request waits for every required check, including one that Renovate merges on its own.
- Renovate runs as the App `deploy-demon` and merges the Grafana dashboard updates into `main`
  directly, which needs the bypass. kritika reviews only pull requests, so these updates cost no
  review.
- The owner commits the changes that the root `AGENTS.md` lists, which deploy nothing or change only
  alerts, dashboards or a raised memory limit or request, directly to `main` through the bypass of
  the role Repository admin, because a review by kritika costs money.
- A pull request that kritika does not review, such as one from a fork, or one that was open before
  kritika, gets no `Kritika / Review`. A comment `@critical-creature review` asks for a review, or
  an admin merges it through the bypass.
- No rule requires an approval, so the approval of kritika only marks a pull request.
- Branches need not be up to date, because Renovate rebases its own branches and a rebase of every
  other open pull request would only repeat its checks and its review.
- Every commit on `main` is signed: the owner signs with GPG, and GitHub signs merges and the
  commits that Renovate creates.

## Pull Request Settings

**Settings > General > Pull Requests** sets how a pull request merges:

| Setting                            | Value                                                                    |
| ---------------------------------- | ------------------------------------------------------------------------ |
| Allow merge commits                | Off                                                                      |
| Allow squash merging               | On, with the default message from the pull request title and description |
| Allow rebase merging               | Off                                                                      |
| Allow auto-merge                   | On                                                                       |
| Automatically delete head branches | On                                                                       |

Each pull request lands on `main` as one commit. Its subject is the title of the pull request, with
its number appended, and its body is the description, so the job **Pull Request Title** checks the
subject before the merge. GitHub fills the description of a pull request with one commit from the
body of that commit. The merge dialog still allows an edit of the message.

## Actions Settings

**Settings > Actions > General** sets how workflows run:

| Setting                                                            | Value                                                 |
| ------------------------------------------------------------------ | ----------------------------------------------------- |
| Approval for running fork pull request workflows from contributors | **Require approval for all external contributors**    |
| Workflow permissions                                               | **Read repository contents and packages permissions** |
| Allow GitHub Actions to create and approve pull requests           | Off                                                   |

The owner reads the changed workflows of a pull request from a fork before approving its run.

## GitHub Apps

The Apps live under **Settings > Developer settings > GitHub Apps** of the account `pwyde`. Each is
private, because **Where can this GitHub App be installed?** is **Only on this account**, and each
has the permission **Metadata: Read-only**, which GitHub requires.

| App                 | Used by              | 1Password item   | Webhook                                     |
| ------------------- | -------------------- | ---------------- | ------------------------------------------- |
| `deploy-demon`      | Renovate and Labeler | `github-bot`     | None                                        |
| `critical-creature` | kritika              | `kritika`        | `https://kritika.wyde.network/hooks/github` |
| `black-mass-runner` | `home-ops-runner`    | `actions-runner` | None                                        |

The self-hosted runner `home-ops-runner` registers with `black-mass-runner`, which has the
permission **Administration: Read and write** on this repository only. The 1Password item holds its
App ID, installation ID and private key.

### deploy-demon

Renovate and Labeler create a token of the App for each run, as [Secrets](#secrets) describes.
Each token requests only the permissions of its workflow, which the `permission-*` inputs of
`actions/create-github-app-token` name. The App receives no events, so its webhook is off and it
subscribes to no events. It is installed on this repository, and the ruleset of `main` lists it in
its bypass list for the Grafana dashboard updates.

| Repository permission | Access         | Reason                                                                                                   |
| --------------------- | -------------- | -------------------------------------------------------------------------------------------------------- |
| Administration        | Read-only      | Renovate reads the settings of the repository, such as the rules of `main`.                              |
| Checks                | Read and write | Renovate reads the checks of its branches, and its token requests `checks: write`.                       |
| Commit statuses       | Read and write | Renovate reports statuses such as `renovate/stability-days`.                                             |
| Contents              | Read and write | Renovate commits to its branches and merges the Grafana dashboard updates. Labeler reads the repository. |
| Dependabot alerts     | Read-only      | Renovate reads the vulnerability alerts.                                                                 |
| Issues                | Read and write | Renovate keeps the issue `Renovate Dashboard`.                                                           |
| Pull requests         | Read and write | Renovate opens its pull requests, and Labeler labels every pull request.                                 |
| Workflows             | Read and write | Renovate updates the actions in `.github/workflows/`, which GitHub allows only with this permission.     |

No organization permission is needed, because the repository belongs to a user account.

### critical-creature

kritika reviews pull requests and signs in to its dashboard through this App, as
[kritika.md](kritika.md) describes.

| Setting                                                                            | Value                                                                                                                                       |
| ---------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------- |
| Homepage URL                                                                       | `https://kritika.wyde.network`                                                                                                              |
| Webhook URL                                                                        | `https://kritika.wyde.network/hooks/github`, active                                                                                         |
| Webhook secret                                                                     | `KRITIKA_GITHUB_APP_WEBHOOK_SECRET`                                                                                                         |
| Redirect URI, under **Identifying and authorizing users**                          | `https://kritika.wyde.network/auth/callback/github`                                                                                         |
| **Request user authorization (OAuth) during installation**, **Enable Device Flow** | Off                                                                                                                                         |
| Client ID, client secret and private key                                           | `KRITIKA_GITHUB_APP_CLIENT_ID`, `KRITIKA_GITHUB_APP_CLIENT_SECRET` and `KRITIKA_GITHUB_APP_PRIVATE_KEY`; the downloaded key file is deleted |
| Installation                                                                       | This account, with access to the repositories that kritika reviews                                                                          |

The secrets are fields of the 1Password item `kritika`.

| Repository permission | Access         | Reason                                                                                      |
| --------------------- | -------------- | ------------------------------------------------------------------------------------------- |
| Commit statuses       | Read and write | kritika reports `Kritika / Review`, which the ruleset of `main` requires.                   |
| Contents              | Read-only      | kritika reads the code. Write access would let it resolve threads and push suggested fixes. |
| Issues                | Read-only      | Write access would only add reactions to comments.                                          |
| Pull requests         | Read and write | kritika posts its reviews, answers and approvals.                                           |

The App subscribes to the events **Pull request**, **Pull request review comment**, **Pull request
review thread**, **Issue comment**, **Push** and **Repository**.

## Repository Webhooks

**Settings > Webhooks** holds two webhooks, which tell Flux and Doco-CD about each push. Both send
**Just the push event** as `application/json`, and GitHub signs each delivery with the secret of
the webhook:

| Webhook | Payload URL                                                                | Secret                                                   |
| ------- | -------------------------------------------------------------------------- | -------------------------------------------------------- |
| Flux    | `https://flux-webhook.wyde.network` and the path of the `Receiver` (below) | `FLUX_GITHUB_WEBHOOK_TOKEN` of the 1Password item `flux` |
| Doco-CD | `https://webhook.wyde.network/hooks/doco-cd`                               | `GITHUB_WEBHOOK_SECRET` of the 1Password item `webhook`  |

The path of the Flux webhook depends on the secret, so the `Receiver` reports it:

```bash
kubectl -n flux-system get receiver github-webhook -o jsonpath='{.status.webhookPath}'
```

The Doco-CD webhook reaches the relay that [truenas.md](truenas.md#webhook) describes. The relay
answers every delivery that is not a push to `main`, such as the ping of a new webhook, with
`Hook rules were not satisfied.`, so **Recent Deliveries** shows such a delivery as successful
although it deploys nothing.

## Personal Access Tokens

GitHub CLI (`gh`) on the workstation uses two fine-grained personal access tokens of the GitHub
account, which **Settings > Developer settings > Personal access tokens > Fine-grained tokens**
lists with their expiration dates. Each token has one purpose:

- `workstation-gh-readonly` lets coding agents, scripts and every other non-interactive use of `gh`
  read pull requests, checks, releases and code on GitHub, for example the findings of kritika on a
  pull request or the release notes of an update. It cannot change anything on GitHub.
- `workstation-gh-pr-write` lets the owner create, edit and comment on the pull requests of the
  selected repositories from an interactive fish shell, for example with `gh pr create`. 1Password
  asks for approval before it passes the token to `gh`.

| Token                     | Repository access                                      | Permissions                                                                                     | Stored in                                                                                      |
| ------------------------- | ------------------------------------------------------ | ----------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------- |
| `workstation-gh-readonly` | **Public repositories**                                | None, so it reads public repositories only                                                      | The login of `gh` in the system keyring                                                        |
| `workstation-gh-pr-write` | **Only select repositories**: `<account>/<repository>` | **Pull requests**: Read and write; **Actions**, **Commit statuses** and **Contents**: Read-only | The field `token` of the item `GitHub Personal Access Token` in the 1Password vault `Personal` |

An interactive fish shell runs `gh` with `workstation-gh-pr-write`. The file
`~/.config/fish/conf.d/30-1password.fish` loads `~/.config/op/plugins.sh` in interactive shells
only, which `op plugin init gh` wrote and which makes `gh` an alias of `op plugin run -- gh`. The
1Password shell plugin asks for approval and then passes the token to `gh` for that command. Every
other shell, such as a script or the bash shell of a coding agent, runs `gh` with its own login,
`workstation-gh-readonly`. `.claude/settings.json` also denies coding agents the commands that
print a token or merge a pull request.

`command gh auth status` shows the login of `gh` without the plugin, and `type gh` shows whether
the alias is active in the current shell.

### Set Up the Tokens

These steps set up both tokens on a new workstation, with `gh`, the 1Password app and the 1Password
CLI (`op`) installed and the CLI integration of the app turned on:

1. Under **Fine-grained tokens**, select **Generate new token** and create `workstation-gh-readonly`
   with an **Expiration**, the **Repository access** **Public repositories** and no permissions.
2. Store it as the login of `gh`: run the command below, paste the token, press Enter and then
   Ctrl+D.

   ```fish
   command gh auth login --hostname github.com --git-protocol ssh --with-token
   ```

3. Create `workstation-gh-pr-write` the same way, with the repository access and the permissions in
   the table above. GitHub adds **Metadata**: Read-only itself.
4. Run `op plugin init gh`, select **Import into 1Password**, paste the token, choose the vault
   `Personal` and select **Use as global default on my system**. 1Password creates the item
   `GitHub Personal Access Token`, and `op` writes `~/.config/op/plugins.sh`. The plugin reads the
   token only from a field named `token`, and `op` offers to rename a field with another name on
   its first use.
5. Create `~/.config/fish/conf.d/30-1password.fish` with this content:

   ```fish
   # 1Password shell plugins: gh and the other commands that "op plugin init"
   # registers take their credentials from 1Password, which asks for approval
   # before it hands them out. For gh, that is the token workstation-gh-pr-write,
   # which can write the pull requests of the repositories that it selects. Only
   # interactive shells load the plugins, so scripts and coding agents keep gh's
   # own read-only login. op writes the aliases to plugins.sh in a syntax that fish
   # accepts as well. Skipped while op or the file is missing.
   set -l config_home $HOME/.config
   set -q XDG_CONFIG_HOME[1] && set config_home $XDG_CONFIG_HOME
   if status is-interactive && command -q op && test -f $config_home/op/plugins.sh
       source $config_home/op/plugins.sh
   end
   ```

6. Verify both tokens in a new terminal. `type gh` shows the alias `op plugin run -- gh`,
   `gh pr list --repo <account>/<repository>` asks for the approval of 1Password and lists the open
   pull requests, and `command gh auth status` shows the account as logged in from the keyring.

### Rotate a Token

GitHub sends an email before a token expires. These steps replace a token and keep its name and
permissions:

1. Open the token under **Settings > Developer settings > Personal access tokens > Fine-grained
   tokens**, select **Regenerate token**, choose the new expiration and copy the new token.
2. Store the new token:
   - `workstation-gh-pr-write`: in 1Password, edit the item `GitHub Personal Access Token` and
     replace the value of the field `token`. The plugin requires the field name `token`, so the
     field keeps it.
   - `workstation-gh-readonly`: in a fish shell, run the command below, paste the token, press
     Enter and then Ctrl+D. `command` skips the alias, because `gh auth login` refuses to store a
     login while the plugin passes a token.

     ```fish
     command gh auth login --hostname github.com --git-protocol ssh --with-token
     ```

3. Verify the new token in a new terminal. `gh pr list --repo <account>/<repository>` asks for the
   approval of 1Password and lists the open pull requests, and `command gh auth status` shows the
   account as logged in from the keyring.

### Token of Flux

Flux writes the result of each Kustomization as a commit status, through the `Provider` in
`kubernetes/components/alerts/github-status/`. It uses the fine-grained token `flux-commit-status`
with these settings:

- **Repository access**: **Only select repositories** with this repository
- **Permissions**: **Commit statuses**: Read and write. GitHub adds **Metadata**: Read-only itself.

The token is in the field `FLUX_GITHUB_TOKEN` of the 1Password item `flux`. After a change of the
token, `mise run //kubernetes:sync es` loads it into the cluster, and the next deployment shows
whether its commit gets a status.

## Secrets

The repository secret `OP_SERVICE_ACCOUNT_TOKEN` holds the token of the 1Password service account
`github-bot`, which **Developer** on 1Password.com lists. Labeler and Renovate use it to load
`GITHUB_BOT_APP_CLIENT_ID` and `GITHUB_BOT_APP_PRIVATE_KEY` from the 1Password item `github-bot` in
the `Kubernetes` vault and create a token of the App `deploy-demon` for the run. The other jobs use
only the `GITHUB_TOKEN` of the workflow.

## Schemas

The `yaml-language-server` comments in the manifests point to the CRD schemas that
home-operations publishes at `https://k8s-schemas.home-operations.com`. The repository publishes no
schemas of its own.
