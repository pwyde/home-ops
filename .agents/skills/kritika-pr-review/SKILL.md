---
name: kritika-pr-review
description: >-
  Reviews a pull request of this repository in kritika: what a merge changes in the cluster or on
  TrueNAS, which changes in this repository need a closer look, what depends on a changed name,
  label or value and when the review has read enough.
---

# Kritika PR Review

A merge to `main` is a deployment. Flux applies `kubernetes/apps/` to the single node `k8s-1`, so a
disruptive change interrupts every workload, and Doco-CD deploys `docker/` on TrueNAS within an
hour, without a render or a check. Secrets come from 1Password through `ExternalSecret` resources,
so the review judges their key names and mappings from the manifests.

## Budget

Every step of the review sends the whole prompt again, so the review stops reading as soon as the
evidence for each changed line suffices:

- A digest of the same tag: the diff changes only the digest. An image from
  `ghcr.io/home-operations/` is a rebuild of the same version. No upstream reading.
- A patch update: the release notes in the description, unless they are missing or cut short. Then
  the notes of that one release upstream.
- A minor, 0.x minor or major update: the notes of every release after the old version up to the
  new one, each read once with `gh release view <tag> -R <repo> --json body`.
- A group of several packages: major and minor steps first. A patch or digest step follows its own
  rule.
- A change that is not an update: the diff and the files that it references. The rules of the
  nested `AGENTS.md` of each tree that the diff touches apply.

A search for a changed value, label or name stops when it returns nothing or a short list. The
review fetches no URL twice and reads no whole chart or source tree, and it reads a compare diff by
its file list first. It has no access to the cluster, `kubectl` or `flate`. The `Flate` check of CI
renders the Flux tree, so a render is not a step of this review.

## Upstream

- A repository with several charts prefixes its release tags with the chart name, such as
  `<chart>-1.2.3`. A chart under `ghcr.io/home-operations/charts-mirror/<chart>` names its upstream
  in `apps/<chart>/metadata.yaml` of `home-operations/charts-mirror`.
- A release note that only cites an issue leads to the merged pull request that closed it, which
  shows the exact scope.
- The summary and the findings cite an upstream issue or pull request as `<owner>/<repo>#<number>`
  or by its full URL, never as a bare `#<number>`, because GitHub links a bare number to the pull
  request of this repository with that number.
- `fetch_oci` takes a chart without the `oci://` prefix and shows `version`, `appVersion` and
  `sources`. For an image, it shows the first platform of a multi-platform index, so the labels
  count only when they describe `linux/amd64`. The label `org.opencontainers.image.revision` of a
  `ghcr.io/home-operations/` image names the commit in `home-operations/containers`.
- An update that `.renovate/autoMerge.json5` merges on its own gets no other look before the merge.

## Closer Look

These changes reach further than the application that they change. The review reads the notes of
every version in between and names the effect in the summary:

- An application whose `ks.yaml` sets `wait: true`: a crash loop stops every Kustomization that
  depends on it.
- Cilium, CoreDNS, Envoy Gateway, cert-manager, external-secrets or `flux-operator`: a failure stops
  networking, name resolution, web access, certificates, secrets or every deployment from Git.
- CloudNativePG, `plugin-barman-cloud`, Kopiur, snapshot-controller or OpenEBS: a failure affects
  the volumes or backups of every application.
- A PostgreSQL major version: a one-way data upgrade. The images in
  `kubernetes/apps/cnpg-system/cloudnative-pg/catalog/` and `postgres-backup-local` move together.
- Sonarr, Radarr, Prowlarr, Lidarr, Bazarr or Atuin: the application migrates its SQLite database
  one way, and the way back is a restore from the last snapshot.
- A chart pinned by `chart.spec.ref.tag`: Flux applies the CRDs of the chart, and the chart defaults
  change where the values do not.
- `app-template`: one update changes every application that uses it.
- A Grafana plugin (`custom.grafana-plugins`): Grafana does not start when a pinned plugin fails to
  install, so the `grafanaDependency` of the new version in
  `https://grafana.com/api/plugins/<id>/versions` includes `GrafanaVersion` in
  `controllers/config/operator_constants.go` of `grafana/grafana-operator` at its pinned tag.
- `siderolabs/talos` or the `kubernetes` group: tuppr upgrades the node. The pull request changes
  every file that Managed Files in the root `AGENTS.md` lists for the version.
- An image under `docker/`: Doco-CD in `00-doco-cd` deploys every stack, and `01-traefik` and
  `03-rustfs` serve the S3 endpoint of every backup.
- A GitHub Action: a job on `home-ops-runner` has privileged access to the cluster, so each pinned
  SHA matches its version comment.
- A relaxed `securityContext`, a privileged container, a host namespace, a `hostPath`, a
  `ClusterRoleBinding` or a route to `envoy-external`: it crosses a security boundary of the root
  `AGENTS.md` and needs the confirmation of the owner.

## Exposure

The question is whether anything here depends on the old behavior, not only whether a file sets
the old value. The review searches `kubernetes/` for:

- A label key or value: `matchLabels` and `selector` of monitors, network policies and disruption
  budgets, and label matchers in `PrometheusRule` queries and dashboards.
- A resource name: route `backendRefs`, `<name>.<namespace>.svc.cluster.local` addresses and Flux
  `dependsOn` and `healthChecks`.
- A value, flag or CRD field: HelmRelease `values`, `valuesFrom` and `postRenderers`, kustomize
  patches, the patches that `kubernetes/apps/flux-system/flux-operator/instance/` applies to every
  HelmRelease and the custom resources of the changed API group.

These cases need more than a search for the key:

- A label value or a resource name prefix that changes under the same key breaks every selector on
  the old value, while a search for the key still matches. The upstream pull request or the
  template settles which one changed.
- A chart or operator can change its default images without a line in the diff. The review names
  each one with its old and new version, unless the HelmRelease values pin it.
- A default that changes to a value that this repository already sets changes nothing here. A
  version requirement is compared with the version that this repository pins.
- An application configured in its own interface keeps those settings on its volume, so Git cannot
  show whether a change affects them.

A suggested new name or value rests on the upstream pull request or the chart template at the new
tag. Without that, it becomes a check after the merge, because a wrong edit that gets applied is
worse than none. A finding anchors on the changed line and names the dependent file and line.

## Not Findings

- A convention that an `AGENTS.md` documents, such as a chart pinned by tag or an image under
  `docker/` with a tag and no digest.
- A breaking change that nothing in this repository uses. It gets one checked line with the search
  that returned nothing.
- Missing evidence. The summary names it as not verified, never as safe.
- Documentation: a Markdown file, such as in `docs/` or `README.md`, that is missing, outdated or
  incomplete, or a missing step for the operator. Documentation follows in a separate change after
  the code merges.

## For the Confidence Scorer

The scorer sees the description, the diff, the findings, the summary and the sources and commands
of the review, but not their output. A moved version that no source names counts as unread. Each
breaking change or upgrade step in the notes gets one short checked line: the entry, then why it
does not apply or what it changes, with the file and line or the source.
