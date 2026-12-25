# Evidence — `korabcenaj-dev` (`rosa-lab`)

Collected on `Thu Dec 24 03:14:22 PM CET 2026` (`Thu Dec 24 02:14:22 PM UTC 2026`). All Phase A commands were read-only. Raw outputs are stored alongside this file in `~/rosa-lab/evidence/`.

---

### A1. Exact dates and times (Steps 1–5)
ANSWER: Project created `2026-12-23T21:27:50Z`. Build `hello-1` ran `2026-12-24T13:42:53Z`–`13:43:50Z` (57s). Route `hello` created `2026-12-24T13:46:55Z` and patched with TLS at `2026-12-24T13:51:49Z`. Deployment `hello` has `replicas: 2` plus `/health` liveness and readiness probes on port `8080`, so probes/scaling appear to have been applied after `13:56:45Z` (ReplicaSets created at `13:56:45Z`, `14:08:53Z`, `14:08:55Z`). No per-step timestamp available for earlier CLI commands like `oc version` / `oc auth can-i`.
CONFIDENCE: verified
COMMAND(S):
```bash
date; date -u
oc get project korabcenaj-dev -o jsonpath='{.metadata.creationTimestamp}{"\n"}'
oc get build hello-1 -o jsonpath='{.status.startTimestamp} {.status.completionTimestamp}{"\n"}'
oc get buildconfig,build,imagestream,deployment,replicaset,service,route \
  -o custom-columns=KIND:.kind,NAME:.metadata.name,CREATED:.metadata.creationTimestamp
oc get route hello -o yaml --show-managed-fields
oc get events --sort-by=.lastTimestamp
oc get deployment hello -o jsonpath='{.spec.replicas}{"\n"}{.spec.template.spec.containers[0].livenessProbe}{"\n"}{.spec.template.spec.containers[0].readinessProbe}{"\n"}'
```
OUTPUT:
```text
Thu Dec 24 03:14:22 PM CET 2026
Thu Dec 24 02:14:22 PM UTC 2026
Project creationTimestamp: 2026-12-23T21:27:50Z
Build hello-1: 2026-12-24T13:42:53Z 2026-12-24T13:43:50Z

KIND          NAME               CREATED
BuildConfig   hello              2026-12-24T13:42:53Z
Build         hello-1            2026-12-24T13:42:53Z
ImageStream   hello              2026-12-24T13:42:52Z
Deployment    hello              2026-12-24T13:42:53Z
ReplicaSet    hello-5bbfb9896c   2026-12-24T14:08:55Z
ReplicaSet    hello-5dfd995f6b   2026-12-24T14:08:53Z
ReplicaSet    hello-65f8cf4df8   2026-12-24T13:43:49Z
ReplicaSet    hello-67d7d5646f   2026-12-24T13:56:45Z
ReplicaSet    hello-7bd758dd4b   2026-12-24T13:42:53Z
Service       hello              2026-12-24T13:42:53Z
Route         hello              2026-12-24T13:46:55Z

Route managedFields:
  oc: 2026-12-24T13:46:55Z (created)
  openshift-router: 2026-12-24T13:46:55Z (status)
  kubectl-patch: 2026-12-24T13:51:49Z (spec.tls)

Deployment hello probes/replicas:
  replicas: 2
  livenessProbe: {"failureThreshold":3,"httpGet":{"path":"/health","port":8080,"scheme":"HTTP"},"initialDelaySeconds":10,"periodSeconds":10,"successThreshold":1,"timeoutSeconds":1}
  readinessProbe: {"failureThreshold":3,"httpGet":{"path":"/health","port":8080,"scheme":"HTTP"},"initialDelaySeconds":3,"periodSeconds":5,"successThreshold":1,"timeoutSeconds":1}
```
(Full events saved in `~/rosa-lab/evidence/A1.txt`.)

---

### A2. Git URL
ANSWER: `https://github.com/korabcenaj/test-app` (no explicit `ref` set). Build `hello-1` commit is `04ea139e9bb71c2d5a54f195fa0580c071ea2579`.
CONFIDENCE: verified
COMMAND(S):
```bash
oc get buildconfig hello -o jsonpath='{.spec.source.git.uri}{"\n"}{.spec.source.git.ref}{"\n"}'
oc get build hello-1 -o jsonpath='{.spec.revision.git.commit}{"\n"}'
```
OUTPUT:
```text
https://github.com/korabcenaj/test-app

04ea139e9bb71c2d5a54f195fa0580c071ea2579
```

