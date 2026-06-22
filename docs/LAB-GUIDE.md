# 📖 Lab Guide — Secure GitOps Kubernetes Lab

A step-by-step walkthrough to build a complete **GitLab → Jenkins → Harbor → Argo CD → Kubernetes → APISIX → Infisical → Keycloak** pipeline on your local machine.

> **⏱️ Estimated Time:** 2–3 hours for the full lab (experienced users: ~1 hour)

---

## Table of Contents

- [Phase 0: Prerequisites Verification](#phase-0-prerequisites-verification)
- [Phase 1: Create k3d Cluster](#phase-1-create-k3d-cluster)
- [Phase 2: Setup Harbor](#phase-2-setup-harbor)
- [Phase 3: Setup Jenkins](#phase-3-setup-jenkins)
- [Phase 4: Setup Argo CD](#phase-4-setup-argo-cd)
- [Phase 5: Setup APISIX](#phase-5-setup-apisix)
- [Phase 6: Setup Infisical](#phase-6-setup-infisical)
- [Phase 7: Setup Keycloak](#phase-7-setup-keycloak)
- [Phase 8: End-to-End Test](#phase-8-end-to-end-test)

---

## Phase 0: Prerequisites Verification

Before starting, ensure all required tools are installed and working.

### Checklist

Run each command and confirm the output:

```bash
# Docker
docker version
# ✅ Expected: Client and Server version information (e.g., 24.x or 27.x)

# Docker Compose
docker compose version
# ✅ Expected: Docker Compose version v2.x.x

# k3d
k3d version
# ✅ Expected: k3d version v5.x.x

# kubectl
kubectl version --client
# ✅ Expected: Client Version: v1.27+ or higher

# Helm
helm version
# ✅ Expected: version.BuildInfo{Version:"v3.12+", ...}

# Git
git version
# ✅ Expected: git version 2.x.x

# curl & jq
curl --version | head -1
jq --version
# ✅ Expected: version numbers for both
```

### Verify Docker Desktop

```bash
# Confirm Docker daemon is running
docker info | grep "Server Version"
# ✅ Expected: Server Version: 24.x or similar

# Confirm WSL2 backend
wsl --list --verbose
# ✅ Expected: Your distro shows VERSION 2
```

> **⚠️ Warning:** If Docker Desktop is not running, start it from the Windows Start Menu. Enable the **WSL2 backend** in Docker Desktop → Settings → General → "Use the WSL 2 based engine".

### System Resources

Ensure Docker Desktop has sufficient resources allocated:

| Resource | Minimum | Recommended |
| -------- | ------- | ----------- |
| CPU      | 4 cores | 6+ cores    |
| Memory   | 8 GB    | 12+ GB      |
| Disk     | 30 GB   | 50+ GB      |

> **💡 Tip:** Check Docker Desktop → Settings → Resources → WSL Integration to adjust limits.

---

## Phase 1: Create k3d Cluster

k3d creates a lightweight Kubernetes cluster running inside Docker containers.

### Step 1.1: Create the Cluster

```bash
k3d cluster create lab-cluster \
  --port "9080:80@loadbalancer" \
  --port "9443:443@loadbalancer" \
  --agents 2 \
  --k3s-arg "--disable=traefik@server:0"
```

> **📖 Note:** We disable Traefik because we'll use APISIX as the ingress controller instead. The `--agents 2` flag creates two worker nodes for a more realistic cluster.

**Expected output:**
```
INFO[0000] Prep: Network
INFO[0000] Created network 'k3d-lab-cluster'
INFO[0000] Created image volume k3d-lab-cluster-images
INFO[0000] Starting new tools node...
INFO[0001] Creating node 'k3d-lab-cluster-server-0'
INFO[0001] Creating node 'k3d-lab-cluster-agent-0'
INFO[0001] Creating node 'k3d-lab-cluster-agent-1'
INFO[0001] Creating LoadBalancer 'k3d-lab-cluster-serverlb'
...
INFO[0030] Cluster 'lab-cluster' created successfully!
INFO[0030] You can now use it like this:
kubectl cluster-info
```

### Step 1.2: Verify the Cluster

```bash
# Switch context
kubectl config use-context k3d-lab-cluster

# Check cluster info
kubectl cluster-info
# ✅ Expected: Kubernetes control plane is running at https://0.0.0.0:xxxxx

# Check nodes
kubectl get nodes
# ✅ Expected: 1 server + 2 agents, all STATUS = Ready
```

**Expected `kubectl get nodes` output:**
```
NAME                        STATUS   ROLES                  AGE   VERSION
k3d-lab-cluster-server-0    Ready    control-plane,master   30s   v1.28.x+k3s1
k3d-lab-cluster-agent-0     Ready    <none>                 25s   v1.28.x+k3s1
k3d-lab-cluster-agent-1     Ready    <none>                 25s   v1.28.x+k3s1
```

### Step 1.3: Create Namespaces

```bash
kubectl create namespace harbor
kubectl create namespace jenkins
kubectl create namespace argocd
kubectl create namespace apisix
kubectl create namespace infisical
kubectl create namespace keycloak
kubectl create namespace secure-lab
```

> **✅ Expected Result:** Each command returns `namespace/<name> created`. You now have a running k3d cluster with all required namespaces.

---

## Phase 2: Setup Harbor

Harbor is an enterprise-grade container registry with vulnerability scanning and access control.

### Step 2.1: Download and Extract Harbor Installer

```bash
# Download Harbor offline installer (check for latest version)
HARBOR_VERSION="v2.10.0"
curl -LO "https://github.com/goharbor/harbor/releases/download/${HARBOR_VERSION}/harbor-offline-installer-${HARBOR_VERSION}.tgz"

# Extract
tar xvf harbor-offline-installer-${HARBOR_VERSION}.tgz
cd harbor
```

### Step 2.2: Configure Harbor

```bash
# Copy the template
cp harbor.yml.tmpl harbor.yml
```

Edit `harbor.yml` with the following changes:

```yaml
# harbor.yml — Key settings to modify:

hostname: YOUR_HARBOR_HOST    # e.g., localhost or your machine's IP

http:
  port: 8082

# Comment out or remove the entire HTTPS block for local lab
# https:
#   port: 443
#   certificate: /your/certificate/path
#   private_key: /your/private/key/path

harbor_admin_password: Harbor12345

database:
  password: root123

data_volume: /data/harbor
```

> **⚠️ Warning:** This configuration uses HTTP (not HTTPS) and a default password. This is **only acceptable for a local lab**. See [Security Notes](SECURITY-NOTES.md) for production requirements.

### Step 2.3: Install and Start Harbor

```bash
# Run the installer with Trivy scanner (optional)
sudo ./install.sh --with-trivy

# Verify all containers are running
docker compose -f docker-compose.yml ps
```

**Expected output (all containers UP):**
```
NAME                     STATUS
harbor-core              running (healthy)
harbor-db                running (healthy)
harbor-jobservice        running (healthy)
harbor-log               running (healthy)
harbor-portal            running (healthy)
harbor-redis             running (healthy)
nginx                    running (healthy)
registry                 running (healthy)
registryctl              running (healthy)
trivy-adapter            running (healthy)
```

**📷 What you should see:** Navigate to `http://localhost:8082` — the Harbor login page. Log in with `admin` / `Harbor12345`.

### Step 2.4: Create a Project and Robot Account

```bash
# Create a project via API
curl -u "admin:Harbor12345" -X POST \
  "http://localhost:8082/api/v2.0/projects" \
  -H "Content-Type: application/json" \
  -d '{
    "project_name": "secure-lab",
    "public": false
  }'
# ✅ Expected: HTTP 201 Created

# Create a robot account for Jenkins to push images
curl -u "admin:Harbor12345" -X POST \
  "http://localhost:8082/api/v2.0/robots" \
  -H "Content-Type: application/json" \
  -d '{
    "name": "jenkins-push",
    "description": "Robot account for Jenkins CI",
    "duration": -1,
    "level": "project",
    "permissions": [
      {
        "namespace": "secure-lab",
        "kind": "project",
        "access": [
          {"resource": "repository", "action": "push"},
          {"resource": "repository", "action": "pull"},
          {"resource": "tag", "action": "create"},
          {"resource": "tag", "action": "list"}
        ]
      }
    ]
  }'
# ✅ Expected: JSON response with "name" and "secret" fields
```

> **💡 Tip:** Save the robot account `secret` from the response — you'll need it for Jenkins credentials. The username will be something like `robot$jenkins-push`.

### Step 2.5: Configure k3d Insecure Registry

For k3d to pull images from Harbor over HTTP, create a registry config:

```bash
# Create registries config file
cat <<EOF > /tmp/registries.yaml
mirrors:
  "YOUR_HARBOR_HOST:8082":
    endpoint:
      - "http://YOUR_HARBOR_HOST:8082"
configs:
  "YOUR_HARBOR_HOST:8082":
    auth:
      username: "robot\$jenkins-push"
      password: "YOUR_SECRET"
EOF

# Delete and recreate cluster with registry config
k3d cluster delete lab-cluster
k3d cluster create lab-cluster \
  --port "9080:80@loadbalancer" \
  --port "9443:443@loadbalancer" \
  --agents 2 \
  --k3s-arg "--disable=traefik@server:0" \
  --registry-config /tmp/registries.yaml
```

> **📖 Note:** After recreating the cluster, you'll need to recreate the namespaces from Step 1.3.

> **✅ Expected Result:** Harbor is running at `http://localhost:8082`, the `secure-lab` project exists, and k3d is configured to pull from Harbor.

---

## Phase 3: Setup Jenkins

Jenkins orchestrates the CI pipeline — building Docker images and pushing them to Harbor.

### Step 3.1: Run Jenkins Container

```bash
docker run -d \
  --name jenkins \
  --restart unless-stopped \
  -p 8081:8080 \
  -p 50000:50000 \
  -v jenkins_home:/var/jenkins_home \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -e JAVA_OPTS="-Xmx1024m" \
  jenkins/jenkins:lts
```

> **⚠️ Warning:** Mounting the Docker socket (`docker.sock`) gives Jenkins root-level access to Docker. This is acceptable for a local lab but **must not** be done in production.

### Step 3.2: Get Initial Admin Password

```bash
# Wait about 30 seconds for Jenkins to start, then:
docker exec jenkins cat /var/jenkins_home/secrets/initialAdminPassword
```

**Expected output:**
```
a1b2c3d4e5f6g7h8i9j0k1l2m3n4o5p6
```

**📷 What you should see:** Navigate to `http://localhost:8081` — the Jenkins "Unlock Jenkins" page. Paste the password from above.

### Step 3.3: Complete Jenkins Setup Wizard

1. Choose **"Install suggested plugins"** — wait for installation to complete
2. Create your admin user (or continue as admin)
3. Set Jenkins URL to `http://localhost:8081/`
4. Click **"Start using Jenkins"**

### Step 3.4: Install Additional Plugins

Navigate to **Manage Jenkins → Plugins → Available plugins** and install:

| Plugin             | Purpose                              |
| ------------------ | ------------------------------------ |
| Docker Pipeline    | Build Docker images in pipelines     |
| Git                | Git SCM integration (usually pre-installed) |
| Pipeline           | Declarative/scripted pipelines (usually pre-installed) |
| Credentials Binding| Inject credentials into builds       |
| SSH Agent          | SSH key-based authentication         |

### Step 3.5: Configure Credentials

Navigate to **Manage Jenkins → Credentials → System → Global credentials → Add Credentials**:

#### Credential 1: `harbor-host`

| Field      | Value                      |
| ---------- | -------------------------- |
| Kind       | Secret text                |
| Scope      | Global                     |
| Secret     | `YOUR_HARBOR_HOST:8082`    |
| ID         | `harbor-host`              |
| Description| Harbor registry hostname   |

#### Credential 2: `harbor-robot`

| Field      | Value                          |
| ---------- | ------------------------------ |
| Kind       | Username with password         |
| Scope      | Global                         |
| Username   | `robot$jenkins-push`           |
| Password   | *(robot secret from Phase 2)*  |
| ID         | `harbor-robot`                 |
| Description| Harbor robot account for push  |

#### Credential 3: `gitlab-ssh`

| Field      | Value                          |
| ---------- | ------------------------------ |
| Kind       | SSH Username with private key  |
| Scope      | Global                         |
| ID         | `gitlab-ssh`                   |
| Username   | `git`                          |
| Private Key| *(paste your GitLab SSH key)*  |
| Description| GitLab SSH access              |

#### Credential 4: `gitops-repo-url`

| Field      | Value                                              |
| ---------- | -------------------------------------------------- |
| Kind       | Secret text                                        |
| Scope      | Global                                             |
| Secret     | `https://YOUR_TOKEN@gitlab.com/YOUR_GROUP/gitops-repo.git` |
| ID         | `gitops-repo-url`                                  |
| Description| GitOps repo URL with token                         |

### Step 3.6: Create the Pipeline

1. From the Jenkins dashboard, click **"New Item"**
2. Enter name: `secure-lab-pipeline`
3. Select **"Pipeline"** → Click OK
4. Under **Pipeline** section:
   - Definition: **Pipeline script from SCM**
   - SCM: **Git**
   - Repository URL: `git@gitlab.com:YOUR_GROUP/secure-lab-app.git`
   - Credentials: `gitlab-ssh`
   - Branch: `*/main`
   - Script Path: `Jenkinsfile`
5. Under **Build Triggers** (optional):
   - Check **"Poll SCM"** with schedule `H/5 * * * *` (every 5 minutes)
6. Click **Save**

### Example Jenkinsfile

```groovy
pipeline {
    agent any

    environment {
        HARBOR_HOST    = credentials('harbor-host')
        HARBOR_CREDS   = credentials('harbor-robot')
        GITOPS_REPO    = credentials('gitops-repo-url')
        IMAGE_NAME     = "secure-lab/app"
        IMAGE_TAG      = "${env.BUILD_NUMBER}"
    }

    stages {
        stage('Checkout') {
            steps {
                checkout scm
            }
        }

        stage('Build Image') {
            steps {
                sh """
                    docker build -t ${HARBOR_HOST}/${IMAGE_NAME}:${IMAGE_TAG} ./app/
                    docker tag ${HARBOR_HOST}/${IMAGE_NAME}:${IMAGE_TAG} \
                               ${HARBOR_HOST}/${IMAGE_NAME}:latest
                """
            }
        }

        stage('Push to Harbor') {
            steps {
                sh """
                    echo "${HARBOR_CREDS_PSW}" | docker login ${HARBOR_HOST} \
                        -u "${HARBOR_CREDS_USR}" --password-stdin
                    docker push ${HARBOR_HOST}/${IMAGE_NAME}:${IMAGE_TAG}
                    docker push ${HARBOR_HOST}/${IMAGE_NAME}:latest
                """
            }
        }

        stage('Update GitOps Repo') {
            steps {
                sh """
                    git clone ${GITOPS_REPO} gitops-update
                    cd gitops-update
                    sed -i "s|image:.*|image: ${HARBOR_HOST}/${IMAGE_NAME}:${IMAGE_TAG}|" \
                        gitops/base/deployment.yaml
                    git config user.email "jenkins@lab.local"
                    git config user.name "Jenkins CI"
                    git add .
                    git commit -m "Update image to ${IMAGE_TAG}"
                    git push origin main
                """
            }
        }
    }

    post {
        always {
            sh "docker logout ${HARBOR_HOST} || true"
            cleanWs()
        }
    }
}
```

> **✅ Expected Result:** Jenkins is running at `http://localhost:8081`, all four credentials are configured, and the pipeline job is created pointing to your GitLab repository.

---

## Phase 4: Setup Argo CD

Argo CD watches the GitOps repo and automatically synchronizes the desired state into the cluster.

### Step 4.1: Install Argo CD

```bash
# Install Argo CD into the argocd namespace
kubectl apply -n argocd \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml

# Wait for all pods to be ready
kubectl wait --for=condition=Ready pods --all -n argocd --timeout=300s
```

**Expected output:**
```
pod/argocd-application-controller-0 condition met
pod/argocd-dex-server-xxxxxxxxxx-xxxxx condition met
pod/argocd-redis-xxxxxxxxxx-xxxxx condition met
pod/argocd-repo-server-xxxxxxxxxx-xxxxx condition met
pod/argocd-server-xxxxxxxxxx-xxxxx condition met
```

### Step 4.2: Get the Initial Admin Password

```bash
# The initial password is stored in a Kubernetes secret
kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath="{.data.password}" | base64 -d
echo  # Add newline for readability
```

**Expected output:**
```
xYzAbCdEfGhIjKlM
```

> **💡 Tip:** Save this password. You can change it later via the Argo CD CLI or UI.

### Step 4.3: Port-Forward the Argo CD UI

```bash
# Run in a separate terminal — this command blocks
kubectl port-forward svc/argocd-server -n argocd 8083:443
```

**📷 What you should see:** Navigate to `https://localhost:8083` (accept the self-signed certificate warning). The Argo CD login page appears. Log in with `admin` and the password from Step 4.2.

### Step 4.4: Add the GitOps Repository

```bash
# Install Argo CD CLI (if not already installed)
# Linux/WSL:
curl -sSL -o argocd https://github.com/argoproj/argo-cd/releases/latest/download/argocd-linux-amd64
chmod +x argocd
sudo mv argocd /usr/local/bin/

# Login to Argo CD
argocd login localhost:8083 --insecure --username admin --password <password-from-step-4.2>

# Add the GitOps repository
argocd repo add https://gitlab.com/YOUR_GROUP/gitops-repo.git \
  --username YOUR_GROUP \
  --password YOUR_TOKEN \
  --name gitops-repo
```

**Expected output:**
```
Repository 'https://gitlab.com/YOUR_GROUP/gitops-repo.git' added
```

**Alternatively**, create a repository secret via kubectl:

```yaml
# argocd/repository-secret.yaml
apiVersion: v1
kind: Secret
metadata:
  name: gitops-repo-creds
  namespace: argocd
  labels:
    argocd.argoproj.io/secret-type: repository
type: Opaque
stringData:
  url: https://gitlab.com/YOUR_GROUP/gitops-repo.git
  username: YOUR_GROUP
  password: YOUR_TOKEN
```

```bash
kubectl apply -f argocd/repository-secret.yaml
```

### Step 4.5: Create the Argo CD Application

```yaml
# argocd/application.yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: secure-lab-app
  namespace: argocd
spec:
  project: default
  source:
    repoURL: https://gitlab.com/YOUR_GROUP/gitops-repo.git
    targetRevision: main
    path: gitops/overlays/dev
  destination:
    server: https://kubernetes.default.svc
    namespace: secure-lab
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
    syncOptions:
      - CreateNamespace=true
```

```bash
kubectl apply -f argocd/application.yaml

# Verify the application
argocd app get secure-lab-app
```

**Expected output:**
```
Name:               argocd/secure-lab-app
Project:            default
Server:             https://kubernetes.default.svc
Namespace:          secure-lab
URL:                https://localhost:8083/applications/secure-lab-app
...
Health Status:      Healthy
Sync Status:        Synced
```

**📷 What you should see:** In the Argo CD UI, the `secure-lab-app` application appears with a green "Synced" and "Healthy" status. Clicking it shows the resource tree with Deployment, Service, and other resources.

> **✅ Expected Result:** Argo CD is running at `https://localhost:8083`, the GitOps repo is connected, and the Application is created with auto-sync enabled.

---

## Phase 5: Setup APISIX

Apache APISIX serves as the API gateway and ingress controller for the cluster.

### Step 5.1: Add APISIX Helm Repository

```bash
helm repo add apisix https://charts.apiseven.com
helm repo update
```

### Step 5.2: Create APISIX Values File

```yaml
# helm/apisix-values.yaml
apisix:
  enabled: true
  kind: DaemonSet   # Or Deployment

gateway:
  type: NodePort
  http:
    enabled: true
    containerPort: 9080
  tls:
    enabled: false

admin:
  enabled: true
  type: ClusterIP
  allow:
    ipList:
      - 0.0.0.0/0    # Lab only — restrict in production

ingress-controller:
  enabled: true
  config:
    apisix:
      serviceNamespace: apisix

dashboard:
  enabled: false      # Disabled for security; enable if needed for debugging

etcd:
  enabled: true
  replicaCount: 1     # Single replica for lab
```

### Step 5.3: Install APISIX

```bash
helm install apisix apisix/apisix \
  --namespace apisix \
  -f helm/apisix-values.yaml \
  --wait --timeout 300s
```

**Expected output:**
```
NAME: apisix
LAST DEPLOYED: ...
NAMESPACE: apisix
STATUS: deployed
```

### Step 5.4: Verify APISIX Pods

```bash
kubectl get pods -n apisix
```

**Expected output:**
```
NAME                                         READY   STATUS    RESTARTS   AGE
apisix-xxxxxxxxxx-xxxxx                      1/1     Running   0          60s
apisix-etcd-0                                1/1     Running   0          60s
apisix-ingress-controller-xxxxxxxxxx-xxxxx   1/1     Running   0          60s
```

### Step 5.5: Create a Route to the Application

```yaml
# Create an ApisixRoute CRD to route traffic to the app
apiVersion: apisix.apache.org/v2
kind: ApisixRoute
metadata:
  name: secure-lab-route
  namespace: secure-lab
spec:
  http:
    - name: app-route
      match:
        hosts:
          - localhost
        paths:
          - /app/*
      backends:
        - serviceName: secure-lab-app
          servicePort: 80
      plugins:
        - name: proxy-rewrite
          enable: true
          config:
            regex_uri:
              - "^/app/(.*)"
              - "/$1"
```

```bash
kubectl apply -f apisix-route.yaml

# Test the route
curl -i http://localhost:9080/app/
# ✅ Expected: HTTP 200 response from your application
```

### Step 5.6: Verify Routes

```bash
# List all APISIX routes via the Admin API (from within the cluster)
kubectl exec -n apisix deploy/apisix -- \
  curl -s http://127.0.0.1:9180/apisix/admin/routes \
  -H "X-API-KEY: edd1c9f034335f136f87ad84b625c8f1" | jq '.list[].value.uri'
```

> **✅ Expected Result:** APISIX is running in the cluster, the ingress controller is managing routes, and traffic to `http://localhost:9080/app/` reaches your application.

---

## Phase 6: Setup Infisical

Infisical provides external secret management, syncing secrets from a central vault into Kubernetes Secrets.

### Step 6.1: Install the Infisical Operator

```bash
# Add the Infisical Helm repo
helm repo add infisical https://dl.infisical.com/repos/helm-charts
helm repo update

# Install the operator
helm install infisical-operator infisical/secrets-operator \
  --namespace infisical \
  --wait --timeout 300s
```

**Verify the operator is running:**

```bash
kubectl get pods -n infisical
```

**Expected output:**
```
NAME                                              READY   STATUS    RESTARTS   AGE
infisical-secrets-operator-xxxxxxxxxx-xxxxx       1/1     Running   0          30s
```

### Step 6.2: Create a Machine Identity in Infisical

1. Sign up at [https://app.infisical.com](https://app.infisical.com) (or use a self-hosted instance)
2. Create a new **Project** called `secure-lab`
3. Add your secrets (e.g., `DB_PASSWORD`, `API_KEY`)
4. Go to **Settings → Machine Identities**
5. Create a new identity: `k8s-operator`
6. Choose **Universal Auth** as the authentication method
7. Copy the **Client ID** and **Client Secret**

> **💡 Tip:** Machine Identities provide non-human access to Infisical. The Universal Auth method works best for Kubernetes operators.

### Step 6.3: Create the Token Secret in Kubernetes

```bash
kubectl create secret generic infisical-machine-identity \
  --namespace secure-lab \
  --from-literal=clientId="YOUR_INFISICAL_CLIENT_ID" \
  --from-literal=clientSecret="YOUR_INFISICAL_CLIENT_SECRET"
```

### Step 6.4: Apply InfisicalSecret CRD

```yaml
# infisical/infisical-secret.yaml
apiVersion: secrets.infisical.com/v1alpha1
kind: InfisicalSecret
metadata:
  name: app-secrets
  namespace: secure-lab
spec:
  hostAPI: https://app.infisical.com/api   # Or your self-hosted URL
  resyncInterval: 60   # Sync every 60 seconds
  authentication:
    universalAuth:
      secretsScope:
        projectSlug: secure-lab
        envSlug: dev
        secretsPath: /
      credentialsRef:
        secretName: infisical-machine-identity
        secretNamespace: secure-lab
  managedSecretReference:
    secretName: secure-lab-secrets
    secretNamespace: secure-lab
    creationPolicy: Owner
```

```bash
kubectl apply -f infisical/infisical-secret.yaml

# Verify the secret was created
kubectl get secrets -n secure-lab
```

**Expected output:**
```
NAME                          TYPE     DATA   AGE
infisical-machine-identity    Opaque   2      60s
secure-lab-secrets            Opaque   2      10s    ← Synced from Infisical!
```

```bash
# Inspect the synced secret (base64-encoded values)
kubectl get secret secure-lab-secrets -n secure-lab -o jsonpath="{.data}" | jq .
```

> **⚠️ Warning:** The InfisicalSecret CRD schema may change between operator versions. Always check the [official Infisical docs](https://infisical.com/docs/integrations/platforms/kubernetes) for the latest schema.

> **✅ Expected Result:** The Infisical operator is running, and secrets from your Infisical project are automatically synced into the `secure-lab-secrets` Kubernetes Secret.

---

## Phase 7: Setup Keycloak

Keycloak provides Identity and Access Management with OpenID Connect (OIDC) for the lab application.

### Step 7.1: Deploy Keycloak in Dev Mode

```yaml
# keycloak/deployment.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: keycloak
  namespace: keycloak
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
          image: quay.io/keycloak/keycloak:24.0
          args: ["start-dev"]
          env:
            - name: KEYCLOAK_ADMIN
              value: "admin"
            - name: KEYCLOAK_ADMIN_PASSWORD
              value: "admin"
            - name: KC_HTTP_PORT
              value: "8080"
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
---
# keycloak/service.yaml
apiVersion: v1
kind: Service
metadata:
  name: keycloak
  namespace: keycloak
spec:
  selector:
    app: keycloak
  ports:
    - port: 8080
      targetPort: 8080
      name: http
  type: ClusterIP
```

```bash
kubectl apply -f keycloak/deployment.yaml
kubectl apply -f keycloak/service.yaml

# Wait for Keycloak to be ready
kubectl wait --for=condition=Ready pod -l app=keycloak -n keycloak --timeout=120s

# Port-forward to access the UI
kubectl port-forward svc/keycloak -n keycloak 8084:8080
```

> **⚠️ Warning:** `start-dev` mode disables HTTPS, uses an embedded H2 database, and is **not suitable for production**. See [Security Notes](SECURITY-NOTES.md).

**📷 What you should see:** Navigate to `http://localhost:8084` — the Keycloak admin console. Log in with `admin` / `admin`.

### Step 7.2: Create Realm `secure-lab`

1. In the Keycloak admin console, click the dropdown in the top-left (currently says "master")
2. Click **"Create Realm"**
3. Set **Realm name**: `secure-lab`
4. Click **Create**

**Via API (alternative):**

```bash
# Get admin token
TOKEN=$(curl -s -X POST "http://localhost:8084/realms/master/protocol/openid-connect/token" \
  -H "Content-Type: application/x-www-form-urlencoded" \
  -d "username=admin&password=admin&grant_type=password&client_id=admin-cli" \
  | jq -r '.access_token')

# Create realm
curl -s -X POST "http://localhost:8084/admin/realms" \
  -H "Authorization: Bearer ${TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{
    "realm": "secure-lab",
    "enabled": true,
    "displayName": "Secure Lab"
  }'
# ✅ Expected: HTTP 201 (no body)
```

### Step 7.3: Create Client `secure-lab-app`

1. Navigate to **secure-lab realm → Clients → Create client**
2. Configure:

| Setting            | Value                                           |
| ------------------ | ----------------------------------------------- |
| Client type        | OpenID Connect                                  |
| Client ID          | `secure-lab-app`                                |
| Name               | Secure Lab Application                          |
| Client authentication | **ON** (confidential client)                 |
| Authorization      | OFF                                             |

3. Click **Next**

### Step 7.4: Configure Redirect URIs

On the **Access settings** page:

| Setting                  | Value                                          |
| ------------------------ | ---------------------------------------------- |
| Root URL                 | `http://localhost:9080`                         |
| Home URL                 | `http://localhost:9080/app`                     |
| Valid redirect URIs      | `http://localhost:9080/*`                       |
| Valid post logout URIs   | `http://localhost:9080/*`                       |
| Web origins              | `http://localhost:9080`                         |

Click **Save**.

**Via API (alternative):**

```bash
curl -s -X POST "http://localhost:8084/admin/realms/secure-lab/clients" \
  -H "Authorization: Bearer ${TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{
    "clientId": "secure-lab-app",
    "name": "Secure Lab Application",
    "enabled": true,
    "clientAuthenticatorType": "client-secret",
    "redirectUris": ["http://localhost:9080/*"],
    "webOrigins": ["http://localhost:9080"],
    "publicClient": false,
    "protocol": "openid-connect",
    "standardFlowEnabled": true,
    "directAccessGrantsEnabled": true
  }'
# ✅ Expected: HTTP 201
```

### Step 7.5: Get the Client Secret

1. Go to **secure-lab realm → Clients → secure-lab-app → Credentials**
2. Copy the **Client secret** value

**Via API:**

```bash
# Get the client UUID first
CLIENT_UUID=$(curl -s "http://localhost:8084/admin/realms/secure-lab/clients?clientId=secure-lab-app" \
  -H "Authorization: Bearer ${TOKEN}" | jq -r '.[0].id')

# Get the client secret
curl -s "http://localhost:8084/admin/realms/secure-lab/clients/${CLIENT_UUID}/client-secret" \
  -H "Authorization: Bearer ${TOKEN}" | jq -r '.value'
```

**Expected output:**
```
aBcDeFgH-1234-5678-iJkL-mNoPqRsTuVwX
```

> **💡 Tip:** This is your `YOUR_KEYCLOAK_CLIENT_SECRET` placeholder value. Store it in Infisical or as a Kubernetes Secret.

### Step 7.6: Create a Test User

1. Go to **secure-lab realm → Users → Add user**
2. Set:
   - Username: `testuser`
   - Email: `testuser@lab.local`
   - First name: `Test`
   - Last name: `User`
   - Email verified: **ON**
3. Click **Create**
4. Go to the **Credentials** tab → **Set password**:
   - Password: `testpassword`
   - Temporary: **OFF**

> **✅ Expected Result:** Keycloak is running at `http://localhost:8084`, the `secure-lab` realm exists, the `secure-lab-app` client is configured with proper redirect URIs, and a test user is created.

---

## Phase 8: End-to-End Test

Time to verify the entire pipeline works from code push to authenticated access!

### Step 8.1: Push Code to GitLab

```bash
# Make a change to the application
cd app/src
echo "// Version 2 - $(date)" >> index.js

# Commit and push
git add .
git commit -m "feat: trigger pipeline v2"
git push origin main
```

### Step 8.2: Watch Jenkins Build

**📷 What to look for in Jenkins UI (`http://localhost:8081`):**

1. The `secure-lab-pipeline` job should start automatically (or trigger manually)
2. Watch the **Console Output** — you should see:
   - ✅ `Checkout` — source code cloned
   - ✅ `Build Image` — Docker image built successfully
   - ✅ `Push to Harbor` — image pushed to `YOUR_HARBOR_HOST:8082/secure-lab/app:BUILD_NUMBER`
   - ✅ `Update GitOps Repo` — deployment.yaml updated with new image tag

```bash
# Verify the image exists in Harbor
curl -s -u "admin:Harbor12345" \
  "http://localhost:8082/api/v2.0/projects/secure-lab/repositories/app/artifacts" \
  | jq '.[].tags[].name'
# ✅ Expected: Build number tags like "1", "2", "latest"
```

### Step 8.3: Watch Argo CD Sync

**📷 What to look for in Argo CD UI (`https://localhost:8083`):**

1. The `secure-lab-app` Application should detect the GitOps repo change
2. Status transitions: `OutOfSync` → `Syncing` → `Synced`
3. Health status: `Progressing` → `Healthy`

```bash
# CLI verification
argocd app get secure-lab-app
# ✅ Expected: Sync Status = Synced, Health Status = Healthy

# Check that pods are running with the new image
kubectl get pods -n secure-lab -o wide
kubectl describe pod -n secure-lab -l app=secure-lab-app | grep "Image:"
# ✅ Expected: Image should show the new build number tag
```

### Step 8.4: Test Application via APISIX

```bash
# Basic connectivity test
curl -i http://localhost:9080/app/
# ✅ Expected: HTTP 200 with application response

# Test with headers
curl -v http://localhost:9080/app/health
# ✅ Expected: HTTP 200 with health check response
```

### Step 8.5: Test OIDC Authentication Flow

```bash
# Step 1: Get the OIDC discovery document
curl -s http://localhost:8084/realms/secure-lab/.well-known/openid-configuration | jq .
# ✅ Expected: JSON with authorization_endpoint, token_endpoint, etc.

# Step 2: Get a token using the test user (Resource Owner Password Grant — lab only)
curl -s -X POST "http://localhost:8084/realms/secure-lab/protocol/openid-connect/token" \
  -H "Content-Type: application/x-www-form-urlencoded" \
  -d "grant_type=password" \
  -d "client_id=secure-lab-app" \
  -d "client_secret=YOUR_KEYCLOAK_CLIENT_SECRET" \
  -d "username=testuser" \
  -d "password=testpassword" \
  -d "scope=openid" | jq .
# ✅ Expected: JSON with access_token, refresh_token, id_token

# Step 3: Use the token to access a protected endpoint
TOKEN=$(curl -s -X POST "http://localhost:8084/realms/secure-lab/protocol/openid-connect/token" \
  -H "Content-Type: application/x-www-form-urlencoded" \
  -d "grant_type=password&client_id=secure-lab-app&client_secret=YOUR_KEYCLOAK_CLIENT_SECRET&username=testuser&password=testpassword&scope=openid" \
  | jq -r '.access_token')

curl -i http://localhost:9080/app/protected \
  -H "Authorization: Bearer ${TOKEN}"
# ✅ Expected: HTTP 200 with protected resource data
```

### Step 8.6: Verify Secrets from Infisical

```bash
# Check that secrets are synced and up-to-date
kubectl get secret secure-lab-secrets -n secure-lab -o yaml
# ✅ Expected: Secret exists with data fields matching your Infisical project

# Check the InfisicalSecret status
kubectl get infisicalsecret -n secure-lab
# ✅ Expected: STATUS = Healthy, SYNCED = True
```

### 🎯 End-to-End Summary Checklist

| Step | Component | What to Verify | Status |
| ---- | --------- | -------------- | ------ |
| 1 | GitLab | Code pushed, webhook fires | ☐ |
| 2 | Jenkins | Build completes, image pushed, GitOps updated | ☐ |
| 3 | Harbor | Image visible in `secure-lab/app` repo | ☐ |
| 4 | Argo CD | App synced and healthy | ☐ |
| 5 | Kubernetes | Pods running with correct image | ☐ |
| 6 | APISIX | Route returns HTTP 200 | ☐ |
| 7 | Infisical | Secrets synced into cluster | ☐ |
| 8 | Keycloak | OIDC token obtained, protected endpoint accessible | ☐ |

> **🎉 Congratulations!** If all checks pass, you have a fully working GitOps CI/CD pipeline with API gateway, secrets management, and OIDC authentication — all running locally!

---

## What's Next?

- Add **vulnerability scanning** in Harbor (Trivy) and fail builds on critical CVEs
- Configure **APISIX rate limiting** and JWT validation plugins
- Set up **Argo CD notifications** (Slack, email) for sync events
- Implement **network policies** to restrict pod-to-pod communication
- Try **canary deployments** using Argo Rollouts
- Add **monitoring** with Prometheus + Grafana

---

> **📚 More Resources:**
> - [Troubleshooting Guide](TROUBLESHOOTING.md) — when things go wrong
> - [Security Notes](SECURITY-NOTES.md) — lab vs. production checklist
> - [Main README](../README.md) — project overview and structure
