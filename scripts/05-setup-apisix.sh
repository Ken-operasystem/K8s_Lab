#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# 05-setup-apisix.sh - Install Apache APISIX API Gateway
# =============================================================================
# Installs APISIX with Ingress Controller via Helm in the 'apisix' namespace.
# Dashboard and Admin API are kept internal for security.
#
# Fixes included:
# - Do not wait for all pods because Helm hook pods may stay Completed.
# - Patch APISIX Ingress Controller sync settings for lab usage.
# - Restart ingress controller after ConfigMap patch.
# =============================================================================

APISIX_NAMESPACE="apisix"
APISIX_RELEASE="apisix"
APISIX_CONFIG_CM="apisix-ingress-config"

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
RED='\033[0;31m'
NC='\033[0m'

info() { echo -e "${BLUE}[INFO]${NC} $1"; }
success() { echo -e "${GREEN}[OK]${NC} $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
error() { echo -e "${RED}[ERR]${NC} $1"; }

echo "==========================================="
echo "  Phase 5: Setup Apache APISIX"
echo "==========================================="

# -----------------------------------------------------------------------------
# 1. Check required tools
# -----------------------------------------------------------------------------
info "Checking required tools..."

for cmd in kubectl helm; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    error "Missing required command: $cmd"
    exit 1
  fi
done

success "Required tools are available"

# -----------------------------------------------------------------------------
# 2. Add APISIX Helm repo
# -----------------------------------------------------------------------------
info "Adding APISIX Helm repository..."

if helm repo list | awk '{print $1}' | grep -qx "apisix"; then
  info "Helm repo 'apisix' already exists"
else
  helm repo add apisix https://charts.apiseven.com
fi

helm repo update
success "Helm repo ready"

# -----------------------------------------------------------------------------
# 3. Create namespace
# -----------------------------------------------------------------------------
info "Creating namespace '${APISIX_NAMESPACE}'..."

kubectl create namespace "${APISIX_NAMESPACE}" \
  --dry-run=client -o yaml | kubectl apply -f -

success "Namespace '${APISIX_NAMESPACE}' ready"

# -----------------------------------------------------------------------------
# 4. Install / upgrade APISIX
# -----------------------------------------------------------------------------
info "Installing APISIX via Helm..."

helm upgrade --install "${APISIX_RELEASE}" apisix/apisix \
  --namespace "${APISIX_NAMESPACE}" \
  --set gateway.type=NodePort \
  --set ingress-controller.enabled=true \
  --set ingress-controller.config.apisix.serviceNamespace="${APISIX_NAMESPACE}" \
  --set dashboard.enabled=false \
  --set admin.allow.ipList='{127.0.0.1/24,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16}' \
  --set apisix.ssl.enabled=false \
  --wait \
  --timeout 300s

success "APISIX Helm release installed"

# -----------------------------------------------------------------------------
# 5. Wait for main workloads only
# Do not wait for all pods because Helm hook pods can be Completed, not Ready.
# -----------------------------------------------------------------------------
info "Waiting for APISIX main workloads..."

kubectl rollout status deployment/apisix \
  -n "${APISIX_NAMESPACE}" \
  --timeout=180s

kubectl rollout status deployment/apisix-ingress-controller \
  -n "${APISIX_NAMESPACE}" \
  --timeout=180s

kubectl rollout status statefulset/apisix-etcd \
  -n "${APISIX_NAMESPACE}" \
  --timeout=180s

success "APISIX main workloads are ready"

# -----------------------------------------------------------------------------
# 6. Patch APISIX Ingress Controller sync settings
# Problem fixed:
# Default init_sync_delay may be 20m, causing ApisixRoute to be Accepted
# but not synced quickly into APISIX runtime.
# -----------------------------------------------------------------------------
info "Patching APISIX Ingress Controller sync settings..."

if kubectl -n "${APISIX_NAMESPACE}" get cm "${APISIX_CONFIG_CM}" >/dev/null 2>&1; then
  kubectl -n "${APISIX_NAMESPACE}" get cm "${APISIX_CONFIG_CM}" \
    -o jsonpath='{.data.config\.yaml}' > /tmp/apisix-ingress-config.yaml

  sed -i 's/sync_period: .*/sync_period: 10s/' /tmp/apisix-ingress-config.yaml
  sed -i 's/init_sync_delay: .*/init_sync_delay: 5s/' /tmp/apisix-ingress-config.yaml

  kubectl -n "${APISIX_NAMESPACE}" create configmap "${APISIX_CONFIG_CM}" \
    --from-file=config.yaml=/tmp/apisix-ingress-config.yaml \
    --dry-run=client -o yaml | kubectl apply -f -

  success "APISIX Ingress Controller ConfigMap patched"
else
  warn "ConfigMap '${APISIX_CONFIG_CM}' not found. Skipping sync patch."
fi

# -----------------------------------------------------------------------------
# 7. Restart ingress controller after ConfigMap patch
# -----------------------------------------------------------------------------
info "Restarting APISIX Ingress Controller..."

kubectl rollout restart deployment/apisix-ingress-controller \
  -n "${APISIX_NAMESPACE}"

kubectl rollout status deployment/apisix-ingress-controller \
  -n "${APISIX_NAMESPACE}" \
  --timeout=180s

success "APISIX Ingress Controller restarted"

# -----------------------------------------------------------------------------
# 8. Clean completed Helm hook pods
# Optional: Completed pre-upgrade pods are not errors, but remove them for clarity.
# -----------------------------------------------------------------------------
info "Cleaning completed APISIX hook pods if any..."

kubectl get pods -n "${APISIX_NAMESPACE}" --no-headers 2>/dev/null \
  | awk '/pre-upgrade/ && /Completed/ {print $1}' \
  | xargs -r kubectl delete pod -n "${APISIX_NAMESPACE}"

success "Completed hook pod cleanup done"

# -----------------------------------------------------------------------------
# 9. Print status
# -----------------------------------------------------------------------------
info "Current APISIX pods:"
kubectl get pods -n "${APISIX_NAMESPACE}"

echo ""
info "Current APISIX services:"
kubectl get svc -n "${APISIX_NAMESPACE}"

echo ""
success "APISIX setup complete!"
echo "  Namespace:        ${APISIX_NAMESPACE}"
echo "  Gateway service:  apisix-gateway"
echo "  Admin service:    apisix-admin"
echo ""
echo "Recommended local test method:"
echo "  Terminal 1:"
echo "    kubectl port-forward -n ${APISIX_NAMESPACE} svc/apisix-gateway 9088:80"
echo ""
echo "  Terminal 2:"
echo "    curl -i http://localhost:9088"
echo "    curl -i -H \"Host: secure-lab.local\" http://localhost:9088/"
echo ""
echo "Admin API check:"
echo "  Terminal 1:"
echo "    kubectl port-forward -n ${APISIX_NAMESPACE} svc/apisix-admin 9180:9180"
echo ""
echo "  Terminal 2:"
echo "    curl -s http://127.0.0.1:9180/apisix/admin/routes \\"
echo "      -H \"X-API-KEY: <ADMIN_KEY>\" | jq"
echo ""
warn "Admin API is restricted to internal IP ranges only."
warn "Dashboard is disabled for security."
warn "For production, use proper TLS, strong admin key, RBAC, NetworkPolicy, and do not expose Admin API publicly."