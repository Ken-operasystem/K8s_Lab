#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# 07-setup-keycloak.sh - Deploy Keycloak Identity Provider
# =============================================================================
# Deploys Keycloak in 'start-dev' mode for lab purposes.
# Provides SSO/OIDC capabilities for the demo application.
# WARNING: start-dev mode is NOT suitable for production!
# =============================================================================

KEYCLOAK_NAMESPACE="keycloak"
KEYCLOAK_ADMIN="admin"
KEYCLOAK_ADMIN_PASSWORD="admin"
KEYCLOAK_PORT="8084"

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
RED='\033[0;31m'
NC='\033[0m'

info() { echo -e "${BLUE}[INFO]${NC} $1"; }
success() { echo -e "${GREEN}[OK]${NC} $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }

echo "==========================================="
echo "  Phase 7: Setup Keycloak"
echo "==========================================="

warn "⚠️  WARNING: Keycloak is deployed in 'start-dev' mode."
warn "   This is for LAB/LEARNING purposes only."
warn "   Production deployments MUST use 'start' with proper DB and TLS."
echo ""

# Create namespace
info "Creating namespace '${KEYCLOAK_NAMESPACE}'..."
kubectl create namespace "${KEYCLOAK_NAMESPACE}" --dry-run=client -o yaml | kubectl apply -f -
success "Namespace '${KEYCLOAK_NAMESPACE}' ready"

# Deploy Keycloak
info "Deploying Keycloak..."
cat <<EOF | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: keycloak
  namespace: ${KEYCLOAK_NAMESPACE}
  labels:
    app: keycloak
spec:
  replicas: 1
  selector:
    matchLabels:
      app: keycloak
  template:
    metadata:
      labels:
        app: keycloak
    spec:
      containers:
        - name: keycloak
          image: quay.io/keycloak/keycloak:latest
          args: ["start-dev"]
          env:
            - name: KEYCLOAK_ADMIN
              value: "${KEYCLOAK_ADMIN}"
            - name: KEYCLOAK_ADMIN_PASSWORD
              value: "${KEYCLOAK_ADMIN_PASSWORD}"
            - name: KC_PROXY
              value: "edge"
          ports:
            - containerPort: 8080
              name: http
          readinessProbe:
            httpGet:
              path: /realms/master
              port: 8080
            initialDelaySeconds: 30
            periodSeconds: 10
          livenessProbe:
            httpGet:
              path: /realms/master
              port: 8080
            initialDelaySeconds: 60
            periodSeconds: 30
          resources:
            requests:
              cpu: 250m
              memory: 512Mi
            limits:
              cpu: 1000m
              memory: 1Gi
---
apiVersion: v1
kind: Service
metadata:
  name: keycloak
  namespace: ${KEYCLOAK_NAMESPACE}
  labels:
    app: keycloak
spec:
  type: ClusterIP
  ports:
    - port: 8080
      targetPort: 8080
      protocol: TCP
      name: http
  selector:
    app: keycloak
EOF
success "Keycloak deployment applied"

# Wait for Keycloak to be ready
info "Waiting for Keycloak to be ready (this may take 1-2 minutes)..."
kubectl wait --for=condition=Available deployment/keycloak \
  -n "${KEYCLOAK_NAMESPACE}" --timeout=300s
success "Keycloak is ready"

kubectl get pods -n "${KEYCLOAK_NAMESPACE}"

echo ""
success "Keycloak setup complete!"
echo "  Namespace: ${KEYCLOAK_NAMESPACE}"
echo "  Admin:     ${KEYCLOAK_ADMIN} / ${KEYCLOAK_ADMIN_PASSWORD}"
echo ""
echo "  To access the UI, run:"
echo "  kubectl port-forward svc/keycloak -n ${KEYCLOAK_NAMESPACE} ${KEYCLOAK_PORT}:8080 &"
echo "  Then open: http://localhost:${KEYCLOAK_PORT}"
echo ""
echo "  ╔══════════════════════════════════════════════════════════════════╗"
echo "  ║  NEXT STEPS (Manual in Keycloak UI):                           ║"
echo "  ╠══════════════════════════════════════════════════════════════════╣"
echo "  ║  1. Create realm: secure-lab                                   ║"
echo "  ║  2. Create client: secure-lab-app (OpenID Connect)             ║"
echo "  ║  3. Set Valid Redirect URIs:                                   ║"
echo "  ║     - http://secure-lab.local:9080/*                           ║"
echo "  ║     - http://localhost:9080/*                                  ║"
echo "  ║  4. Set Web Origins: + (allow all from redirect URIs)          ║"
echo "  ║  5. Copy Client Secret for APISIX openid-connect plugin        ║"
echo "  ║  6. Create a test user in the realm                            ║"
echo "  ╚══════════════════════════════════════════════════════════════════╝"
echo ""
warn "⚠️  PRODUCTION: Must use 'start' mode with PostgreSQL DB and TLS."
