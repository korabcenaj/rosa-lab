# ROSA lab notes


---

## Session Log — 2026-12-24

> Note: Entries below consolidate verified facts from the initial Red Hat Developer Sandbox session. Unknown details (such as the exact Git URL, Route hostname, or earlier step dates) are marked `TODO`.

### 1. Overview

**Goal:** Learn OpenShift security defaults, resource limits, scaling, and delivery pipelines starting from a tiny Flask app (`hello`) deployed from Git via Source-to-Image (S2I). In parallel, connect these platform features back to Linux primitives (namespaces, cgroups v2, capabilities) implemented in the `mini` toy Go container runtime on RHEL 10 homelab machines.

**Environment:** Red Hat free trial environment (looks like the Developer Sandbox). Working project is `korabcenaj-dev`; cluster-wide administration is disabled.

**Achieved so far:**
- Verified client/server versions, RBAC boundaries, visible projects, and namespace resource quotas.
- Deployed the `hello` Flask app (`app.py` + `requirements.txt`) from Git using `oc new-app` and S2I.
- Exposed the app with an OpenShift `Route` and configured edge TLS termination with HTTP-to-HTTPS redirect (302 → 200 `"Hello from OpenShift"`).
- Inspected the running pod's security context (`restricted-v2`, UID `1001820000`, GID `0`, zeroed capabilities, `NoNewPrivs=1`), cgroup namespace (`0::/`), and initial LimitRange defaults (`1` CPU, `1000Mi` / `memory.max` = `1048576000`).
- Set explicit requests/limits on `hello` (`50m`/`64Mi` requests, `200m`/`128Mi` limits), confirmed by cgroup v2 (`memory.max` = `134217728`, `cpu.max` = `20000 100000`).
- Confirmed that running a pod with `runAsUser: 0` via `oc run rootpod ... --overrides='{"spec":{"securityContext":{"runAsUser":0}}}'` is rejected by SCC admission rules. (Step 5 inspection of SCCs has not been run yet.)

---

### 2. Environment Facts

| Item | Verified value |
| --- | --- |
| `oc` client version | `5.0.6` |
| OpenShift server version | `4.22.25` |
| Kubernetes version | `v1.35.10` |
| Access level | Regular user (not cluster-admin). `oc auth can-i '*' '*' --all-namespaces` → `no`. Listing nodes is forbidden. Can create deployments, cannot create new projects. |
| Working project | `korabcenaj-dev` |
| Other visible projects | `openshift-virtualization-os-images`, `sandbox-shared-models` (treat as read-only) |
| Build quota (`korabcenaj-dev`) | `3` CPU / `14Gi` memory requests |
| Deploy quota (`korabcenaj-dev`) | `3` CPU / `30Gi` memory requests; `30` CPU / `30Gi` memory limits |
| Storage quota (`korabcenaj-dev`) | `10` PVCs, `80Gi` storage, `15Gi` ephemeral storage |
| GPU quota (`korabcenaj-dev`) | `0` GPUs |
| App | `hello` (Flask: `app.py` + `requirements.txt`) |
| Route URL | `hello-korabcenaj-dev.apps.rm1.0a51.p1.openshiftapps.com` `[evidence]` |
| Git repo URL | `https://github.com/korabcenaj/test-app` (commit `04ea139e9bb71c2d5a54f195fa0580c071ea2579`) `[evidence]` |
| Trial expiry date | **`2027-01-23`** `[evidence]` (welcome email `Thu, Dec 24, 2026 at 2:38 PM CET`: *"30 days left"*; graphic alt text says `60 days` — likely template bug; conservative `creationTimestamp` + 30d = `2027-01-22`) |

---

### 3. Timeline

#### Step 1 — before `13:42Z`, no per-step timestamp: Check versions, access, projects, and quotas

```bash
oc login --token=<REDACTED> --server=<REDACTED>
oc version
oc auth can-i '*' '*' --all-namespaces
oc get nodes
oc projects
oc get resourcequota -n korabcenaj-dev
```

- **Expected:** Confirm we are logged in as a regular sandbox user and see what limits apply before deploying anything.
- **Actually happened:** Client `oc 5.0.6`, Server OpenShift `4.22.25`, Kubernetes `v1.35.10`. `oc auth can-i '*' '*' --all-namespaces` returned `no`. Listing nodes was forbidden. Three projects visible: `korabcenaj-dev` (ours), `openshift-virtualization-os-images`, and `sandbox-shared-models`. Quotas in `korabcenaj-dev`: build `3` CPU / `14Gi` memory requests; deploy `3` CPU / `30Gi` requests and `30` CPU / `30Gi` limits; `10` PVCs, `80Gi` storage, `15Gi` ephemeral; `0` GPUs.
- **What it means:** OpenShift is built for multi-tenancy. Even a single sandbox user is boxed into a project with strict RBAC and resource quotas so one workload cannot starve or inspect the rest of the cluster.

> **TRY IT:** Run `oc auth can-i create deployments -n korabcenaj-dev` and `oc auth can-i create projects`.
> **Expected output:** `yes` for deployments, `no` for projects.

#### Step 2 — `2026-12-24T13:42:53Z` (`build hello-1` completed `13:43:50Z`) `[evidence]`: Deploy `hello` from Git using S2I

```bash
oc new-app python~<git-url> --name=hello
```

- **Expected:** OpenShift pulls the Python builder image, clones the Git repo (`app.py` + `requirements.txt`), builds a container image, and starts a pod.
- **Actually happened:** The build took `57s`. `oc new-app` created a `BuildConfig`, `Build`, `ImageStream`, `Deployment`, `ReplicaSets` (the older one scaled to `0` after the image trigger rolled out the new one), and a `Service`. A `DeploymentConfig` deprecation warning appeared, which is harmless.
- **What it means:** Unlike plain Kubernetes where you usually build and push an image outside the cluster, OpenShift integrates the build-to-deploy pipeline directly via `BuildConfig` + `ImageStream`. When the `ImageStream` updates, the `Deployment` trigger automatically rolls out a new `ReplicaSet` and scales the old one down to `0`.

> **TRY IT:** Run `oc get bc,build,is,deploy,rs,svc -l app=hello -n korabcenaj-dev`.
> **Expected output:** Lists the `BuildConfig`, `Build`, `ImageStream`, `Deployment`, two `ReplicaSets` (one with `DESIRED 0`), and `Service` for `hello`.

#### Step 3 — Route `2026-12-24T13:46:55Z`, TLS patch `2026-12-24T13:51:49Z` `[evidence]`: Expose the Route and enable edge TLS with redirect

```bash
oc expose service/hello
oc patch route/hello -p '{"spec":{"tls":{"termination":"edge","insecureEdgeTerminationPolicy":"Redirect"}}}'
curl -i http://<route-host>
curl -i https://<route-host>
```

*(Note: verify the exact `oc expose` / `oc patch` / `curl` invocations and `<route-host>` in your shell history; marked `TODO` in Section 7.)*

- **Expected:** Plain HTTP traffic redirects to HTTPS, and HTTPS returns the Flask app response.
- **Actually happened:** HTTP returned `302` redirecting to HTTPS. HTTPS returned `"Hello from OpenShift"`.
- **What it means:** With `edge` TLS, OpenShift's router terminates TLS at the ingress layer and forwards plaintext HTTP to the Service/pod inside the cluster network. Setting `insecureEdgeTerminationPolicy: Redirect` ensures browsers and clients do not accidentally stay on unencrypted HTTP.

> **TRY IT:** Run `curl -sI http://<route-host> | head -n 5` and `curl -s https://<route-host>`.
> **Expected output:** First command shows `HTTP/1.1 302 Found` with a `Location: https://...` header; second command prints `Hello from OpenShift`.

#### Step 3d — **DONE** `[evidence]` / `[user-reported]`: Test `runAsUser: 0` rejection and inspect SCCs

