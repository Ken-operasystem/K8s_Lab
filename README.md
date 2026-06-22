# 🔐 Secure GitOps Kubernetes Lab

A hands-on learning lab that builds a **production-style CI/CD pipeline** on your local machine using modern cloud-native tools. You'll push code to **GitLab**, which triggers **Jenkins** to build container images and push them to **Harbor**. A commit to the **GitOps repo** tells **Argo CD** to deploy the new version into a local **Kubernetes (k3d)** cluster. Traffic flows through **APISIX** as the API gateway, secrets are managed by **Infisical**, and authentication is handled by **Keycloak** via OpenID Connect.

Everything runs locally — no cloud account required.

---

## 📐 Architecture

```mermaid
graph LR
    subgraph Developer
        A["👩‍💻 Developer"]
    end

    subgraph "CI Pipeline"
        B["GitLab<br/>(Source Code)"]
        C["Jenkins<br/>(Build & Test)"]
        D["Harbor<br/>(Container Registry)"]
    end

    subgraph "CD Pipeline"
        E["GitOps Repo<br/>(Manifests)"]
        F["Argo CD<br/>(Deployment)"]
    end

    subgraph "Kubernetes / k3d"
        G["APISIX<br/>(API Gateway)"]
        H["Application<br/>(Pods)"]
        I["Infisical<br/>(Secrets)"]
        J["Keycloak<br/>(Auth / OIDC)"]
    end

    A -->|"git push"| B
    B -->|"webhook"| C
    C -->|"docker build & push"| D
    C -->|"update manifests"| E
    E -->|"watch & sync"| F
    F -->|"deploy"| H
    G -->|"route traffic"| H
    I -->|"inject secrets"| H
    J -->|"OIDC auth"| G
    A -->|"HTTPS request"| G

    style A fill:#4a90d9,stroke:#333,color:#fff
    style B fill:#fc6d26,stroke:#333,color:#fff
    style C fill:#d33833,stroke:#333,color:#fff
    style D fill:#60b932,stroke:#333,color:#fff
    style E fill:#fc6d26,stroke:#333,color:#fff
    style F fill:#ef7b4d,stroke:#333,color:#fff
    style G fill:#f73c56,stroke:#333,color:#fff
    style H fill:#326ce5,stroke:#333,color:#fff
    style I fill:#eed202,stroke:#333,color:#000
    style J fill:#4a90d9,stroke:#333,color:#fff
```

### Pipeline Flow (Text)

```
┌──────────┐     ┌──────────┐     ┌──────────┐     ┌──────────┐
│  GitLab  │────▶│ Jenkins  │────▶│  Harbor   │     │  GitOps  │
│ (source) │     │ (build)  │────▶│(registry) │     │  Repo    │
└──────────┘     └──────────┘     └──────────┘     └────┬─────┘
                                                        │
                                                        ▼
┌──────────┐     ┌──────────┐     ┌──────────┐     ┌──────────┐
│  APISIX  │────▶│   App    │◀────│ Argo CD  │◀────┘ (watch)  │
│(gateway) │     │  (pods)  │     │ (deploy) │                 
└──────────┘     └──────────┘     └──────────┘                 
      ▲               ▲
      │               │
┌──────────┐     ┌──────────┐
│ Keycloak │     │Infisical │
│  (OIDC)  │     │(secrets) │
└──────────┘     └──────────┘
```

---

## ✅ Prerequisites

| Tool              | Minimum Version | Purpose                    |
| ----------------- | --------------- | -------------------------- |
| Docker Desktop    | 4.x+            | Container runtime          |
| WSL2              | —               | Linux environment on Win   |
| k3d               | 5.x+            | Local Kubernetes clusters  |
| kubectl           | 1.27+           | Kubernetes CLI             |
| Helm              | 3.12+           | Kubernetes package manager |
| Git               | 2.x+            | Version control            |
| VS Code (optional)| Latest          | IDE with Kubernetes ext.   |
| curl / jq         | —               | API testing utilities      |

> **💡 Tip:** All CLI tools should be installed **inside WSL2**, not on Windows directly. Docker Desktop provides the Docker daemon via the WSL2 backend.

---

## 🚀 Quick Start

```bash
# 1. Clone this repository
git clone https://YOUR_GROUP@gitlab.com/YOUR_GROUP/secure-gitops-lab.git
cd secure-gitops-lab

# 2. Create the k3d cluster
k3d cluster create lab-cluster \
  --port "9080:80@loadbalancer" \
  --port "9443:443@loadbalancer" \
  --agents 2

# 3. Verify the cluster is running
kubectl cluster-info
kubectl get nodes

# 4. Follow the full lab guide
# See docs/LAB-GUIDE.md for step-by-step instructions
```

> **📖 Note:** The Quick Start only creates the cluster. Follow the **[Lab Guide](docs/LAB-GUIDE.md)** for the complete setup of all components (Harbor, Jenkins, Argo CD, APISIX, Infisical, Keycloak).

---

## 📁 Project Structure

