# GitHub

## Workflows

| Workflow   | File                                | Runs                                                    | What it does                                                                                             |
| ---------- | ----------------------------------- | ------------------------------------------------------- | -------------------------------------------------------------------------------------------------------- |
| CI         | `.github/workflows/ci.yaml`         | On a push to `main`, on every pull request and by hand  | Renders the Flux tree, pulls new images onto the node, audits the workflows and reports `Build Success`. |
| Labeler    | `.github/workflows/labeler.yaml`    | On a pull request to `main` and by hand                 | Labels the pull request by the paths in `.github/labeler.yaml`.                                          |
| Label Sync | `.github/workflows/label-sync.yaml` | Daily, on a change to `.github/labels.yaml` and by hand | Makes the labels of the repository match `.github/labels.yaml`.                                          |
| Renovate   | `.github/workflows/renovate.yaml`   | Hourly at minute 20 and by hand                         | Runs Renovate, which opens the update pull requests.                                                     |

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

The runner holds `cluster-admin` and Talos `os:admin`, so a change to a job that runs on it
requires confirmation, as the root `AGENTS.md` states. Its manifests live in
`kubernetes/apps/actions-runner-system/actions-runner-controller/runners/`.

### Label Sync

Label Sync deletes every label that `.github/labels.yaml` does not list. Its job grants the
`GITHUB_TOKEN` the permission `issues: write` itself, so the default workflow permissions of the
repository stay read-only.

## Ruleset

The ruleset `Main` under **Settings > Rules > Rulesets** applies to the default branch:

| Setting                | Value                                                                                       |
| ---------------------- | ------------------------------------------------------------------------------------------- |
| Enforcement status     | Active                                                                                      |
| Required status checks | `Build Success` from GitHub Actions and `Kritika / Review` from the App `critical-creature` |
| Bypass list            | The role Repository admin and the GitHub App of the `github-bot` item                       |

- kritika reports `Kritika / Review` when a review completes, as [kritika.md](kritika.md)
  describes. The source of the check is the App, so that no other workflow or App can report it. A
  pull request waits for both checks, including a pull request that Renovate merges on its own.
- Renovate runs as the App of the `github-bot` item and merges some updates into `main` without a
  pull request, which only the bypass allows. kritika reviews no such update.
- A pull request that kritika does not review, such as one from a fork, or one that was open before
  kritika, gets no `Kritika / Review`. A comment `@critical-creature review` asks for a review, or
  an admin merges it through the bypass.
- No rule requires an approval, so the approval of kritika only marks a pull request.

## Secrets

The repository secret `OP_SERVICE_ACCOUNT_TOKEN` holds the token of a 1Password service account.
Labeler and Renovate use it to load `GITHUB_BOT_APP_CLIENT_ID` and `GITHUB_BOT_APP_PRIVATE_KEY`
from the 1Password item `github-bot` in the `Kubernetes` vault and create a token of that GitHub
App for the run. The other jobs use only the `GITHUB_TOKEN` of the workflow.

## Schemas

The `yaml-language-server` comments in the manifests point to the CRD schemas that
home-operations publishes at `https://k8s-schemas.home-operations.com`. The repository publishes no
schemas of its own.
