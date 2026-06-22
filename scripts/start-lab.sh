#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# start-lab.sh - Start Secure GitOps Lab
# =============================================================================
# Purpose:
# - Start k3d cluster
# - Refresh kubeconfig to avoid stale API port/cert
# - Start Harbor
# - Start Jenkins
# - Reconnect Docker networks
# - Wait APISIX really listens on 9080
# - Open port-forward:
#   9088 -> APISIX Gateway
#   9180 -> APISIX Admin API
#   8083 -> Argo CD UI
#   8084 -> Keycloak UI
# - Ensure manual APISIX route secure-lab-direct
# - Validate curl to app
# =============================================================================

CLUSTER_NAME="secure-gitops"
KUBE_CONTEXT="k3d-secure-gitops"

LAB_DIR="${HOME}/labs/k8s"
HARBOR_DIR="${HOME}/harbor-installer/harbor"

JENKINS_CONTAINER="jenkins-secure-lab"
HARBOR_CONTAINER="nginx"
HARBOR_ALIAS="harbor.local"
K3D_NETWORK="k3d-${CLUSTER_NAME}"

PF_DIR="/tmp/secure-lab-portforwards"
mkdir -p "${PF_DIR}"

APISIX_ADMIN_KEY="${APISIX_ADMIN_KEY:-edd1c9f034335f136f87ad84b625c8f1}"

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
RED='\033[0;31m'
NC='\033[0m'

info() { echo -e "${BLUE}[INFO]${NC} $1"; }
ok() { echo -e "${GREEN}[OK]${NC} $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
err() { echo -e "${RED}[ERR]${NC} $1"; }

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || {
    err "Missing command: $1"
    exit 1
  }
}

wait_port() {
  local port="$1"
  local timeout="${2:-30}"

  for _ in $(seq 1 "${timeout}"); do
    if ss -ltn | grep -q ":${port}"; then
      return 0
    fi
    sleep 1
  done

  return 1
}

kill_pf_by_name() {
  local name="$1"
  local pidfile="${PF_DIR}/${name}.pid"

  if [[ -f "${pidfile}" ]]; then
    kill "$(cat "${pidfile}")" 2>/dev/null || true
    rm -f "${pidfile}"
  fi
}