---

### A3. Route
ANSWER: Host matches expected (`hello-korabcenaj-dev.apps.rm1.0a51.p1.openshiftapps.com`), edge TLS with `Redirect`. HTTP returns `302 Found` to HTTPS; HTTPS returns `Hello from OpenShift`.
CONFIDENCE: verified
COMMAND(S):
```bash
oc get route hello -o jsonpath='{.spec.host}{"\n"}'
oc get route hello -o jsonpath='{.spec.tls}{"\n"}'
curl -sI http://hello-korabcenaj-dev.apps.rm1.0a51.p1.openshiftapps.com | head -5
curl -s https://hello-korabcenaj-dev.apps.rm1.0a51.p1.openshiftapps.com
```
OUTPUT:
```text
HOST=hello-korabcenaj-dev.apps.rm1.0a51.p1.openshiftapps.com
{"insecureEdgeTerminationPolicy":"Redirect","termination":"edge"}

HTTP/1.1 302 Found
content-length: 0
location: https://hello-korabcenaj-dev.apps.rm1.0a51.p1.openshiftapps.com/
cache-control: no-cache

Hello from OpenShift
```

---

### A4. Current resources on `hello`
ANSWER: Explicit requests/limits are set: **yes** (`requests: cpu 50m, memory 64Mi`; `limits: cpu 200m, memory 128Mi`). Cgroup v2 inside `pod/hello-5bbfb9896c-8j7gt` confirms `memory.max = 134217728` and `cpu.max = 20000 100000`. LimitRange defaults remain `1` CPU / `1000Mi` limits and `10m` CPU / `64Mi` requests.
CONFIDENCE: verified
COMMAND(S):
```bash
oc get deployment hello -o jsonpath='{.spec.template.spec.containers[0].resources}{"\n"}'
oc get limitrange -o yaml
POD=$(oc get pods -l deployment=hello --field-selector=status.phase=Running -o name | head -1)
oc exec $POD -- cat /sys/fs/cgroup/memory.max
oc exec $POD -- cat /sys/fs/cgroup/cpu.max
```
OUTPUT:
```text
{"limits":{"cpu":"200m","memory":"128Mi"},"requests":{"cpu":"50m","memory":"64Mi"}}
LimitRange resource-limits: default cpu=1, memory=1000Mi; defaultRequest cpu=10m, memory=64Mi
POD=pod/hello-5bbfb9896c-8j7gt
134217728
20000 100000
```

---

### A5. Reproduce `runAsUser: 0` rejection without creating anything
ANSWER: Client dry-run YAML saved to `~/rosa-lab/evidence/rootpod.yaml`. Server dry-run reproduced the `Forbidden` SCC rejection with no pod created.
CONFIDENCE: verified
COMMAND(S):
```bash
oc run rootpod --image=registry.access.redhat.com/ubi9/ubi-minimal \
  --overrides='{"spec":{"securityContext":{"runAsUser":0}}}' \
  --dry-run=client -o yaml -- sleep 300 > ~/rosa-lab/evidence/rootpod.yaml
oc run rootpod --image=registry.access.redhat.com/ubi9/ubi-minimal \
  --overrides='{"spec":{"securityContext":{"runAsUser":0}}}' \
  --dry-run=server -o yaml -- sleep 300
```
OUTPUT:
```text
Error from server (Forbidden): pods "rootpod" is forbidden: unable to validate against any security context constraint: [
  ...
  provider "anyuid": Forbidden: not usable by user or serviceaccount,
  provider restricted-v2: .containers[0].runAsUser: Invalid value: 0: must be in the ranges: [1001820000, 1001829999],
  provider restricted-v3: .spec.hostUsers: Invalid value: null: Host Users must be set to false,
  provider restricted-v3: .containers[0].runAsUser: Invalid value: 0: must be in the ranges: [1000, 65534],
  ...
  provider "privileged": Forbidden: not usable by user or serviceaccount
]
```
(Full error saved in `~/rosa-lab/evidence/A5-server.txt`.)