```bash
oc run rootpod --image=registry.access.redhat.com/ubi9/ubi-minimal \
  --overrides='{"spec":{"securityContext":{"runAsUser":0}}}' -- sleep 300
# Reproduce equivalent YAML without creating the pod:
# oc run rootpod ... --overrides='{"spec":{"securityContext":{"runAsUser":0}}}' --dry-run=client -o yaml
```

- **Actually happened:** Rejected as `Forbidden` by SCC admission `[evidence]`.
  - `restricted-v2` requires UID in `1001820000-1001829999` `[evidence]`.
  - `restricted-v3` requires `hostUsers=false` and UID `1000-65534` `[evidence]`.
  - `anyuid`, `privileged`, and others are `"not usable by user or serviceaccount"` (no RBAC permission to use them) `[evidence]`.

#### Step 4a — `2026-12-24` (no per-step timestamp): Inspect pod security context, cgroup namespace, and default LimitRange values

```bash
oc exec deploy/hello -- id
oc exec deploy/hello -- grep -E 'Cap(Prm|Eff)|NoNewPrivs' /proc/1/status
oc exec deploy/hello -- cat /proc/self/cgroup
oc exec deploy/hello -- cat /sys/fs/cgroup/memory.max
```

*(Note: inspected via `oc exec`, never `oc rsh`; process status was read from `/proc/1/status` `[user-reported]`.)*

- **Expected:** See what user ID, capabilities, privilege flags, and cgroup limits OpenShift enforces by default on a normal web app pod.
- **Actually happened:** Pod runs under SCC `restricted-v2` with `uid 1001820000`, `gid 0`. `CapPrm` and `CapEff` are all zero. `NoNewPrivs` is `1`. `/proc/self/cgroup` shows `0::/`. Before explicit limits were set, the LimitRange defaults applied (`1` CPU, `1000Mi` / `memory.max` = `1048576000`).
- **What it means:** OpenShift assumes workloads are untrusted by default. Even if an app process is compromised, it has no root UID, no Linux capabilities, cannot gain privileges via setuid binaries (`NoNewPrivs: 1`), cannot see host cgroup layout (`0::/`), and is capped at `1000Mi` of memory.

> **TRY IT:** Run `oc exec deploy/hello -- sh -c 'id; cat /proc/self/cgroup; cat /sys/fs/cgroup/memory.max'`.
> **Expected output:** `uid=1001820000(...) gid=0(root)`, `0::/`, and `134217728` (now that Step 4b set explicit `128Mi` limit).

#### Step 4b — `2026-12-24T13:56:45Z` `[inferred]` (from ReplicaSet creation): Set explicit CPU/memory requests and limits on `hello`

```bash
oc set resources deploy/hello --requests=cpu=50m,memory=64Mi --limits=cpu=200m,memory=128Mi
oc exec deploy/hello -- cat /sys/fs/cgroup/memory.max
oc exec deploy/hello -- cat /sys/fs/cgroup/cpu.max
```

- **Expected:** Replace the LimitRange defaults (`1` CPU, `1000Mi`) with explicit requests (`50m` CPU, `64Mi` memory) and limits (`200m` CPU, `128Mi` memory), and see the kernel cgroup v2 files update accordingly.
- **Actually happened:** `hello` rolled out with the new resources. The cgroup v2 files confirmed it: `memory.max` is `134217728` (`128Mi`) and `cpu.max` is `20000 100000` (`200m` = 20ms per 100ms period) `[evidence]`.
- **What it means:** Kubernetes resource limits map straight into Linux cgroups v2 control files inside the container's cgroup namespace.

> **TRY IT:** Run `oc exec deploy/hello -- sh -c 'cat /sys/fs/cgroup/memory.max; cat /sys/fs/cgroup/cpu.max'`.
> **Expected output:** `134217728` and `20000 100000`.

#### Step 4c — OOM kill (container started `2026-12-24T13:56:51Z`, finished `14:01:13Z`) `[user-reported]`

```bash
oc exec $POD -- python3 -c "x='a'*(300*1024*1024); print(len(x))"
```

- **Actually happened:** Exit code `137`, Reason `OOMKilled`, Restart Count `1` `[user-reported]`. The whole container restarted. `memory.events` showed all zeros afterwards because the restarted container has a fresh cgroup `[user-reported]`.

#### Step 4d — CPU throttling `[user-reported]`

| Metric | Before | After 10s busy loop |
| --- | --- | --- |
| `nr_periods` | `25` | `131` |
| `nr_throttled` | `5` | `106` |
| `throttled_usec` | `449762` | `8505822` |
| `usage_usec` | `375461` | `2434595` |

- **Derived:** About `2.06 s` of CPU (`2434595 - 375461 = 2059134 usec`) in about `10.6 s` (`131 - 25 = 106` periods × `100ms`), roughly **`19.4%`**, matching the `200m` CPU limit `[inferred]`.

#### Step 5 — Resilience (probes, replicas, outage tests) `[evidence]`

- Probes added at `2026-12-24T14:08:53Z` and `14:08:55Z` (one rollout each) `[inferred]` (from ReplicaSet creation timestamps in `evidence.md` A1).
- Scaled to `2` replicas at an unknown time `[evidence]` (currently `replicas: 2`).

| Scenario | Replicas | Probes | Total requests | Non-200 | Longest outage (s) | Notes |
| --- | --- | --- | --- | --- | --- | --- |
| A (`A-baseline`) | 1 | none | 58 | 5 (`503`) | `4.658` | Single pod deleted `[evidence]` |
| B (`B-probes-1replica`) | 1 | readiness + liveness | 56 | 7 (`503`) | `6.498` | Single pod deleted `[evidence]` |
| C (`C-probes-2replicas`) | 2 | readiness + liveness | 57 | 5 (`503`) | `4.698` | `oc delete pod -l deployment=hello` deleted **both** pods at once `[evidence]` |
| C2 (`C2-kill-one-pod`) | 2 | readiness + liveness | 57 | 0 | `0.000` | Deleted **one** pod; no `503` seen; second replica absorbed traffic `[inferred]` |
| D (`D-oom-2replicas`) | 2 | readiness + liveness | 59 | 0 | `0.000` | `OOMKilled` (`137`) on 1 pod; other replica stayed `1/1 Running` (`RESTARTS=0`) and absorbed traffic `[inferred]` |

- **UTC timestamps (`evidence/step5/actions.log`) `[evidence]`:**
  - Scenario C: start `2026-12-24T19:36:37.546Z`, delete `19:36:47.558Z`, finished `19:37:39.233Z`.
  - Scenario D: start `2026-12-24T19:43:57.521Z`, OOM exec `19:44:07.530Z` (exit `137` at `19:44:09.941Z`), finished `19:44:59.644Z`.
  - Scenario A: prep `2026-12-24T20:06:27.703Z` (`scale=1`, remove probes), start `20:06:34.625Z`, delete `20:06:44.635Z`, finished `20:07:36.258Z`.
  - Scenario B: prep `2026-12-24T20:23:29.250Z` (add probes), start `20:23:41.430Z`, delete `20:23:51.440Z`, finished `20:24:42.115Z`, restore `scale=2` at `20:24:43.854Z`.
  - Scenario C2: prep `2026-12-24T21:24:26.853Z` (add probes, `scale=2`), start `21:24:40.965Z`, delete `pod/hello-5bbfb9896c-d99nn` at `21:24:50.976Z`, finished `21:25:42.975Z`.
- **Conclusions:**
  - Replicas protect against partial failure, not total failure (C vs C2) `[evidence]`.
  - Two replicas did not shorten recovery in C: both replacements started in parallel `[inferred]`.
  - Probes did not shorten the outage; B was ~`2 s` longer than A, but `n=1` and resolution is ~`1 s`, so the difference is within noise `[inferred]`.
  - Why D showed no errors is not measured; a plausible explanation is router retries plus an unchanged pod IP across a container restart `[inferred]`.
