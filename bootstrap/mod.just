set default-list
set default-script
set no-exit-message
set quiet
set script-interpreter := ['bash', '-euo', 'pipefail']
set shell := ['bash', '-euo', 'pipefail', '-c']

controller := `talosctl config info -o yaml | yq -r -e '.endpoints[0]'`
nodes := `talosctl config info -o yaml | yq -r -e '.nodes | join (" ")'`
packages := "cloudflared fluxcd github-cli go-yq gum helmfile jq just just-lsp krew kubectl kustomize markdownlint-cli2 mise shellcheck stern talosctl usage zizmor"
aur_packages := "1password-cli lefthook-bin minijinja-cli-bin"
mise_tools := "node@lts github:home-operations/flate@latest oxfmt@latest"
plugins := "browse-pvc cert-manager cnpg node-shell view-secret"

[confirm('Bootstrap cluster? [y|N]')]
[doc('Bootstrap a Talos and Kubernetes cluster end to end')]
cluster: nodes k8s (kubeconfig "node") base apps kubeconfig field-managers

# The field manager "helm" of the helmfile keeps its fields after Flux adopts the releases, so a
# Flux upgrade cannot remove a field that the chart drops.
[doc('Remove the field manager of the helmfile from objects that Flux also manages')]
[script]
field-managers:
    just log info "Running stage..." "stage" "{{ recipe_name() }}"
    releases=$(helmfile -f "{{ source_directory() }}/helmfile/apps.yaml" list --output json \
        | jq -r '.[] | "\(.namespace)/\(.name)"')
    for release in ${releases}; do
        if ! kubectl -n "${release%/*}" wait "helmrelease/${release#*/}" \
            --for=condition=Ready --timeout=30m &>/dev/null; then
            just log warn "HelmRelease not ready" "stage" "{{ recipe_name() }}" \
                "release" "${release}"
        fi
    done
    kinds=$(kubectl api-resources --verbs=list,patch -o name \
        | grep -v -x -E 'secrets|events|events\.events\.k8s\.io')
    for kind in ${kinds}; do
        if ! objects=$(kubectl get "${kind}" -A --show-managed-fields -o json 2>/dev/null); then
            continue
        fi
        jq -c '["helm-controller", "kustomize-controller", "flux-operator"] as $flux
            | .items[] | (.metadata.managedFields // []) as $m
            | [$m | to_entries[] | select(.value.manager == "helm") | .key] as $i
            | select($i | length > 0)
            | {
                namespace: (.metadata.namespace // ""),
                name: .metadata.name,
                flux: any($m[]; .manager | IN($flux[])),
                patch: [($i | reverse)[]
                  | {op: "test", path: "/metadata/managedFields/\(.)/manager", value: "helm"},
                    {op: "remove", path: "/metadata/managedFields/\(.)"}]
              }' <<<"${objects}" \
            | while read -r object; do
                namespace=$(jq -r '.namespace' <<<"${object}")
                name=$(jq -r '.name' <<<"${object}")
                args=("${kind}" "${name}")
                [[ -n "${namespace}" ]] && args+=(-n "${namespace}")
                if [[ "$(jq -r '.flux' <<<"${object}")" != "true" ]]; then
                    just log warn "Skipped, not managed by Flux yet" "stage" "{{ recipe_name() }}" \
                        "object" "${kind}/${namespace}/${name}"
                    continue
                fi
                patch=$(jq -c '.patch' <<<"${object}")
                if ! kubectl patch "${args[@]}" --type=json -p "${patch}" >/dev/null; then
                    just log error "Failed to remove the manager" "stage" "{{ recipe_name() }}" \
                        "object" "${kind}/${namespace}/${name}"
                fi
            done
    done

[confirm('Bootstrap workstation? [y|N]')]
[doc('Bootstrap Arch Linux workstation')]
workstation:
    sudo pacman -Syu --needed --noconfirm --noprogressbar {{ packages }}
    just log info "Installing AUR packages"
    paru -S --aur --needed --noconfirm --noprogressbar {{ aur_packages }}
    just log info "Installing mise tools in the home directory"
    mise --cd "$HOME" use --global {{ mise_tools }}
    just log info "Installing kubectl plugins"
    kubectl krew update
    kubectl krew install {{ plugins }}

[confirm('Bootstrap ZFS? [y|N]')]
[doc('Bootstrap ZFS storage')]
zfs node:
    just log info "Creating ZFS storage on node" "{{ node }}"
    kubectl debug node/{{ node }} \
        -n kube-system \
        --image=busybox:1.36 \
        --profile=sysadmin \
        -it \
        -- \
        chroot /host \
        zpool create \
        -m legacy \
        -o ashift=12 \
        -O encryption=aes-256-gcm \
        -O keyformat=hex \
        -O keylocation=file:///var/etc/zfs/zfs.key \
        -O compression=zstd \
        -O atime=off \
        -O xattr=sa \
        -O acltype=posixacl \
        zfspv-pool \
        /dev/disk/by-partlabel/r-openebs-zpool

[private]
[script]
nodes:
    just log info "Running stage..." "stage" "{{ recipe_name() }}"
    for n in {{ nodes }}; do
        if ! op=$(just --yes talos apply-node "$n" --insecure 2>&1); then
            if [[ "$op" == *"certificate required"* ]]; then
                just log info "Talos already configured, skipping apply of config" "stage" "{{ recipe_name() }}" "node" "$n"
                continue
            fi
            just log fatal "Failed to apply Talos configuration" "stage" "{{ recipe_name() }}" "node" "$n" "output" "$op"
        fi
    done

[private]
[script]
k8s:
    just log info "Running stage..." "stage" "{{ recipe_name() }}"
    until op=$(talosctl -n "{{ controller }}" bootstrap 2>&1 || true) && [[ "$op" == *"AlreadyExists"* ]]; do
        just log info "Kubernetes bootstrap in progress. Retrying in 5 seconds..." "stage" "{{ recipe_name() }}"
        sleep 5
    done

[private]
[script]
kubeconfig lb="cilium":
    just log info "Running stage..." "stage" "{{ recipe_name() }}"
    if ! talosctl kubeconfig -n "{{ controller }}" -f --force-context-name home-k8s "{{ justfile_dir() }}/kubernetes"; then
        just log fatal "Failed to fetch kubeconfig" "stage" "{{ recipe_name() }}"
    fi
    if [[ "{{ lb }}" != "cilium" ]]; then
        if ! kubectl config set-cluster home-k8s --server "https://{{ controller }}:6443"; then
            just log fatal "Failed to set kubectl cluster server address" "stage" "{{ recipe_name() }}"
        fi
    fi

[private]
[script]
base: ready
    just log info "Running stage..." "stage" "{{ recipe_name() }}"
    if ! kustomize build "{{ source_directory() }}/kustomize/apps" | just template - | kubectl apply --server-side --force-conflicts -f -; then
        just log fatal "Failed to apply base manifests" "stage" "{{ recipe_name() }}" "file" "$f"
    fi
    if ! helmfile -f "{{ source_directory() }}/helmfile/crds.yaml" template -q | yq ea -r -e 'select(.kind == "CustomResourceDefinition")' | kubectl apply --server-side --force-conflicts -f -; then
        just log fatal "Failed to apply base CRDs" "stage" "{{ recipe_name() }}"
    fi

[private]
[script]
apps:
    just log info "Running stage..." "stage" "{{ recipe_name() }}"
    if ! helmfile -f "{{ source_directory() }}/helmfile/apps.yaml" sync --hide-notes; then
        just log fatal "Failed to sync helmfile" "stage" "{{ recipe_name() }}"
    fi

# Wait until nodes register as Ready=False. They only become Ready=True once the CNI is healthy.
[private]
[script]
ready:
    just log info "Running stage..." "stage" "{{ recipe_name() }}"
    if ! kubectl wait nodes --for=condition=Ready=True --all --timeout=10s &>/dev/null; then
        until kubectl wait nodes --for=condition=Ready=False --all --timeout=10s &>/dev/null; do
            just log info "Nodes not available, waiting for nodes to be available. Retrying in 5 seconds..." "stage" "{{ recipe_name() }}"
            sleep 5
        done
    fi
