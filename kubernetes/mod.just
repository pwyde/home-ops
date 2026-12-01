set default-list
set default-script
set quiet
set script-interpreter := ['bash', '-euo', 'pipefail']
set shell := ['bash', '-euo', 'pipefail', '-c']

[doc('Apply local Flux Kustomization')]
apply-ks ns ks:
    just kube render-local-ks "{{ ns }}" "{{ ks }}" | kubectl apply --server-side --force-conflicts --field-manager=kustomize-controller -f -

[doc('Browse a PVC')]
browse-pvc ns claim:
    kubectl run -n {{ ns }} browse-pvc-{{ claim }} -it --rm --restart=Never \
        --image=mirror.gcr.io/alpine:latest \
        --overrides='{"spec":{"containers":[{"name":"browse-pvc-{{ claim }}","image":"mirror.gcr.io/alpine:latest","stdin":true,"tty":true,"command":["/bin/sh"],"workingDir":"/mnt","volumeMounts":[{"mountPath":"/mnt","name":"data"}]}],"volumes":[{"name":"data","persistentVolumeClaim":{"claimName":"{{ claim }}"}}]}}'

[doc('Debug a node')]
[script]
debug-node node:
    trap 'kubectl delete pod -n default -l app.kubernetes.io/managed-by=kubectl-debug --field-selector spec.nodeName={{ node }} --ignore-not-found --wait=false' EXIT
    kubectl debug node/{{ node }} -n default -it --image=mirror.gcr.io/alpine:latest --profile=sysadmin

[doc('Delete local Flux Kustomization')]
delete-ks ns ks:
    just kube render-local-ks "{{ ns }}" "{{ ks }}" | kubectl delete -f -

[doc('List common resources in the cluster')]
[script]
list-resources cli-args='-A':
    resources=(
        nodes
        gitrepositories
        kustomizations
        helmrepositories
        ocirepositories
        helmreleases
        certificates
        certificaterequests
        httproutes
        pods
    );
    for resource in "${resources[@]}"; do
        kubectl get "$resource" {{ cli-args }};
    done

[doc('Prune pods in the Failed, Pending or Succeeded state')]
[script]
prune-pods:
    for phase in Failed Pending Succeeded; do
        kubectl delete pods -A --field-selector status.phase="$phase" --ignore-not-found=true
    done

[doc('Restore a PVC from Kopiur, from the latest snapshot or the one that previous counts back')]
[script]
restore ns app previous='0':
    pods() {
        kubectl -n {{ ns }} get pods -o json | jq -r --arg pvc {{ app }} --argjson phases "$1" \
            '.items[] | select(.status.phase as $phase | $phases | index($phase))
            | select([.spec.volumes[]?.persistentVolumeClaim.claimName] | index($pvc))
            | .metadata.name'
    }
    count="$(kubectl -n {{ ns }} get snapshots.kopiur.home-operations.com -o json \
        | jq --arg policy {{ app }} '[.items[] | select(.spec.policyRef.name == $policy
            and .status.phase == "Succeeded")] | length')"
    if (( count <= {{ previous }} )); then
        echo "{{ ns }}/{{ app }} has ${count} snapshots, too few for offset {{ previous }}" >&2
        exit 1
    fi
    pv="$(kubectl -n {{ ns }} get pvc {{ app }} -o jsonpath='{.spec.volumeName}')"
    claim="$(kubectl -n {{ ns }} get pvc {{ app }} -o json | jq '{apiVersion, kind,
        metadata: {name: .metadata.name, namespace: .metadata.namespace, labels: .metadata.labels},
        spec: (.spec | del(.dataSource, .volumeName))}')"
    flux -n {{ ns }} suspend kustomization {{ app }}
    flux -n {{ ns }} suspend helmrelease {{ app }}
    kubectl -n {{ ns }} get deploy,sts -l app.kubernetes.io/name={{ app }} -o name \
        | xargs -r -I{} kubectl -n {{ ns }} scale {} --replicas=0
    kubectl -n {{ ns }} get cronjob -l app.kubernetes.io/name={{ app }} -o name \
        | xargs -r -I{} kubectl -n {{ ns }} patch {} -p '{"spec":{"suspend":true}}'
    while [[ -n "$(pods '["Pending","Running"]')" ]]; do sleep 5; done
    pods '["Succeeded","Failed"]' | xargs -r kubectl -n {{ ns }} delete pod
    kubectl -n {{ ns }} patch restore {{ app }} --type merge \
        -p '{"spec":{"source":{"fromPolicy":{"offset":{{ previous }}}}}}'
    kubectl patch pv "${pv}" -p '{"spec":{"persistentVolumeReclaimPolicy":"Retain"}}'
    kubectl -n {{ ns }} delete pvc {{ app }}
    kubectl create -f - <<< "${claim}"
    kubectl -n {{ ns }} wait pvc/{{ app }} --for=jsonpath='{.status.phase}'=Bound --timeout=60m
    kubectl -n {{ ns }} patch restore {{ app }} --type json \
        -p '[{"op":"remove","path":"/spec/source/fromPolicy/offset"}]'
    flux -n {{ ns }} resume kustomization {{ app }}
    flux -n {{ ns }} resume helmrelease {{ app }}
    flux -n {{ ns }} reconcile helmrelease {{ app }} --force
    kubectl -n {{ ns }} get deploy,sts -l app.kubernetes.io/name={{ app }} -o name \
        | xargs -r -I{} kubectl -n {{ ns }} rollout status {} --timeout=5m
    echo "The old volume ${pv} keeps the replaced data. After a check of {{ app }}, delete it:"
    echo "kubectl delete pv ${pv} && kubectl -n openebs-system delete zfsvolume ${pv}"

[doc('Snapshot Kopiur PVCs, all or those of one namespace or application')]
[script]
snapshot ns='' app='':
    selected_ns='{{ ns }}'
    selected_app='{{ app }}'
    if [[ -n "${selected_ns}" ]]; then scope=(-n "${selected_ns}"); else scope=(-A); fi
    kubectl get snapshotpolicies "${scope[@]}" --no-headers \
        -o custom-columns=NAMESPACE:.metadata.namespace,NAME:.metadata.name \
        | while read -r namespace policy; do
            [[ -z "${selected_app}" || "${policy}" == "${selected_app}" ]] || continue
            jq -n --arg namespace "${namespace}" --arg policy "${policy}" '{
                apiVersion: "kopiur.home-operations.com/v1alpha1", kind: "Snapshot",
                metadata: {generateName: "\($policy)-manual-", namespace: $namespace},
                spec: {policyRef: {name: $policy}}}' | kubectl create -f -
        done

[arg('resource', pattern='hr|ks|gitrepo|ocirepo|es')]
[doc('Sync a resource')]
[script]
sync resource:
    kubectl get {{ resource }} --no-headers -A | while read -r ns name _; do
        kubectl -n "$ns" annotate --field-manager flux-client-side-apply --overwrite {{ resource }} "$name" \
            "force-sync=$(date +%s)" \
            "reconcile.fluxcd.io/requestedAt=$(date +%s)" \
            "reconcile.fluxcd.io/forceAt=$(date +%s)"
    done

[doc('View a secret')]
view-secret ns secret:
    kubectl view-secret -n {{ ns }} {{ secret }}

[private]
render-local-ks ns ks:
    flate build ks --namespace "{{ ns }}" --output yaml "{{ ks }}"
