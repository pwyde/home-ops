# GitHub

## Workflows

| Workflow   | File                                | Runs                                                    | What it does                                                                      |
| ---------- | ----------------------------------- | ------------------------------------------------------- | --------------------------------------------------------------------------------- |
| CI         | `.github/workflows/ci.yaml`         | On a push to `main`, on every pull request and by hand  | Pulls new images onto the node, audits the workflows and reports `Build Success`. |
| Labeler    | `.github/workflows/labeler.yaml`    | On a pull request to `main` and by hand                 | Labels the pull request by the paths in `.github/labeler.yaml`.                   |
| Label Sync | `.github/workflows/label-sync.yaml` | Daily, on a change to `.github/labels.yaml` and by hand | Makes the labels of the repository match `.github/labels.yaml`.                   |
| Renovate   | `.github/workflows/renovate.yaml`   | Hourly at minute 20 and by hand                         | Runs Renovate, which opens the update pull requests.                              |

### CI

- **Image Pull - Extract Images** lists the images that a pull request adds, with `flate diff
  images`.
- **Image Pull - Pull Images** pulls each of these images onto `k8s-1` with `talosctl image pull`,
  so that the deployment after the merge does not wait for the download. It runs on the
  self-hosted runner `home-ops-runner`, and only for a pull request from a branch of this
  repository.
- **Zizmor** audits the workflows.
- **Build Success** fails when any other job failed or was cancelled. The branch protection of
  `main` requires this check.

The runner holds `cluster-admin` and Talos `os:admin`, so a change to a job that runs on it
requires confirmation, as the root `AGENTS.md` states. Its manifests live in
`kubernetes/apps/actions-runner-system/actions-runner-controller/runners/`.

### Label Sync

Label Sync deletes every label that `.github/labels.yaml` does not list. Its job grants the
`GITHUB_TOKEN` the permission `issues: write` itself, so the default workflow permissions of the
repository stay read-only.

## Secrets

The repository secret `OP_SERVICE_ACCOUNT_TOKEN` holds the token of a 1Password service account.
Labeler and Renovate use it to load `GITHUB_BOT_APP_CLIENT_ID` and `GITHUB_BOT_APP_PRIVATE_KEY`
from the 1Password item `github-bot` in the `Kubernetes` vault and create a token of that GitHub
App for the run. The other jobs use only the `GITHUB_TOKEN` of the workflow.

## Schemas

The `yaml-language-server` comments in the manifests point to the CRD schemas that
home-operations publishes at `https://k8s-schemas.home-operations.com`. The repository publishes no
schemas of its own.