```
k8s/
├── README.md                              # ← You are here
├── docs/
│   ├── LAB-GUIDE.md                       # Step-by-step lab walkthrough
│   ├── TROUBLESHOOTING.md                 # Common errors and fixes
│   └── SECURITY-NOTES.md                  # Security checklist & prod guidance
├── scripts/
│   ├── 00-prerequisites.sh                # Check / install required tools
│   ├── 01-setup-k3d.sh                    # Create k3d cluster
│   ├── 02-setup-harbor.sh                 # Deploy Harbor registry
│   ├── 03-setup-jenkins.sh                # Deploy Jenkins
│   ├── 04-setup-argocd.sh                 # Deploy Argo CD
│   ├── 05-setup-apisix.sh                 # Deploy APISIX Gateway
│   ├── 06-setup-infisical.sh              # Deploy Infisical Operator
│   ├── 07-setup-keycloak.sh               # Deploy Keycloak
│   ├── setup-all.sh                       # Run all setup scripts in order
│   ├── start-lab.sh                       # Start all lab services
│   ├── stop-lab.sh                        # Stop all lab services
│   └── check-all.sh                       # Smoke-test all components
├── secure-lab-app/                        # Application source code (this repo)
│   ├── src/
│   │   └── index.js                       # Express.js JSON API (port 3000)
│   ├── tests/
│   │   └── app.test.js                    # Node.js built-in test runner
│   ├── Dockerfile                         # node:20-alpine, non-root UID 1001
│   ├── Jenkinsfile                        # CI pipeline: test → build → push → GitOps
│   ├── package.json
│   └── README.md                          # App-specific docs (build, run, env vars)
└── secure-lab-gitops/                     # GitOps manifests (watched by Argo CD)
    ├── README.md
    ├── apps/
    │   └── demo-app/
    │       ├── namespace.yaml             # Namespace: secure-lab
    │       ├── deployment.yaml            # Deployment (2 replicas, RollingUpdate)
    │       ├── service.yaml               # ClusterIP Service → port 3000
    │       ├── apisix-route.yaml          # APISIX route: secure-lab.local → app
    │       ├── secret-temp.yaml           # Temporary lab secret (APP_SECRET)
    │       ├── infisical-secret.yaml      # Future: Infisical Operator secret sync
    │       └── kustomization.yaml         # Kustomize resource list
    └── argocd/
        └── demo-app-application.yaml      # Argo CD Application manifest
```

---

## 🌐 Service URLs

Once everything is running, access the services at:

| Service       | URL                              | Default Credentials                          |
| ------------- | -------------------------------- | -------------------------------------------- |
| **Jenkins**   | `http://localhost:8081`          | Admin / (auto-generated, see lab guide)      |
| **Harbor**    | `http://localhost:8082`          | `admin` / `Harbor12345`                      |
| **Argo CD**   | `http://localhost:8083`          | `admin` / (auto-generated, see lab guide)    |
| **Keycloak**  | `http://localhost:8084`          | `admin` / `admin`                            |
| **APISIX**    | `http://localhost:9080`          | — (API Gateway, no login UI)                 |
| **App**       | `http://localhost:9080/app`      | — (routed through APISIX)                    |

---

## 🔑 Placeholders

Throughout the documentation and configuration files, the following placeholders are used. **Replace them with your own values before running commands.**

| Placeholder                    | Description                                         | Example                          |
| ------------------------------ | --------------------------------------------------- | -------------------------------- |
| `YOUR_GROUP`                   | GitLab group or username                            | `my-team`                        |
| `YOUR_TOKEN`                   | GitLab personal access token                        | `glpat-xxxxxxxxxxxxxxxxxxxx`     |
| `YOUR_SECRET`                  | Generic secret / password placeholder               | `my-super-secret-value`          |
| `YOUR_HARBOR_HOST`             | Harbor registry hostname (usually `localhost:8082`)  | `core.harbor.domain`             |
| `YOUR_KEYCLOAK_CLIENT_SECRET`  | Keycloak OIDC client secret                         | `aBcDeFgH-1234-5678-iJkL`       |

> **⚠️ Warning:** Never commit real tokens, passwords, or secrets to Git. Use `.gitignore` to exclude `.env` files and credential files. See [Security Notes](docs/SECURITY-NOTES.md) for details.

---

## 📚 Documentation

| Document | Description |
| -------- | ----------- |
| **[Lab Guide](docs/LAB-GUIDE.md)** | Complete step-by-step walkthrough — start here |
| **[Troubleshooting](docs/TROUBLESHOOTING.md)** | Common errors, debugging commands, and fixes |
| **[Security Notes](docs/SECURITY-NOTES.md)** | What's OK for lab vs. production hardening checklist |

---

## 🤝 Contributing

Contributions are welcome! Whether you're fixing a typo, improving a lab step, or adding a new component:

1. **Fork** this repository
2. **Create a feature branch** (`git checkout -b feature/my-improvement`)
3. **Commit your changes** (`git commit -m 'Add: improved Keycloak setup docs'`)
4. **Push to the branch** (`git push origin feature/my-improvement`)
5. **Open a Pull Request** with a clear description of your changes

### Contribution Guidelines

- Follow the existing documentation style and formatting
- Test all commands before submitting
- Update the troubleshooting guide if you discover new failure modes
- Keep placeholder names consistent with the table above
- Add screenshots or expected output where helpful

---

## 📄 License

This project is licensed under the **MIT License**.

```
MIT License

Copyright (c) 2026 Secure GitOps Kubernetes Lab

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

---

<p align="center">
  <strong>Happy Learning! 🚀</strong><br/>
  If you find this lab useful, please ⭐ star the repository.
</p>