- **Caveats:** `n=1` per scenario; effective rate ~`1 req/s` (not `2`, because TLS handshake adds ~`0.5 s` per request); C2 used a graceful `oc delete pod`, which removes the pod from endpoints first, so it is easier than a hard crash or node loss.
- **Lesson:** Replicas handle partial failure, probes protect rollouts, and neither helps if everything dies at once.

#### Step 5E — Bad-readiness probe experiment (`E-bad-readiness.log`) `[evidence]` / `[user-reported]`

- Readiness probe was set to a nonexistent path while `probe.sh` ran `90 s`.
- **Observed log (`evidence/step5/E-bad-readiness.log`) `[evidence]`:** Total requests `85`, HTTP `200`: `85`, non-200: `0`, longest outage: `0.000 s`.
- **User-reported rollout behavior `[user-reported]`:** The rollout hung, the new pod stayed `0/1 Running` while old pods kept serving, and the Route kept returning `200`. Afterwards the readiness probe was restored to `/health` and the rollout completed.
- **Conclusion:** A readiness probe stops a broken release from taking traffic `[evidence]`.

#### Step 6 — HorizontalPodAutoscaler (HPA) `[evidence]` / `[user-reported]`

```bash
oc autoscale deployment/hello --min=2 --max=5 --cpu-percent=70
# Load: 150 s busy loop in ONE pod via oc exec
# timeout 150 sh -c "while :; do :; done"
```

- **Verified from `evidence/hpa-final.yaml` `[evidence]`:**
  - Created: `2026-12-24T21:50:16Z` (`minReplicas: 2`, `maxReplicas: 5`, target `cpu` `averageUtilization: 70`).
  - `AbleToScale` / `ScalingActive` transitioned to `True` at `2026-12-24T21:50:31Z`.
  - `ScalingLimited` (`TooFewReplicas`) transitioned to `True` at `2026-12-24T21:55:01Z`.
  - Final state: `currentReplicas: 2`, `desiredReplicas: 2`, `currentMetrics` `cpu` `averageUtilization: 2` (`averageValue: 1m`), `lastScaleTime: 2026-12-24T22:02:01Z`.
- **User-reported behavior `[user-reported]`:** Scaled up toward max `5` during the `150 s` busy loop; average CPU stayed above target because the busy pod kept burning while new pods idled; scale-down waits ~`5 min` after load stops. HPA was deleted afterwards, leaving `hello` at `2` replicas with both probes.
- **Live rerun capture (`2026-12-25`, `evidence/hpa-live.log` & `hpa-describe.txt`) `[evidence]`:** Re-ran `oc autoscale deployment/hello --min=2 --max=5 --cpu-percent=70` with a `120 s` busy loop in `pod/hello-5bbfb9896c-6vf99` (poll every `15 s`):

  | UTC time | Age | `TARGETS` | `REPLICAS` |
  | --- | --- | --- | --- |
  | `14:45:19Z` | `1s` | `<unknown>/70%` | `0` *(busy loop start)* |
  | `14:45:35Z` | `18s` | `2%/70%` | `2` |
  | `14:45:53Z` | `35s` | `162%/70%` | `2` |
  | `14:46:09Z` | `52s` | **`202%/70%`** *(peak)* | **`4`** |
  | `14:46:26Z` | `69s` | `201%/70%` | **`5`** *(max)* |
  | `14:46:43Z` | `86s` | `134%/70%` | `5` |
  | `14:47:00Z` | `102s` | `102%/70%` | `5` |
  | `14:47:16Z` | `119s` | `81%/70%` | `5` *(loop ended `14:47:21Z`, exit `124`)* |
  | `14:47:33Z` | `2m16s` | `82%/70%` | `5` |
  | `14:47:50Z` | `2m32s` | `29%/70%` | `5` |
  | `14:48:06Z` | `2m49s` | `2%/70%` | `5` *(held at 5 during scale-down window)* |

  HPA deleted and `hello` scaled back to `2` replicas cleanly `[evidence]`.

#### Step 7 — NetworkPolicy (`2026-12-24`) `[evidence]` / `[user-reported]`

- **Existing Sandbox-managed policies (`evidence/networkpolicy-final.yaml`) `[evidence]`:** `korabcenaj-dev` already has 10 policies labelled `toolchain.dev.openshift.com/provider=codeready-toolchain` (all ingress):
  `allow-from-codeready-workspaces-operator`, `allow-from-console-namespaces`, `allow-from-dev-sandbox-managed-ns`, `allow-from-olm-namespaces`, `allow-from-openshift-ingress`, `allow-from-openshift-monitoring`, `allow-from-openshift-virtualization-namespaces`, `allow-from-redhat-ods-app-to-mariadb`, `allow-from-redhat-ods-app-to-mm`, `allow-same-namespace`. Most select all pods (`podSelector {}`). The router is allowed via namespace label `network.openshift.io/policy-group: ingress`. Do not delete them (Sandbox-managed; may be recreated; some support Dev Spaces).
- **Commands:**
  ```bash
  oc get networkpolicy
  oc apply -f manifests/np-deny-hello.yaml
  oc apply -f manifests/np-nettest-deny-egress.yaml
  oc apply -f manifests/np-nettest-allow-dns.yaml
  oc apply -f manifests/np-nettest-allow-hello.yaml
  ```
- **Policy YAMLs (`~/rosa-lab/manifests/*.yaml`) `[evidence]`:**
  ```yaml
  # np-deny-hello.yaml
  apiVersion: networking.k8s.io/v1
  kind: NetworkPolicy
  metadata:
    name: hello-deny-all-ingress
  spec:
    podSelector:
      matchLabels:
        deployment: hello
    policyTypes:
    - Ingress
  ```
  ```yaml
  # np-nettest-deny-egress.yaml
  apiVersion: networking.k8s.io/v1
  kind: NetworkPolicy
  metadata:
    name: nettest-deny-egress
  spec:
    podSelector:
      matchLabels:
        run: nettest
    policyTypes:
    - Egress
  ```
  ```yaml
  # np-nettest-allow-dns.yaml
  apiVersion: networking.k8s.io/v1
  kind: NetworkPolicy
  metadata:
    name: nettest-allow-dns
  spec:
    podSelector:
      matchLabels:
        run: nettest
    policyTypes:
    - Egress
    egress:
    - to:
      - namespaceSelector:
          matchLabels:
            kubernetes.io/metadata.name: openshift-dns
      ports:
      - {protocol: UDP, port: 53}
      - {protocol: TCP, port: 53}
      - {protocol: UDP, port: 5353}
      - {protocol: TCP, port: 5353}
  ```
  ```yaml
  # np-nettest-allow-hello.yaml
  apiVersion: networking.k8s.io/v1
  kind: NetworkPolicy
  metadata:
    name: nettest-allow-hello
  spec:
    podSelector:
      matchLabels:
        run: nettest
    policyTypes:
    - Egress
    egress:
    - to:
      - podSelector:
          matchLabels:
            deployment: hello
      ports:
      - {protocol: TCP, port: 8080}
  ```
- **Part 1 — Additive ingress `[user-reported]`:** With `allow-same-namespace` and `allow-from-openshift-ingress` present, adding `hello-deny-all-ingress` changed nothing. A test pod in the same namespace still reached `hello:8080`, and the Route still returned `200`. NetworkPolicies are **additive** (union of all matching allows), so a deny cannot override an existing allow. Policy removed afterwards.
- **Part 2 — Egress on `nettest` (`run=nettest`, `evidence/networkpolicy-errors.txt`) `[evidence]`:**
  - **2a (`nettest-deny-egress`):** By name: `curl: (28) Resolving timed out after 5000 milliseconds` (`RC=28`). By Service IP (`172.30.124.32`): `curl: (28) Connection timed out after 5000 milliseconds` (`RC=28`). DNS breaks first.
  - **2b (`nettest-allow-dns`):** Name resolves again, connection still blocked: `curl: (28) Connection timed out after 5000 milliseconds` (`RC=28`).
  - **2c (`nettest-allow-hello`):** `http://hello:8080/` → `Hello from OpenShift` (`RC=0`). `https://example.com` → `curl: (28) Failed to connect to example.com port 443: Connection timed out` (`RC=28`).
