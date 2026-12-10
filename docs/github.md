# GitHub

## Workflows

| Workflow           | File                                | Runs                                                    | What it does                                                                                             |
| ------------------ | ----------------------------------- | ------------------------------------------------------- | -------------------------------------------------------------------------------------------------------- |
| CI                 | `.github/workflows/ci.yaml`         | On a push to `main`, on every pull request and by hand  | Renders the Flux tree, pulls new images onto the node, audits the workflows and reports `Build Success`. |
| Labeler            | `.github/workflows/labeler.yaml`    | On a pull request to `main` and by hand                 | Labels the pull request by the paths in `.github/labeler.yaml`.                                          |
| Label Sync         | `.github/workflows/label-sync.yaml` | Daily, on a change to `.github/labels.yaml` and by hand | Makes the labels of the repository match `.github/labels.yaml`.                                          |
| Pull Request Title | `.github/workflows/pr-title.yaml`   | On a pull request to `main` and when its title changes  | Checks that the title follows `type[(scope)][!]: subject`.                                               |
| Renovate           | `.github/workflows/renovate.yaml`   | Hourly at minute 20 and by hand                         | Runs Renovate, which opens the update pull requests.                                                     |

### CI

- **Image Pull - Extract Images** lists the images that a pull request adds, with `flate diff
  images`.
- **Image Pull - Pull Images** pulls each of these images onto `k8s-1` with `talosctl image pull`,
  so that the deployment after the merge does not wait for the download. It runs on the
  self-hosted runner `home-ops-runner`, and only for a pull request from a branch of this
  repository.
- **Flate** renders every Flux Kustomization and HelmRelease in `kubernetes/apps` with
  `flate test`, so that a change that breaks a render fails the pull request. It runs on a runner
  of GitHub and needs no secret.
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

A squash merge makes the title of a pull request the subject on `main`, as
[Pull Request Settings](#pull-request-settings) describes. The job **Pull Request Title** therefore
fails on a title that does not follow `type(scope): subject` with a type from the root `AGENTS.md`,
in which the scope and the `!` are optional. It checks only this form, not the other rules for the
first line. The workflow runs again when the title changes, because CI does not, and the ruleset of
`main` requires the check.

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

| App                 | Used by              | 1Password item | Webhook                                     |
| ------------------- | -------------------- | -------------- | ------------------------------------------- |
| `deploy-demon`      | Renovate and Labeler | `github-bot`   | None                                        |
| `critical-creature` | kritika              | `kritika`      | `https://kritika.wyde.network/hooks/github` |

The self-hosted runner `home-ops-runner` registers with a third App, whose ID, installation ID and
private key are in the 1Password item `actions-runner`.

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

**Settings > Webhooks** holds one webhook, which tells Flux about each push to `main`:

| Setting      | Value                                                                      |
| ------------ | -------------------------------------------------------------------------- |
| Payload URL  | `https://flux-webhook.wyde.network` and the path of the `Receiver` (below) |
| Content type | `application/json`                                                         |
| Secret       | `FLUX_GITHUB_WEBHOOK_TOKEN` of the 1Password item `flux`                   |
| Events       | **Just the push event**                                                    |

The path depends on the secret, so the `Receiver` reports it:

```bash
kubectl -n flux-system get receiver github-webhook -o jsonpath='{.status.webhookPath}'
```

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
