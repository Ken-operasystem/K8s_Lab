#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# 01-setup-k3d.sh - Create k3d Kubernetes Cluster
# =============================================================================
# Creates a k3d cluster named 'secure-gitops' with:
# - Traefik disabled (we use APISIX instead)
# - Port mappings for load balancer and APISIX
# - Registry config for insecure Harbor access
# =============================================================================

CLUSTER_NAME="secure-gitops"
HARBOR_HOST="${HARBOR_HOST:-localhost:8082}"

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

info() { echo -e "${BLUE}[INFO]${NC} $1"; }
success() { echo -e "${GREEN}[OK]${NC} $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }

echo "==========================================="
echo "  Phase 1: Setup k3d Cluster"
echo "==========================================="

# Check if cluster already exists
if k3d cluster list | grep -q "${CLUSTER_NAME}"; then
  warn "Cluster '${CLUSTER_NAME}' already exists."
  read -p "Delete and recreate? (y/N): " -r
  if [[ "${REPLY}" =~ ^[Yy]$ ]]; then
    info "Deleting existing cluster..."
    k3d cluster delete "${CLUSTER_NAME}"
  else
    info "Using existing cluster."
    kubectl config use-context "k3d-${CLUSTER_NAME}"
    success "kubectl context set to k3d-${CLUSTER_NAME}"
    exit 0
  fi
fi

# Create k3d registries config for insecure Harbor
REGISTRIES_FILE="/tmp/k3d-registries.yaml"
cat > "${REGISTRIES_FILE}" <<EOF
mirrors:
  "${HARBOR_HOST}":
    endpoint:
      - "http://${HARBOR_HOST}"
configs:
  "${HARBOR_HOST}":
    tls:
      insecure_skip_verify: true
EOF
info "Created registries config for insecure Harbor at ${HARBOR_HOST}"

# Create the k3d cluster
info "Creating k3d cluster '${CLUSTER_NAME}'..."
k3d cluster create "${CLUSTER_NAME}" \
  --k3s-arg '--disable=traefik@server:0' \
  --port '8080:80@loadbalancer' \
  --port '8443:443@loadbalancer' \
  --port '9080:9080@loadbalancer' \
  --port '9443:9443@loadbalancer' \
  --registry-config "${REGISTRIES_FILE}" \
  --agents 2 \
  --wait

# Set kubectl context
kubectl config use-context "k3d-${CLUSTER_NAME}"
success "kubectl context set to k3d-${CLUSTER_NAME}"

# Wait for all nodes to be ready
info "Waiting for nodes to be ready..."
kubectl wait --for=condition=Ready nodes --all --timeout=120s
success "All nodes are ready"

# Print cluster info
info "Cluster info:"
kubectl cluster-info
kubectl get nodes -o wide

echo ""
success "k3d cluster '${CLUSTER_NAME}' is ready!"
echo "  kubectl context: k3d-${CLUSTER_NAME}"
echo "  Ports: 8080 (HTTP), 8443 (HTTPS), 9080 (APISIX), 9443 (APISIX TLS)"