- **Cleanup `[user-reported]`:** `nettest` pod and the three `nettest-*` policies were deleted; only the 10 Sandbox policies remain.

#### Step 8 — Manifest export (`2026-12-25`, `~/rosa-lab/export.sh`, `~/rosa-lab/manifests/hello/`) `[user-reported]`

- Script `~/rosa-lab/export.sh` uses `jq` to strip cluster-generated fields (`uid`, `resourceVersion`, `managedFields`, `status`, `clusterIP`) and writes YAML plus `kustomization.yaml` into `~/rosa-lab/manifests/hello/` (alongside `np-*.yaml`).
- **Lesson 1 (empty webhook triggers):** Blanking webhook secrets in `BuildConfig` left empty `github` and `generic` triggers; `oc apply -k . --dry-run=server` rejected it (`"must provide a value for at least one of secret or secretReference"`), even though a secret grep had passed. Fix: keep only `ConfigChange` and `ImageChange` triggers. Server dry-run catches invalid objects that a grep cannot `[user-reported]`.
- **Lesson 2 (digest pin):** The `Deployment` pinned the image by digest (`image-registry.openshift-image-registry.svc:5000/korabcenaj-dev/hello@sha256:...`), which is cluster-specific. Fix: rewrite it to `:latest` and let the `ImageStream` trigger annotation resolve it `[user-reported]`.
- **Harmless warning:** `"last-applied-configuration"` missing warnings are expected because the export strips that annotation on purpose `[user-reported]`.
- **Result:** Five objects report `"configured (server dry run)"`, zero secret grep matches. HPA manifest is hand-written and commented out in `kustomization.yaml` (an HPA and a fixed replica count conflict) `[user-reported]`.

#### Step 9 — Tekton pipeline, stage 1 (`2026-12-25`, `~/rosa-lab/tekton/`) `[evidence]` / `[user-reported]`

- **Capabilities check `[user-reported]`:** Tekton (OpenShift Pipelines) is available (`oc auth can-i create pipelines.tekton.dev` = `yes`, ServiceAccount `pipeline` exists). **Argo CD is NOT available** (no `applications.argoproj.io`; `can-i` = `no`). The `argoproj.io` resources present are **Argo Workflows** (`workflows`, `workflowtemplates`, `cronworkflows`), a different tool. Regular users cannot install Argo CD (needs cluster-scoped CRDs).
- **Pitfall `[user-reported]`:** Short name `pipelines` hits `pipelines.pipelines.kubeflow.org` (cannot list). Always use `pipelines.tekton.dev` and `pipelineruns.tekton.dev`.
- **Built-in tasks `[user-reported]`:** Ready-made tasks live in namespace `openshift-pipelines` (`git-clone`, `buildah`, `git-cli`, `opc`, `helm-upgrade-*`, `argocd-task-sync-and-wait`, etc.). No `ClusterTasks`; referenced via the `cluster` resolver.
- **Pipeline `hello-ci` (`~/rosa-lab/tekton/pipeline.yaml`) `[user-reported]`:** `git-clone` via `cluster` resolver (`URL`, `REVISION`, `DELETE_EXISTING`, workspace `output`), then a `pytest` task in `registry.access.redhat.com/ubi9/python-311` running `python -m pytest -q`. Workspace via `volumeClaimTemplate` (`1Gi`, `gp3`) so each run's PVC lives and dies with its `PipelineRun`.

| Run | Commit cloned | Status | Timings / Notes | Source |
| --- | --- | --- | --- | --- |
| Run 1 (`hello-ci-c4rhh`) | `04ea139e9bb71c2d5a54f195fa0580c071ea2579` | Failed (`"no tests ran"`) | ~`38 s` total (clone ~`20 s`, test ~`6 s`); `pytest` exit code `5` (no tests collected) failed step under `set -e` | `[user-reported]` |
| Run 2 (`hello-ci-4cfpb`) | `04ea139e9bb71c2d5a54f195fa0580c071ea2579` | Failed (`"no tests ran"`) | ~`27 s` total; identical commit hash pointed at Git side, not pipeline | `[user-reported]` |
| Run 3 (`hello-ci-cd94j`) | `58b53a56bfc6ae2254a2dbfd19491e34db64d152` | **`Succeeded`** (`2 passed in 0.11s`) | `2026-12-25T14:28:38Z` → `14:29:09Z` UTC (~`31 s`) | `[evidence]` (`evidence/tekton/run3.yaml`, `run3.log`) |

- **Root cause & fix (`evidence/tekton/diagnosis.md`) `[evidence]`:** Cause #2 — `tests/test_app.py` was committed locally (`58b53a5 Add tests for / and /health`) and passed locally (`2 passed in 0.47s`), but was never pushed to `github/master` (no upstream tracking branch set). Fixed with `git -C /home/dev/Documents/rhel/oc/test-app push -u github master`.
- **PVCs after Run 3 `[evidence]`:** `pvc-6fd4bf3333` (`1Gi RWO Bound`) and `pvc-da719e0bbd` (`1Gi RWO Bound`). `hello-ci-cd94j` kept as evidence (its PVC lives as long as the run).
- **Stage 2 (`hello-ci-l7s2w`, `2026-12-25`, `evidence/tekton/stage2.log` & `stage2.yaml`) `[evidence]`:** Extended `hello-ci` with `build` (`oc start-build hello --commit=$(tasks.clone.results.COMMIT) --follow` + `oc rollout status`) and `smoke-test` (`curl -sf http://hello:8080/health` and `/`).
  - **Gotcha:** `git-clone` exports uppercase `COMMIT` (not `commit`). First attempt `hello-ci-tz7g6` failed immediately with `InvalidTaskResultReference`; deleted and fixed.
  - **Result (`hello-ci-l7s2w`):** **`Succeeded`** end-to-end (`clone` @ `58b53a5` → `test`: `2 passed in 0.10s` → `build`: `deployment "hello" successfully rolled out` → `smoke-test`: `/health` = `ok`, `/` = `Hello from OpenShift`).
  - **Failure test (`hello-ci-failtest-vcls8`, `evidence/tekton/failtest.txt`) `[evidence]`:** Ran `hello-ci` at old commit `04ea139` (no tests). `clone` succeeded, `test` failed (`StepFailed`), and **`build` + `smoke-test` were skipped** (`"PipelineRun was stopping"`). Deleted cleanly afterward.
- **Hardening (`PodDisruptionBudget`, `manifests/hello/pdb-hello.yaml`) `[evidence]`:** Applied `hello-pdb` (`minAvailable: 1`, `selector: deployment=hello`). Status: `MIN AVAILABLE: 1`, `ALLOWED DISRUPTIONS: 1` (protects against losing both replicas during voluntary disruptions).
- **`hello` migrated to `restricted-v3` (`2026-12-25`) `[evidence]`:** Patched `deployment/hello` with `hostUsers: false`, `runAsUser: 1000`, `runAsNonRoot: true`. The ~`940 MB` Python S2I image took >`3m30s` on first pull/idmap shift, then rolled out cleanly onto **both** pods (`hello-5cb987448f-2ffwj`, `hello-5cb987448f-r57kr`, both `Running`/`Ready` under `restricted-v3`). Verified on `hello-5cb987448f-2ffwj`: `/proc/self/uid_map` = `0 2208169984 65536`, `id` = `uid=1000(1000) gid=0(root) groups=0(root),1000`, Route returns `Hello from OpenShift`.
- **Homelab Argo CD manifest (`manifests/argocd-hello-app.yaml`) `[evidence]`:** Created pull-based `Application` manifest for k3s (`automated: {prune: true, selfHeal: true}`, `CreateNamespace=true`).
- **Lab 1 — Stateful PVC (`restricted-v3`) & `CrashLoopBackOff` (`2026-12-25`) `[evidence]`:**
  - Created `pvc/lab-data` (`1Gi RWO gp3`, `Bound` in `13s`) and `deployment/lab-stateful` (`hostUsers: false`, `runAsUser: 1000`, `runAsNonRoot: true`, `fsGroup: 1000`). `/proc/self/uid_map`: `0 609943552 65536`; `/data`: `drwxrwsr-x. 3 root 1000` (setgid).
  - Persistence confirmed across pod replacement (`2mlrv` → `plszk`); kubelet added `g+w` on remount (`-rw-r--r--` → `-rw-rw-r--`, `1000:1000`).
  - Induced `CrashLoopBackOff` (`exit 42`): old pod `plszk` stayed `1/1 Running` (`RESTARTS=0`); new pod `r2q9j` hit `Error`/`BackOff` (`RESTARTS=2` in `26s`). Observed CRI-O edge case where `oc logs --previous` returned `unable to retrieve container logs for cri-o://...` on instant crash. Rolled back and deleted `lab-stateful` + `lab-data`.
