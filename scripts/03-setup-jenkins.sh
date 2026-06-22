#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# 03-setup-jenkins.sh - Setup Jenkins CI Server
# =============================================================================
# Runs Jenkins as a Docker container with:
# - Docker socket mounted for building images
# - Port 8081 mapped to host
# - Persistent volume for Jenkins data
# - Required plugins pre-installed
# =============================================================================

JENKINS_CONTAINER="jenkins-secure-lab"
JENKINS_PORT="8081"
JENKINS_DATA="$HOME/jenkins-data"
JENKINS_IMAGE="jenkins/jenkins:lts"

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
RED='\033[0;31m'
NC='\033[0m'

info() { echo -e "${BLUE}[INFO]${NC} $1"; }
success() { echo -e "${GREEN}[OK]${NC} $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
error() { echo -e "${RED}[ERROR]${NC} $1"; }

echo "==========================================="
echo "  Phase 3: Setup Jenkins CI"
echo "==========================================="

# Check if Jenkins container already exists
if docker ps -a --format '{{.Names}}' | grep -q "^${JENKINS_CONTAINER}$"; then
  if docker ps --format '{{.Names}}' | grep -q "^${JENKINS_CONTAINER}$"; then
    success "Jenkins container '${JENKINS_CONTAINER}' is already running."
  else
    info "Starting existing Jenkins container..."
    docker start "${JENKINS_CONTAINER}"
    success "Jenkins container started."
  fi
else
  # Create Jenkins data directory
  mkdir -p "${JENKINS_DATA}"
  
  # Run Jenkins container
  info "Starting Jenkins container..."
  docker run -d \
    --name "${JENKINS_CONTAINER}" \
    --restart unless-stopped \
    -p "${JENKINS_PORT}:8080" \
    -p 50000:50000 \
    -v "${JENKINS_DATA}:/var/jenkins_home" \
    -v /var/run/docker.sock:/var/run/docker.sock \
    -v "$(which docker):/usr/bin/docker" \
    --group-add "$(getent group docker | cut -d: -f3)" \
    -e JAVA_OPTS="-Dhudson.plugins.git.GitSCM.ALLOW_LOCAL_CHECKOUT=true" \
    "${JENKINS_IMAGE}"
  
  success "Jenkins container started."
fi

# Wait for Jenkins to be ready
info "Waiting for Jenkins to start (this may take 1-2 minutes)..."
for i in $(seq 1 120); do
  if curl -sf "http://localhost:${JENKINS_PORT}/login" > /dev/null 2>&1; then
    success "Jenkins is ready!"
    break
  fi
  if [ "$i" -eq 120 ]; then
    error "Jenkins failed to start within 120 seconds"
    exit 1
  fi
  sleep 2
done

# Get initial admin password
info "Retrieving initial admin password..."
INITIAL_PASSWORD=$(docker exec "${JENKINS_CONTAINER}" cat /var/jenkins_home/secrets/initialAdminPassword 2>/dev/null || echo "Already configured")

# Install required plugins
info "Installing required Jenkins plugins..."
docker exec "${JENKINS_CONTAINER}" jenkins-plugin-cli --plugins \
  git \
  docker-workflow \
  docker-plugin \
  pipeline-stage-view \
  workflow-aggregator \
  credentials-binding \
  ssh-agent \
  gitlab-plugin \
  || warn "Plugin installation may require Jenkins restart"

# Restart Jenkins to activate plugins
info "Restarting Jenkins to activate plugins..."
docker restart "${JENKINS_CONTAINER}"
sleep 10

# Wait for Jenkins to be ready again
for i in $(seq 1 60); do
  if curl -sf "http://localhost:${JENKINS_PORT}/login" > /dev/null 2>&1; then
    break
  fi
  sleep 2
done

echo ""
success "Jenkins setup complete!"
echo "  URL:              http://localhost:${JENKINS_PORT}"
echo "  Initial Password: ${INITIAL_PASSWORD}"
echo ""
echo "  ╔══════════════════════════════════════════════════════════════╗"
echo "  ║  REQUIRED JENKINS CREDENTIALS (create manually in UI):     ║"
echo "  ╠══════════════════════════════════════════════════════════════╣"
echo "  ║  ID: harbor-host      Type: Secret text                    ║"
echo "  ║     → Harbor hostname (e.g., localhost:8082)                ║"
echo "  ║                                                            ║"
echo "  ║  ID: harbor-robot     Type: Username/Password              ║"
echo "  ║     → Harbor robot account credentials                     ║"
echo "  ║                                                            ║"
echo "  ║  ID: gitlab-ssh       Type: SSH Username with private key  ║"
echo "  ║     → GitLab SSH key for repo access                       ║"
echo "  ║                                                            ║"
echo "  ║  ID: gitops-repo-url  Type: Secret text                    ║"
echo "  ║     → GitOps repo SSH URL                                  ║"
echo "  ║                                                            ║"
echo "  ║  ID: infisical-token  Type: Secret text (optional)         ║"
echo "  ║     → Infisical machine identity token                     ║"
echo "  ╚══════════════════════════════════════════════════════════════╝"
