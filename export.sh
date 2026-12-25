#!/usr/bin/env bash
set -euo pipefail
OUT=~/rosa-lab/manifests/hello
mkdir -p "$OUT"

# Cluster-generated fields that must not be in Git
CLEAN='del(.metadata.uid, .metadata.resourceVersion, .metadata.creationTimestamp,
  .metadata.generation, .metadata.managedFields, .metadata.ownerReferences,
  .metadata.namespace, .metadata.selfLink, .status)
  | del(.metadata.annotations["deployment.kubernetes.io/revision"],
        .metadata.annotations["kubectl.kubernetes.io/last-applied-configuration"])'

to_yaml() { python3 -c 'import sys,json,yaml; print(yaml.safe_dump(json.load(sys.stdin), sort_keys=False), end="")'; }

# usage: export_one <kind> <name> <file> [extra jq filter]
export_one() {
  oc get "$1" "$2" -o json | jq "$CLEAN | ${4:-.}" | to_yaml > "$OUT/$3"
  echo "wrote $3"
}

export_one imagestream  hello imagestream.yaml  'del(.metadata.annotations["openshift.io/image.dockerRepositoryCheck"])'
export_one buildconfig  hello buildconfig.yaml  '.spec.triggers |= map(select(.type == "ConfigChange" or .type == "ImageChange"))'
export_one deployment   hello deployment.yaml   '.spec.template.spec.containers[0].image |= sub("@sha256:[0-9a-f]+$"; ":latest")'
export_one service      hello service.yaml      'del(.spec.clusterIP, .spec.clusterIPs)'
export_one route        hello route.yaml        'del(.spec.host) | del(.metadata.annotations["openshift.io/host.generated"])'

cat > "$OUT/hpa.yaml" <<'EOF'
apiVersion: autoscaling/v2
kind: HorizontalPodAutoscaler
metadata:
  name: hello
spec:
  scaleTargetRef: {apiVersion: apps/v1, kind: Deployment, name: hello}
  minReplicas: 2
  maxReplicas: 5
  metrics:
  - type: Resource
    resource:
      name: cpu
      target: {type: Utilization, averageUtilization: 70}
EOF

cat > "$OUT/kustomization.yaml" <<'EOF'
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
namespace: korabcenaj-dev
resources:
- imagestream.yaml
- buildconfig.yaml
- deployment.yaml
- service.yaml
- route.yaml
# - hpa.yaml   # enable when you want autoscaling; it overrides the replica count
EOF