- **Lab 2B — Sandbox `CronJob` GitOps drift reconciler (`2026-12-25`) `[evidence]`:**
  - Created `configmap/hello-gitops-desired` (`replicas: "2"`) and `cronjob/hello-reconciler` (`*/5 * * * *`, `serviceAccountName: pipeline`).
  - Induced drift (`hello` scaled to `3`), ran `job/hello-reconcile-test` → logged `desired=2 current=3`, `DRIFT DETECTED: scaling hello from 3 -> 2`, `AFTER_RECONCILE=2`.
  - Deleted `job`, `cronjob`, and `configmap` cleanly.
- **Lab 3 — `ResourceQuota` failure drill (`evidence/lab3-quota.txt`) `[evidence]`:** `deployment/lab-quota` (`2` CPU × `2` replicas) applied cleanly but stuck at `1/2` READY with no `Pending` pod. Failure visible only in `ReplicaSet` events: `exceeded quota: compute-deploy, requested: requests.cpu=2, used: requests.cpu=2100m, limited: requests.cpu=3`. Deleted cleanly.
- **Lab 4 — Real Git-backed `CronJob` GitOps (`evidence/lab4-gitops-cronjob.txt`) `[evidence]`:** First try failed (`ose-cli` lacks `git`). Fixed with `initContainer` (`docker.io/alpine/git:latest`) cloning `https://github.com/korabcenaj/rosa-lab` into `/work` + main `ose-cli` running `oc apply -k /work/rosa-lab/manifests/hello`. Self-healed drift **`3 → 2`** in `21 s`. Deleted cleanly.
- **Lab 5 — `ConfigMap` update gotcha (`evidence/lab5-configmap.txt`) `[evidence]`:** Mounted `lab-cfg` as both env var `GREETING` and file `/cfg/greeting`, patched `v1 → v2`. At `t=60s`, env stayed **`v1`** (baked at `execve()`) while `/cfg/greeting` updated live to **`v2`** via atomic `..data` symlink swap (`..2026_12_25_20_27_51...` → `..2026_12_25_20_29_12...`). Deleted cleanly.
- **Lab 6 — `Service` & `EndpointSlice` anatomy (`evidence/lab6-endpoints.txt`) `[evidence]`:** `Service/hello` (`172.30.124.32:8080`) maps to `EndpointSlice/hello-5t2wx` across two AZs (`10.128.9.49` `us-east-1b`, `10.131.22.90` `us-east-1c`, both `ready: true, serving: true, terminating: false`). `last-change-trigger-time: 2026-12-25T20:38:53Z`.
- **Lab 7 — `readOnlyRootFilesystem: true` (`evidence/lab7-rofs.txt`) `[evidence]`:** `touch /fail` failed with `Read-only file system` (`RC=1`; `overlay / ... ro`), while `touch /tmp/ok` succeeded on `emptyDir` (`/tmp xfs rw`). Deleted cleanly.
- **Lab 8 — Graceful shutdown: `SIGTERM` vs `SIGKILL` (`evidence/lab8-sigterm.txt`) `[evidence]`:** Pod ignoring `SIGTERM` (`terminationGracePeriodSeconds: 5`) took **`8s`** to delete (forced `SIGKILL`); pod handling `SIGTERM` cleanly (`terminationGracePeriodSeconds: 30`) took **`3s`**. Both deleted cleanly.
- **Lab 9 — `emptyDir` `sizeLimit: 10Mi` eviction (`evidence/lab9-emptydir.txt`) `[evidence]`:** `dd` wrote `20M` (`0.011 s`, `1.8 GB/s`) with no instant kernel error; pod stayed `Running` for `~40 s`, then at `t=50s` kubelet evicted it (`Evicted: Usage of EmptyDir volume "scratch" exceeds the limit "10Mi".`). Deleted cleanly.
- **Lab 10 — `initContainer` gating (`evidence/lab10-initcontainer.txt`) `[evidence]`:** Held `0/1 Init:0/1` (`PodInitializing` on main container) until `configmap/lab-gate` synced (`~70 s`), then `GATE OPENED!` → `1/1 Running` (`MAIN_CONTAINER_STARTED`). Deleted cleanly.
- **Lab 11 — `Recreate` vs `RollingUpdate` (`evidence/lab11-recreate.txt`) `[evidence]`:** Triggered `VERSION=v1 → v2` under `strategy.type: Recreate`: old `ReplicaSet` scaled `1 → 0` (`35s` ago) and waited **`31 s`** before new `ReplicaSet` scaled `0 → 1` (`4s` ago). Deleted cleanly.

---

### 4. Concepts Learned

#### S2I (Source-to-Image)
S2I takes your source code (`app.py` + `requirements.txt`), combines it with a language builder image (`python`), installs dependencies, and produces a runnable container image inside the cluster—no `Dockerfile` required.
- **Linux mechanism:** Build steps run inside isolated container filesystems and namespaces, producing layered OCI image filesystems (similar to preparing a rootfs directory in `mini` before calling `chroot`/`pivot_root`).

#### ImageStream
An `ImageStream` is an OpenShift abstraction over image tags that tracks internal or external image digests and emits events when a tag changes. That lets a `Deployment` automatically roll out a new `ReplicaSet` after a fresh S2I build (we saw the old `ReplicaSet` scale to `0`).
- **Linux mechanism:** Not a kernel primitive itself; it is a Kubernetes/OpenShift control-plane metadata object that triggers container recreation (new namespaces/cgroups/rootfs) with an updated image digest.

#### Route
An OpenShift `Route` exposes an internal `Service` externally through the cluster's HAProxy-based router, with built-in TLS termination options (`edge`, `passthrough`, `reencrypt`) and HTTP→HTTPS redirect.
- **Linux mechanism:** At the cluster edge, the router runs in Linux userspace/network namespace, binding sockets, terminating TLS, and forwarding packets over the cluster virtual network (veth pairs, routing tables, iptables/nftables, or OVN) to the target pod's network namespace.

#### SCC (Security Context Constraints)
SCCs are OpenShift's policy objects that validate and mutate pod security fields (`runAsUser`, capabilities, `allowPrivilegeEscalation`, `hostUsers`, etc.) at admission time, before scheduling.
- **Linux mechanism:** SCCs translate into the OCI runtime spec fields that your `mini` runtime applies using syscalls: user credentials (`setuid`/`setgid`), capability bounding/effective sets (`capset`/`prctl(PR_CAPBSET_DROP)`), and `prctl(PR_SET_NO_NEW_PRIVS, 1)`.

