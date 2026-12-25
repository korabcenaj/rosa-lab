# rosa-lab

OpenShift hands-on labs covering security defaults (`restricted-v2` / `restricted-v3`), cgroups v2 resource limits, resilience & probes, HPA autoscaling, `NetworkPolicy`, Tekton CI/CD, GitOps reconciliation, and Kubernetes storage/lifecycle internals.

## Layout
- [`notes.md`](notes.md) — Chronological lab notes, concepts, OpenShift vs. k3s comparisons, and troubleshooting log.
- [`export.sh`](export.sh) — Exports clean manifests via `jq` into `manifests/hello/`.
- [`manifests/`](manifests/) — Kustomize bundle (`hello/`), `NetworkPolicy` examples (`np-*.yaml`), and an Argo CD `Application` manifest (`argocd-hello-app.yaml`).
- [`tekton/`](tekton/) — `hello-ci` pipeline (`clone` → `test` → `build` → `smoke-test`) and `run.yaml`.
- [`evidence/`](evidence/) — Captured command outputs and logs from each experiment (`step5/` outage measurements, `hpa-live.log`, `tekton/`, and `lab*.txt`).

## Quick Checks
```bash
# Server-side dry run
oc apply -k manifests/hello --dry-run=server

# Scan for accidental secrets before pushing
grep -rnE 'sha256~|token|Bearer|ghp_' manifests/ tekton/
```