---

### A6. Sandbox expiration
ANSWER: User reports the sandbox was started today (`2026-12-24`), so 30 days from today is **`2027-01-23`**. Cluster metadata has no explicit expiry label/annotation; `creationTimestamp` is `2026-12-23T21:27:50Z` (+30 days = `2027-01-22T21:27:50Z`).
CONFIDENCE: inferred
COMMAND(S):
```bash
oc get project korabcenaj-dev -o yaml
```
OUTPUT:
```text
creationTimestamp: "2026-12-23T21:27:50Z"
No expiration label/annotation found in metadata.labels or metadata.annotations.
User input: "it was started today so 30 days from today" (2026-12-24 + 30 days = 2027-01-23)
```
(Full YAML saved in `~/rosa-lab/evidence/A6.txt`.)

---

### A7. `restricted-v3` usability
ANSWER: `oc auth can-i use scc/restricted-v3` returned `yes`. Server dry-run for `userns-test` with `hostUsers: false` was **accepted**, and admission recorded `openshift.io/scc: restricted-v2` (with `runAsUser: 1001820000` and `hostUsers: false` kept in spec).
CONFIDENCE: verified
COMMAND(S):
```bash
oc auth can-i use scc/restricted-v3
oc run userns-test --image=registry.access.redhat.com/ubi9/ubi-minimal \
  --overrides='{"spec":{"hostUsers":false}}' --dry-run=server -o yaml -- sleep 600
```
OUTPUT:
```text
yes

openshift.io/scc: restricted-v2
spec.hostUsers: false
spec.containers[0].securityContext.runAsUser: 1001820000
spec.securityContext.fsGroup: 1001820000
spec.securityContext.seLinuxOptions.level: s0:c43,c7
```
(Full YAML saved in `~/rosa-lab/evidence/A7.txt`.)

---

### B. Short-lived `userns-test` pod (Phase B)
ANSWER: Pod was created under `restricted-v2` with `hostUsers: false`, pulled the image, and **failed to start** in `runc` (`chown /dev/stdout: invalid argument`) because `restricted-v2` assigned UID `1001820000` (outside the user namespace's mapped range). Pod was deleted cleanly afterward.
CONFIDENCE: verified
COMMAND(S):
```bash
oc run userns-test --image=registry.access.redhat.com/ubi9/ubi-minimal \
  --overrides='{"spec":{"hostUsers":false}}' -- sleep 600
oc wait --for=condition=Ready pod/userns-test --timeout=90s
oc get pod userns-test -o jsonpath='{.metadata.annotations.openshift\.io/scc}{"\n"}{.spec.hostUsers}{"\n"}'
oc exec userns-test -- cat /proc/self/uid_map
oc exec userns-test -- id
oc describe pod userns-test | tail -20
oc delete pod userns-test
oc get pods
```
OUTPUT:
```text
pod/userns-test created
error: timed out waiting for the condition on pods/userns-test (WAIT_FAILED=1)
openshift.io/scc: restricted-v2
hostUsers: false
/proc/self/uid_map: container not found ("userns-test")
id: container not found ("userns-test")
Event Warning Failed: runc create failed: unable to start container process: error during container init: unable to setup user: chown /dev/stdout: invalid argument
(Also warning: "config.json has both a userns path to join and a matching userns mapping specified")
pod "userns-test" deleted from korabcenaj-dev namespace
Remaining pods: hello-1-build (Completed), hello-5bbfb9896c-8j7gt (1/1 Running), hello-5bbfb9896c-vrvmn (1/1 Running)
```
(Full output saved in `~/rosa-lab/evidence/B.txt`.)

---

## Questions only you can answer
1. What is the **exact expiration date** shown on the Red Hat Developer Sandbox web page? (Cluster metadata only has `creationTimestamp: 2026-12-23T21:27:50Z`.)
2. Do you give an explicit **"yes"** to run **Phase B** (create the temporary `userns-test` pod with `hostUsers: false`, inspect `/proc/self/uid_map`, `id`, and events, then delete it)?