#### Arbitrary UIDs (and GID `0`)
OpenShift assigns every project a unique UID range (`1001820000-1001829999` in `korabcenaj-dev`) and runs containers with a non-root UID in that range and `gid 0`. Why `gid 0`? Because OpenShift images make app directories group-writable by the root group (`g+rwX`) so an arbitrary UID can write needed files without being UID `0`.
- **Linux mechanism:** The runtime sets process UID/GID with `setresuid`/`setresgid` (and supplementary groups). In `mini`, this is equivalent to spawning the container process as a non-zero UID rather than root, while relying on POSIX file permission bits (group ownership) instead of root override privileges.

#### Cgroup namespace (`0::/`)
Inside the `hello` pod, `/proc/self/cgroup` shows `0::/` instead of a long host path like `/kubepods.slice/...`. That means the container has its own cgroup namespace view where its own cgroup appears as the root (`/`).
- **Linux mechanism:** Created with `CLONE_NEWCGROUP` (via `clone`/`unshare`). In cgroups v2 (single unified hierarchy, the `0::` prefix), this isolates the container's view of the cgroup tree so it cannot inspect sibling containers' paths or names. `mini` stage 1 does not yet use `CLONE_NEWCGROUP`; it is planned for stage 3.

#### Requests vs limits
- **Requests** are what the scheduler reserves on a node (and what quota checks first).
- **Limits** are the hard ceiling enforced on the running container by the kernel.
In `korabcenaj-dev`, our deploy quota allows `3` CPU / `30Gi` requests and `30` CPU / `30Gi` limits—meaning CPU can be heavily overcommitted relative to requests, while memory requests and limits match at `30Gi`.
- **Linux mechanism:** Requests drive Kubernetes scheduling (userspace placement), while limits map directly to cgroups v2 control files inside the container's cgroup (`memory.max`, `cpu.max`).

#### OOM kill
When a container tries to use more memory than its `memory.max` cgroup limit (currently `134217728` bytes = `128Mi` in our `hello` pod), the kernel cannot safely reclaim memory from inside that cgroup and kills a process with `SIGKILL` (exit code `137`). In Step 4c, allocating `300Mi` caused `OOMKilled` (exit `137`), the whole container restarted (`Restart Count: 1`), and `memory.events` showed all zeros afterwards because the new container got a fresh cgroup `[user-reported]`.
- **Linux mechanism:** Enforced by the Linux cgroups v2 memory controller (`memory.max` and `memory.events` → `oom_kill`). In `mini`, writing a low value to `memory.max` and allocating past it reproduces the exact same kernel OOM kill.

#### User namespaces (`hostUsers: false`)
A Linux user namespace maps UIDs/GIDs inside a container to unprivileged UIDs/GIDs on the host, so a process can look like UID `1000` (or even `0`) inside while having no host privileges. In OpenShift, `restricted-v3` requires `hostUsers: false` and UID `1000-65534` `[evidence]`.
- **Linux mechanism:** Created with `CLONE_NEWUSER` and configured via `/proc/<pid>/uid_map` and `/proc/<pid>/gid_map`. If a container requests a UID outside the mapped range, runtime setup fails (e.g. `chown /dev/stdout: invalid argument`).

#### CPU throttling
When a container uses all of its allocated CPU time within a cgroup scheduling period (e.g., `100ms`), the kernel pauses its runnable threads until the next period starts. Unlike memory, exceeding CPU limit does *not* kill the process—it just makes it slower (higher tail latency).
- **Linux mechanism:** Enforced by the Linux cgroups v2 CPU controller via `cpu.max` (`<quota> <period>` in microseconds) and tracked in `cpu.stat` (`nr_throttled`, `throttled_usec`). In `mini`, setting `cpu.max` to e.g. `20000 100000` caps a busy loop to 20% of one core.

#### Readiness vs liveness probes
- **Readiness probe:** Tells Kubernetes whether a pod is ready to receive Service traffic. Failing readiness removes the pod from Service endpoints (preventing a broken rollout from taking traffic, as in Step 5E).
- **Liveness probe:** Tells Kubernetes whether a container is healthy. Failing liveness triggers a container restart.
- **Linux mechanism:** Control-plane/kubelet HTTP requests (`GET /health:8080`) sent to the pod's network namespace. In `mini`, there is no built-in probe loop—you would run an external healthcheck and restart the container process when it fails.

#### Deployment rolling update (`maxSurge` and `maxUnavailable`)
A `Deployment` replaces old pods gradually using `maxSurge` (how many extra pods may exist above desired count during rollout) and `maxUnavailable` (how many pods may be unavailable). Combined with readiness probes, old pods stay alive until new ones pass `/health`.
- **Linux mechanism:** Not a kernel primitive—an orchestrator loop creating new container namespaces/cgroups before sending `SIGTERM` to old ones.

#### HorizontalPodAutoscaler (HPA)
An HPA adjusts `Deployment` replica count to keep average CPU utilization near a target percentage. **Crucial:** utilization is measured against the CPU **request** (`50m`), *not* the limit (`200m`). A low request makes HPA scale early (e.g. a single busy pod hitting `200m` is `400%` of its `50m` request).
- **Linux mechanism:** Kubelet reads CPU usage from the container's cgroups v2 `cpu.stat` (`usage_usec`), while the limit itself is enforced via `cpu.max`. In `mini`, you would compute utilization by sampling `cpu.stat` deltas over time.

#### NetworkPolicy
`NetworkPolicy` is an **additive** firewall selecting pods by label (`podSelector`). By default pods allow all ingress and egress; once any policy selects a pod for `Ingress` or `Egress`, only traffic matching the union of all `allow` rules is permitted (no explicit deny rules exist). Egress deny breaks DNS first because Service names must resolve via `openshift-dns` before TCP connects. Policies match the **pods behind a Service**, not the Service ClusterIP itself.
- **Linux mechanism:** The network plugin compiles policies into kernel packet filtering (`nftables`/`iptables` on k3s, OVN access rules on OpenShift). In `mini`, this relates to the NAT/packet-filtering rules planned for stage 2.

#### Kustomize & server-side dry run
Kustomize (`kustomization.yaml`) layers and bundles Kubernetes YAML manifests declaratively without templates. `oc apply -k . --dry-run=server` sends the manifests through the API server's admission webhooks and schema validation **without** persisting them—catching invalid objects (like empty webhook triggers) that regex/grep checks miss.
- **Linux mechanism:** Control-plane only; no container or kernel primitives are created during a dry run.

#### Tekton (`Task`, `Pipeline`, `PipelineRun`, workspace, resolver)
- **Task:** Reusable sequence of steps (containers sharing a pod).
- **Pipeline:** Directed graph of Tasks connected by workspaces and parameters.
- **PipelineRun:** One concrete execution of a Pipeline.
- **Workspace / `volumeClaimTemplate`:** Shared storage mounted into each TaskRun pod; using `volumeClaimTemplate` (`1Gi`, `gp3`) provisions a fresh PVC per run that lives and dies with the `PipelineRun`.
- **Resolver (`cluster`):** Lets a Pipeline reference shared Tasks in another namespace (e.g. `openshift-pipelines`) instead of deprecated `ClusterTasks`.
- **Linux mechanism:** Each `TaskRun` is a pod; each step is a container with its own namespaces and cgroups (just like `mini`), sharing the mounted workspace volume.

#### `pytest` exit codes
`pytest` exits with code `0` when tests pass and **`5`** when **no tests were collected**. Under `set -e`, exit code `5` fails the CI step—which is useful because a typo or unpushed test file cannot silently pass CI.
- **Linux mechanism:** Standard POSIX process exit status returned to the container runtime / kubelet when the step process terminates.

---

### 5. OpenShift vs k3s