stop_old_port_forwards() {
  info "Stopping old kubectl port-forwards..."

  for f in "${PF_DIR}"/*.pid; do
    [[ -f "$f" ]] || continue
    kill "$(cat "$f")" 2>/dev/null || true
    rm -f "$f"
  done

  pkill -f "kubectl port-forward.*apisix" 2>/dev/null || true
  pkill -f "kubectl port-forward.*argocd" 2>/dev/null || true
  pkill -f "kubectl port-forward.*keycloak" 2>/dev/null || true

  sleep 2
  ok "Old port-forwards stopped"
}

start_k3d() {
  info "Checking k3d cluster: ${CLUSTER_NAME}"

  if ! k3d cluster list "${CLUSTER_NAME}" >/dev/null 2>&1; then
    err "k3d cluster '${CLUSTER_NAME}' not found"
    err "Run first: bash ${LAB_DIR}/scripts/01-setup-k3d.sh"
    exit 1
  fi

  info "Starting k3d cluster..."
  k3d cluster start "${CLUSTER_NAME}" || true

  ok "k3d cluster start command completed"
}

refresh_kubeconfig() {
  info "Refreshing kubeconfig..."

  mkdir -p "${HOME}/.kube"

  if [[ -f "${HOME}/.kube/config" ]]; then
    cp "${HOME}/.kube/config" "${HOME}/.kube/config.bak.$(date +%Y%m%d-%H%M%S)" 2>/dev/null || true
  fi

  k3d kubeconfig get "${CLUSTER_NAME}" > "${HOME}/.kube/config"
  kubectl config use-context "${KUBE_CONTEXT}" >/dev/null

  info "Waiting for Kubernetes nodes..."
  kubectl wait --for=condition=Ready nodes --all --timeout=180s
  kubectl get nodes

  ok "kubectl is connected to ${KUBE_CONTEXT}"
}

start_harbor() {
  if [[ ! -d "${HARBOR_DIR}" ]]; then
    err "Harbor directory not found: ${HARBOR_DIR}"
    exit 1
  fi

  info "Starting Harbor..."
  cd "${HARBOR_DIR}"

  docker compose up -d

  info "Waiting for Harbor containers..."
  sleep 15

  docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}" \
    | grep -E "nginx|harbor|registry|redis" || true

  ok "Harbor start command completed"
}

start_jenkins() {
  if docker ps -a --format '{{.Names}}' | grep -qx "${JENKINS_CONTAINER}"; then
    info "Starting Jenkins..."
    docker start "${JENKINS_CONTAINER}" >/dev/null 2>&1 || true
    ok "Jenkins started"
  else
    warn "Jenkins container not found: ${JENKINS_CONTAINER}"
    warn "Run if needed: bash ${LAB_DIR}/scripts/03-setup-jenkins.sh"
  fi
}

connect_docker_networks() {
  info "Connecting Harbor/Jenkins to k3d network..."

  if ! docker network ls --format '{{.Name}}' | grep -qx "${K3D_NETWORK}"; then
    warn "Docker network not found: ${K3D_NETWORK}"
    return 0
  fi

  if docker ps -a --format '{{.Names}}' | grep -qx "${HARBOR_CONTAINER}"; then
    docker network connect --alias "${HARBOR_ALIAS}" "${K3D_NETWORK}" "${HARBOR_CONTAINER}" 2>/dev/null || true
    ok "Harbor connected to ${K3D_NETWORK} as ${HARBOR_ALIAS}"
  else
    warn "Harbor container not found: ${HARBOR_CONTAINER}"
  fi

  if docker ps -a --format '{{.Names}}' | grep -qx "${JENKINS_CONTAINER}"; then
    docker network connect "${K3D_NETWORK}" "${JENKINS_CONTAINER}" 2>/dev/null || true
    ok "Jenkins connected to ${K3D_NETWORK}"
  fi
}

check_harbor_from_k3d() {
  info "Checking Harbor registry from k3d node..."

  local node="k3d-${CLUSTER_NAME}-agent-0"

  if docker ps --format '{{.Names}}' | grep -qx "${node}"; then
    docker exec "${node}" sh -lc \
      'wget -S -O- http://harbor.local:8080/v2/ 2>&1 | head -20 || true'
  else
    warn "k3d node not found: ${node}"
  fi
}

wait_deployment_if_exists() {
  local namespace="$1"
  local deployment="$2"

  if kubectl get deployment "${deployment}" -n "${namespace}" >/dev/null 2>&1; then
    info "Waiting deployment ${namespace}/${deployment}..."
    kubectl rollout status deployment/"${deployment}" -n "${namespace}" --timeout=180s || true
  fi
}

wait_core_workloads() {
  wait_deployment_if_exists "apisix" "apisix"
  wait_deployment_if_exists "apisix" "apisix-ingress-controller"
  wait_deployment_if_exists "argocd" "argocd-server"
  wait_deployment_if_exists "keycloak" "keycloak"
}

wait_apisix_gateway_ready() {
  info "Waiting for APISIX Gateway to listen on port 9080 inside pod..."

  if ! kubectl get deployment apisix -n apisix >/dev/null 2>&1; then
    warn "APISIX deployment not found. Skip APISIX readiness check."
    return 0
  fi

  kubectl rollout status deployment/apisix -n apisix --timeout=180s || true

  for _ in $(seq 1 90); do
    if kubectl exec -n apisix deploy/apisix -- sh -lc \
      'cat /proc/net/tcp /proc/net/tcp6 2>/dev/null | grep -qi ":2378"' >/dev/null 2>&1; then
      ok "APISIX Gateway is listening on pod port 9080"
      return 0
    fi

    sleep 2
  done

  warn "APISIX Gateway port 9080 was not confirmed ready after timeout"
}

start_port_forward() {
  local name="$1"
  local namespace="$2"
  local resource="$3"
  local mapping="$4"
  local port="$5"

  local pidfile="${PF_DIR}/${name}.pid"
  local logfile="${PF_DIR}/${name}.log"

  kill_pf_by_name "${name}"

  if ss -ltn | grep -q ":${port}"; then
    warn "Port ${port} already listening. Killing old process using port ${port} may be required if it is stale."
    return 0
  fi

  info "Starting port-forward ${name}: ${mapping}"

  nohup kubectl port-forward --address 127.0.0.1 -n "${namespace}" "${resource}" "${mapping}" \
    > "${logfile}" 2>&1 &

  local pid=$!
  echo "${pid}" > "${pidfile}"

  for _ in $(seq 1 30); do
    if ! kill -0 "${pid}" 2>/dev/null; then
      warn "${name} port-forward process exited early"
      tail -50 "${logfile}" || true
      return 1
    fi

    if ss -ltn | grep -q ":${port}"; then
      ok "${name} ready on port ${port}"
      return 0
    fi

    sleep 1
  done

  warn "${name} did not listen on port ${port} after timeout"
  tail -50 "${logfile}" || true
  return 1
}

start_port_forwards() {
  info "Starting port-forwards..."

  if kubectl get deployment apisix -n apisix >/dev/null 2>&1; then
    # Forward directly to deployment pod port 9080.
    # This is more stable than svc/apisix-gateway 9088:80 after cluster restart.
    start_port_forward "apisix-gateway" "apisix" "deployment/apisix" "9088:9080" "9088" || true
  else
    warn "Deployment not found: apisix/apisix"
  fi

  if kubectl get svc apisix-admin -n apisix >/dev/null 2>&1; then
    start_port_forward "apisix-admin" "apisix" "svc/apisix-admin" "9180:9180" "9180" || true
  else
    warn "Service not found: apisix/apisix-admin"
  fi

  if kubectl get svc argocd-server -n argocd >/dev/null 2>&1; then
    start_port_forward "argocd-ui" "argocd" "svc/argocd-server" "8083:443" "8083" || true
  else
    warn "Service not found: argocd/argocd-server"
  fi

  if kubectl get svc keycloak -n keycloak >/dev/null 2>&1; then
    start_port_forward "keycloak-ui" "keycloak" "svc/keycloak" "8084:8080" "8084" || true
  else
    warn "Service not found: keycloak/keycloak"
  fi
}

ensure_apisix_manual_route() {
  info "Ensuring APISIX manual route..."

  if ! kubectl get svc secure-lab-app -n secure-lab >/dev/null 2>&1; then
    warn "secure-lab-app service not found. Skip APISIX manual route."
    return 0
  fi

  if ! ss -ltn | grep -q ":9180"; then
    warn "APISIX Admin API port 9180 is not listening. Skip manual route."
    return 0
  fi

  local service_ip
  service_ip="$(kubectl get svc secure-lab-app -n secure-lab -o jsonpath='{.spec.clusterIP}')"

  curl -s "http://127.0.0.1:9180/apisix/admin/routes/secure-lab-direct" \
    -H "X-API-KEY: ${APISIX_ADMIN_KEY}" \
    -X PUT \
    -d "{
      \"uri\": \"/*\",
      \"hosts\": [\"secure-lab.local\"],
      \"upstream\": {
        \"type\": \"roundrobin\",
        \"nodes\": {
          \"${service_ip}:80\": 1
        }
      }
    }" >/tmp/secure-lab-apisix-route.json || true

  ok "APISIX manual route ensured: secure-lab-direct -> ${service_ip}:80"
}

validate_app_access() {
  info "Validating app access through APISIX Gateway..."

  for i in $(seq 1 10); do
    if curl -sS -i --max-time 5 -H "Host: secure-lab.local" http://localhost:9088/ \
      | tee /tmp/secure-lab-app-test.txt \
      | grep -q "HTTP/1.1 200 OK"; then
      ok "App is reachable through APISIX Gateway"
      return 0
    fi

    warn "App test failed. Retry ${i}/10..."
    sleep 3
  done

  warn "App is not reachable through APISIX Gateway"
  warn "Check logs:"
  warn "  cat ${PF_DIR}/apisix-gateway.log"
  warn "  cat ${PF_DIR}/apisix-admin.log"
}

print_status() {
  echo
  echo "================ SECURE LAB STATUS ================"

  echo
  echo "[Docker containers]"
  docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}" \
    | grep -E "k3d|jenkins|nginx|harbor|registry|redis" || true

  echo
  echo "[Kubernetes nodes]"
  kubectl get nodes || true

  echo
  echo "[Argo CD application]"
  kubectl get applications -n argocd 2>/dev/null || true

  echo
  echo "[secure-lab pods]"
  kubectl get pods -n secure-lab 2>/dev/null || true

  echo
  echo "[Port-forwards]"
  ss -ltnp | grep -E ':9088|:9180|:8083|:8084' || true

  echo
  echo "[Access URLs]"
  echo "Jenkins UI        : http://localhost:8081"
  echo "Harbor UI         : http://localhost:8082"
  echo "Argo CD UI        : https://localhost:8083"
  echo "Keycloak UI       : http://localhost:8084"
  echo "APISIX Gateway    : http://localhost:9088"
  echo "APISIX Admin API  : http://localhost:9180"

  echo
  echo "[Test app]"
  echo 'curl -i -H "Host: secure-lab.local" http://localhost:9088/'

  echo
  echo "==================================================="
}

main() {
  require_cmd docker
  require_cmd kubectl
  require_cmd k3d
  require_cmd curl
  require_cmd ss

  stop_old_port_forwards
  start_k3d
  refresh_kubeconfig
  start_harbor
  start_jenkins
  connect_docker_networks
  check_harbor_from_k3d
  wait_core_workloads
  wait_apisix_gateway_ready
  start_port_forwards
  ensure_apisix_manual_route
  validate_app_access
  print_status

  # Show platform info summary (URLs, credentials, health) after successful startup.
  # info.sh is read-only — safe to call here; || true ensures it never aborts startup.
  bash "${LAB_DIR}/scripts/info.sh" 2>/dev/null || true
}

main "$@"