| Topic | k3s / plain Kubernetes | OpenShift | Why it matters |
| --- | --- | --- | --- |
| Default pod user | Often runs as UID `0` unless you set `securityContext` | Enforces SCC `restricted-v2`; arbitrary UID (`1001820000-1001829999`), GID `0`, zero caps, `NoNewPrivs=1` | Upstream container images that expect root fail on OpenShift until fixed to run as arbitrary UID |
| Image builds | Usually external (`docker`/`podman build` + push to registry) | Built-in `BuildConfig` + S2I + `ImageStream` | Lets you go from Git URL to running pod with one command (`oc new-app`) |
| External HTTP/TLS | `Ingress` (Traefik in k3s) or Gateway API | `Route` (built-in HAProxy router) with `edge`/`passthrough`/`reencrypt` + redirect | Fast, opinionated TLS and host routing out of the box |
| Multi-tenancy | Namespaces exist, but isolation/quotas are mostly DIY | Projects + strict RBAC + pre-configured `ResourceQuota` and SCCs | Mirrors real enterprise clusters where developers are not cluster-admin |
| Admission policies | Pod Security Admission (PSA) labels, optional Kyverno/Gatekeeper | SCCs built in alongside Kubernetes admission (note: `restricted-v3` also enforces `hostUsers=false`) | Explains why `runAsUser: 0` is rejected even if you have permission to create deployments |
| Control plane & ops | Lightweight single binary, great for homelabs/RHEL 10 VMs | Full opinionated platform (operators, OLM, web console, integrated registry) | k3s teaches core K8s cheaply; OpenShift teaches enterprise guardrails and workflows |
| Probes & rollouts | Standard Kubernetes (`readinessProbe`, `livenessProbe`, rolling update) | Same standard Kubernetes objects | Skills transfer directly between k3s and OpenShift |
| Autoscaling (HPA) | Standard Kubernetes `HorizontalPodAutoscaler` (requires metrics-server) | Standard Kubernetes HPA (worked out of the box on Sandbox with no extra setup) | Scaling logic is identical; OpenShift pre-wires cluster metrics |
| NetworkPolicy enforcement | Enforced by kube-router / Flannel+policy controller (`nftables`/`iptables`) | Enforced by OVN-Kubernetes | Same API, different dataplane implementation |
| Default namespace policies | None by default (flat pod network unless you add them) | 10 Sandbox-managed policies including `allow-same-namespace` `[evidence]` | `allow-same-namespace` means a compromised pod can reach every pod in the project |
| Built-in pipelines (Tekton) | Optional (install Tekton yourself) | Supported operator (`OpenShift Pipelines`) pre-installed on Sandbox | Ready-made `git-clone`, `buildah`, etc. in `openshift-pipelines` via `cluster` resolver |
| GitOps (Argo CD) | Install Argo CD yourself on k3s | Not available in Developer Sandbox (needs cluster-scoped CRDs; only Argo Workflows present) | Regular users must use push-based CI apply or CronJob reconciliation on Sandbox |

---

### 6. Errors and Fixes

| Error / Warning | Cause | Fix |
| --- | --- | --- |
| `oc auth can-i '*' '*' --all-namespaces` → `no` / listing nodes is forbidden | Regular Developer Sandbox user, not cluster-admin | Expected behavior. Scope commands to `-n korabcenaj-dev`. |
| `DeploymentConfig` deprecation warning during `oc new-app` | `DeploymentConfig` is deprecated in favor of standard Kubernetes `Deployment` | Harmless warning; verify `oc new-app` created a `Deployment` and `ReplicaSets`. |
| Pod requesting `runAsUser: 0` rejected | `restricted-v2` SCC requires UID in `1001820000-1001829999`; user/SA has no RBAC for `anyuid` or `privileged` | Remove `runAsUser: 0` (let OpenShift assign a UID from the project range) and ensure the container image works with arbitrary UID + GID `0`. |
| Selecting a pod with `head -1` during a rollout hit the old terminating pod `[user-reported]` | Terminating pod remained listed first during rolling update | Use `oc get pods -l deployment=hello --field-selector=status.phase=Running` `[user-reported]`. |
| First NetworkPolicy plan assumed a deny-all would block traffic `[user-reported]` | Policies are additive; existing `allow-same-namespace` and `allow-from-openshift-ingress` still allowed traffic | List existing policies first with `oc get networkpolicy` and remember allows union together. |
| `BuildConfig` dry-run rejected empty webhook triggers `[user-reported]` | Blanking webhook secrets left empty `github`/`generic` triggers (`"must provide a value for at least one of secret or secretReference"`) | Keep only `ConfigChange` and `ImageChange` triggers; validate with `oc apply -k . --dry-run=server`. |
| `Deployment` pinned image by `@sha256:...` digest `[user-reported]` | Cluster-specific digest from internal registry breaks portability | Rewrite image to `:latest` and let `ImageStream` trigger annotation resolve it. |
| `oc get pipelines` hit Kubeflow CRD `[user-reported]` | Short name `pipelines` collided with `pipelines.pipelines.kubeflow.org` | Use full resource names: `pipelines.tekton.dev` and `pipelineruns.tekton.dev`. |
| Tekton Runs 1 & 2 cloned same old commit `04ea139` (`pytest` exit `5`) `[evidence]` | Local commit `58b53a5` with `tests/test_app.py` was never pushed to `github/master` | Check `git ls-remote`; fix with `git push -u github master`. |

---

### 7. Open Questions and TODO

- [x] Exact dates/timestamps of Steps 1–5 (resolved 2026-12-24, source: `evidence.md`):

  | Step | Date and time | Source |
  | --- | --- | --- |
  | Project created | `2026-12-23T21:27:50Z` | `[evidence]` A1 |
  | Step 1 (cluster/access/quota checks) | `2026-12-24 (session date; no per-step timestamp)` | `[user-reported]` |
  | Step 2 (`oc new-app` / Build `hello-1`) | `2026-12-24T13:42:53Z`–`2026-12-24T13:43:50Z` (57s) | `[evidence]` A1 |
  | Step 3 (Route created / TLS patched) | Created `2026-12-24T13:46:55Z`; TLS patched `2026-12-24T13:51:49Z` | `[evidence]` A1 |
  | Step 4 (OOMKilled pod timestamps) | Started `14:56:51 +0100`, Finished `15:01:13 +0100` on `2026-12-24` | `[user-reported]` |
  | Step 4b (explicit resources set) | `2026-12-24 (session date; no per-step timestamp)`; ReplicaSets created `13:56:45Z`, `14:08:53Z`, `14:08:55Z` | `[evidence]` A1 / `[user-reported]` |
  | Step 5 | not run | `[user-reported]` / `[evidence]` A1 (note: `replicas: 2` and `/health:8080` probes exist on `hello`, see Corrections) |

- [x] Exact Git URL used in `oc new-app python~<git-url> --name=hello`: `https://github.com/korabcenaj/test-app`, commit `04ea139e9bb71c2d5a54f195fa0580c071ea2579` `[evidence]` (resolved 2026-12-24, source: `evidence.md`).
- [x] Exact `Route` hostname: `hello-korabcenaj-dev.apps.rm1.0a51.p1.openshiftapps.com`, edge TLS + `Redirect` `[evidence]` (resolved 2026-12-24, source: `evidence.md`).
- [x] Exact commands used (resolved 2026-12-24, source: `evidence.md` + `[user-reported]`):
  - `oc whoami; oc version; oc get nodes -o wide; oc auth can-i '*' '*' --all-namespaces` `[user-reported]`
  - `oc projects; oc project; oc auth can-i create deployments` `[user-reported]`
  - `oc auth can-i create projectrequests; oc get resourcequota` `[user-reported]`
  - `oc new-app python~https://github.com/korabcenaj/test-app --name=hello; oc logs -f buildconfig/hello` `[evidence]`/`[user-reported]`
  - `oc expose service/hello; oc get route hello` `[user-reported]`
  - `curl http://$(oc get route hello -o jsonpath='{.spec.host}')` `[user-reported]`
  - `oc patch route hello -p '{"spec":{"tls":{"termination":"edge","insecureEdgeTerminationPolicy":"Redirect"}}}'` `[user-reported]`
  - `curl -sI http://<host> | head -5; curl https://<host>` `[evidence]`/`[user-reported]`
  - `oc run rootpod --image=registry.access.redhat.com/ubi9/ubi-minimal --overrides='{"spec":{"securityContext":{"runAsUser":0}}}' -- sleep 300` `[evidence]`/`[user-reported]`
  - `oc set resources deployment/hello --requests=cpu=50m,memory=64Mi --limits=cpu=200m,memory=128Mi` `[evidence]`/`[user-reported]`
  - `oc exec $POD -- python3 -c "x='a'*(300*1024*1024); print(len(x))"` → exit code `137`, `OOMKilled`, Restart Count `1`, `memory.events` all zeros after restart; `cpu.stat` before: `nr_periods 25`, `nr_throttled 5`, `throttled_usec 449762`, `usage_usec 375461`; after 10s busy loop: `nr_periods 131`, `nr_throttled 106`, `throttled_usec 8505822`, `usage_usec 2434595` `[user-reported]`.
  - Container inspection used `oc exec` (not `oc rsh`), reading `/proc/self/cgroup`, `/sys/fs/cgroup/memory.max`, `/sys/fs/cgroup/cpu.max`, and `/proc/1/status` (`CapPrm`, `CapEff`, `NoNewPrivs`) — **not** `/proc/self/status` `[user-reported]`.
  - Equivalent YAML for `rootpod` *(reconstructed with `--dry-run=client`; the original was a command, not a YAML file)* `[evidence]`:
    ```yaml
    apiVersion: v1
    kind: Pod
    metadata:
      labels:
        run: rootpod
      name: rootpod
    spec:
      containers:
      - args:
        - sleep
        - "300"
        image: registry.access.redhat.com/ubi9/ubi-minimal
        name: rootpod
        resources: {}
      dnsPolicy: ClusterFirst
      restartPolicy: Always
      securityContext:
        runAsUser: 0
    status: {}
    ```
- [x] Explicit requests/limits on `hello` (resolved 2026-12-24, source: `evidence.md`): **yes**. Before Step 4b: LimitRange defaults (`cpu: 1`, `memory: 1000Mi` limits; `cpu: 10m`, `memory: 64Mi` requests). After Step 4b: `requests: cpu 50m, memory 64Mi`; `limits: cpu 200m, memory 128Mi`; cgroup v2 confirmed `memory.max = 134217728` and `cpu.max = 20000 100000` `[evidence]`.
- [x] Exact Developer Sandbox trial expiration date (resolved 2026-12-25, source: Red Hat welcome email PDF): Email sent **`Thu, Dec 24, 2026 at 2:38 PM`** states **`"You have 30 days left to try Red Hat® OpenShift® on Developer Sandbox."`** → **`2027-01-23`** `[evidence]` (note: the email's embedded graphic text says `"You have 60 days left"`, likely a Red Hat template typo; cluster `creationTimestamp` is `2026-12-23T21:27:50Z` → conservative `2027-01-22` `[estimate]`).
- [x] `restricted-v3` / `hostUsers: false` test (resolved 2026-12-24, source: `evidence.md` section B): `oc auth can-i use scc/restricted-v3` returned `yes`, but `userns-test` (`hostUsers: false`) was admitted under **`restricted-v2`** (not `restricted-v3`) and failed to start in `runc` (`chown /dev/stdout: invalid argument`). Because the container never started, `/proc/self/uid_map` and `id` could not be read (`container not found ("userns-test")`). Pod was deleted cleanly `[evidence]`.
  - **Hypothesis `[verified]` (confirmed by retry below):** `restricted-v2` assigned UID `1001820000`, which is outside the `65536`-wide user namespace range (`0`–`65535`), causing `chown /dev/stdout: invalid argument`.
  - **Retry result (`2026-12-25`, `evidence/restricted-v3-retry.txt`) `[evidence]`:** Running `userns-v3-test` with `hostUsers: false`, `runAsUser: 1000`, and `runAsNonRoot: true` **succeeded**:
    - `openshift.io/scc: restricted-v3`, `hostUsers: false`
    - `/proc/self/uid_map`: `0  368771072  65536` (user namespace active, mapped to host UIDs `368771072`–`368836607`)
    - `id`: `uid=1000(1000) gid=0(root) groups=0(root),1000`
    - Pod deleted cleanly afterward.
  - **Note:** `evidence.md` still lists an unanswered approval question at the end even though Phase B already ran.

---

### 8. Next Steps

1. **Tekton stage 2:** Trigger `start-build` at the tested commit, wait for the new image, smoke-test `/health` through the `Service`, and run a deliberately failing test to verify nothing is built.
3. **Week 3 GitOps (without Argo CD):**
   - (a) Push-based apply as a final pipeline stage.
   - (b) A `CronJob` that reconciles from the manifests repo.
   - (c) Real Argo CD on the homelab k3s cluster.

---

### 9. Cleanup Checklist (Before Trial Ends)

- [x] `oc delete hpa hello` (done — `hello` left at `2` replicas with both probes) `[user-reported]`
- [x] `networkpolicy` test objects deleted (done — only the 10 Sandbox policies remain) `[user-reported]`
- [ ] Delete failed/old Tekton `PipelineRuns` and confirm `oc get pvc` is empty.
- [ ] **Public manifests repo:** re-run the secret grep (`git grep -E 'sha256~|token|Bearer|ghp_'`) before every push.
- [ ] Export `hello` manifests (`BuildConfig`, `ImageStream`, `Deployment`, `Service`, `Route`) into this repo as clean YAML (without secrets or cluster-specific status fields).
- [ ] Verify no tokens, passwords, or kubeconfig files were committed to Git (`git grep -E 'sha256~|token'`).
- [ ] Record any remaining command outputs or screenshots into `~/rosa-lab/`.
- [ ] Delete temporary test pods (such as any `runAsUser: 0` or debug pods) and scale `hello` down or remove it once exported:
  - `oc delete all -l app=hello -n korabcenaj-dev`
  - `oc delete route hello -n korabcenaj-dev` (if not matched by the label)
- [ ] Double-check `korabcenaj-dev` with `oc get all -n korabcenaj-dev` to confirm nothing unexpected remains.

---

### 10. Corrections

| Earlier claim in `notes.md` | New fact | Evidence |
| --- | --- | --- |
| Step 4 originally referenced `/proc/self/status` | Process status was read from `/proc/1/status` using `oc exec` (never `oc rsh`) | `[user-reported]` |
| Overview / Next Steps implied `hello` still needed scaling and probes | Deployment `hello` currently has `replicas: 2` and `/health:8080` liveness and readiness probes configured | `[evidence]` A1 (`evidence.md`) |
| `rootpod` test was labelled "Step 5 — NOT RUN YET" | Renamed to **Step 3d** (done; rejected as `Forbidden`). New **Step 5** covers resilience (probes, replicas, outage tests) | `[evidence]` A5 / A1 |
| Step 4 combined inspection, limits, OOM kill, and CPU throttling | Split into **4a** (inspect), **4b** (limits `13:56:45Z`), **4c** (OOM kill `13:56:51Z`–`14:01:13Z`), and **4d** (CPU throttling table) | `[evidence]` A1 / `[user-reported]` |
| Concept "Cgroup namespace" implied `mini` already uses `CLONE_NEWCGROUP` | `mini` stage 1 does not yet use `CLONE_NEWCGROUP`; planned for stage 3 | `[user-reported]` |
| Expiry estimate previously listed `2027-01-23` ("started today") | `creationTimestamp` is `2026-12-23T21:27:50Z` (`22:27 CET`), conflicting with "started today"; conservative `[estimate]` is `2027-01-22` | `[evidence]` A6 |
| Step 5 initially assumed baseline `1` replica / no probes | Cluster already had `2` replicas + probes; baseline was restored during Scenario A (`2026-12-24T20:06:27.703Z`), then probes and `2` replicas were restored for C2 and final state | `[evidence]` `evidence/step5/actions.log` |
