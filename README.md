# AKS Tenant Platform

A Kubernetes-native multi-tenant isolation framework for Azure Kubernetes Service (AKS) deployments. This platform enforces namespace isolation, RBAC, resource quotas, limit ranges, and zero-trust network policies using a reusable Helm chart and push-based deployments via Azure DevOps.

## Table of Contents

- [Overview](#overview)
- [Architecture](#architecture)
- [Core Concepts](#core-concepts)
- [Prerequisites](#prerequisites)
- [Installation](#installation)
- [Configuration Reference](#configuration-reference)
- [Deployment](#deployment)
- [Examples](#examples)
  - [Single Tenant: Soft Multitenancy](#example-1-single-tenant-soft-multitenancy)
  - [Single Tenant: Network Isolation](#example-2-single-tenant-network-isolation)
  - [Multiple Tenants: Isolated Namespaces](#example-3-multiple-tenants-isolated-namespaces)
  - [Multiple Tenants: Mixed Isolation Levels](#example-4-multiple-tenants-mixed-isolation-levels)
  - [Shared Namespace: Multiple Use Cases](#example-5-shared-namespace-multiple-use-cases)
- [Isolation Tiers](#isolation-tiers)
- [Network Policies](#network-policies)
- [Testing](#testing)
- [Troubleshooting](#troubleshooting)
- [Future Enhancements](#future-enhancements)

---

## Overview

The AKS Tenant Platform provides a declarative, GitOps-friendly approach to provisioning and managing multi-tenant Kubernetes clusters. Each tenant is defined via a values YAML file that specifies:

- **Tenant Identity**: Name, cost center, labels
- **Isolation Tier**: Determines RBAC, network policies, and compute boundaries
- **Compute Resources**: CPU/memory quotas and container limits
- **Access Control**: Entra ID group bindings for role-based access
- **Network Policies**: Inbound/outbound traffic rules via Cilium

The Helm chart (`charts/aks-tenant-baseline`) renders templates for:
- Namespace (with pod-security standards labels)
- ResourceQuota (compute limits)
- LimitRange (per-container defaults/maximums)
- RoleBindings (Entra ID group mapping)
- NetworkPolicies (zero-trust ingress/egress)

---

## Architecture

### Components

```
┌─────────────────────────────────────────┐
│     Azure DevOps Pipeline               │
│  (.ado/deploy-tenants.yml)              │
└────────────────┬────────────────────────┘
                 │
                 │ 1. Authenticate (UAMI)
                 │
                 ├─ 2. Collect tenant configs
                 │    from environments/prod/**/
                 │
                 ├─ 3. Preflight validation
                 │    (scripts/preflight-checks.sh)
                 │
                 └─ 4. Helm upgrade --install
                      for each tenant
                      │
                      └─ Renders Helm templates
                         (charts/aks-tenant-baseline)
                         │
                         ├─ namespace.yaml
                         ├─ rbac.yaml
                         ├─ quota.yaml
                         ├─ limitrange.yaml
                         └─ networkpolicy.yaml
                            │
                            └─ Creates k8s objects
                               in AKS cluster
```

### Folder Structure

```
aks-tenant-platform/
├── .ado/
│   └── deploy-tenants.yml              # Azure DevOps pipeline
├── charts/
│   └── aks-tenant-baseline/
│       ├── Chart.yaml
│       ├── values.yaml                 # Default values
│       └── templates/
│           ├── namespace.yaml
│           ├── rbac.yaml
│           ├── quota.yaml
│           ├── limitrange.yaml
│           ├── networkpolicy.yaml
│           └── serviceaccount.yaml     # Per-tenant service account
├── environments/
│   └── prod/
│       ├── usecase-a/
│       │   └── tenant-values.yaml
│       └── usecase-b/
│           └── tenant-values.yaml
├── infrastructure/                     # Azure IaC for per-tenant UMIs
│   ├── main.tf                         # Terraform: UMI provisioning
│   ├── tenants.tfvars.example          # Example tenant UMI config
│   ├── WORKLOAD_IDENTITY_CONFIG.md    # Values file reference
│   └── WORKLOAD_IDENTITY_SETUP.md     # Setup guide
├── scripts/
│   └── preflight-checks.sh             # Entra ID validation
├── tests/
│   ├── helm/
│   │   ├── namespace_test.yaml
│   │   ├── quota_test.yaml
│   │   ├── limitrange_test.yaml
│   │   ├── rbac_test.yaml
│   │   ├── networkpolicy_test.yaml
│   │   └── fixtures/
│   │       ├── full-tenant-values.yaml
│   │       ├── minimal-tenant-values.yaml
│   │       └── strict-network-values.yaml
│   └── scripts/
│       └── preflight_checks.bats       # Unit tests for preflight script
└── README.md                           # This file
```

---

## Core Concepts

### Tenant

A **tenant** is a logical grouping representing an application, team, or organizational unit that needs isolated Kubernetes resources. Each tenant:
- Maps to one Helm release
- Creates one Kubernetes namespace
- Has its own RBAC bindings, quotas, and network policies

### Isolation Tier

Determines the level of isolation enforced for a tenant:

| Tier | Namespace | RBAC | Quotas | Network Policies | Use Case |
|------|-----------|------|--------|------------------|----------|
| `soft-multitenancy` | ✅ | ✅ | ✅ | ❌ | Development, shared infrastructure |
| `network-isolation` | ✅ | ✅ | ✅ | ✅ | Production, compliance-required |
| `dedicated-nodepool` | ✅ | ✅ | ✅ | ✅ | Sensitive workloads, billing isolation |

### Cost Center

A required billing tag (e.g., `FIN-001`, `ENG-002`) used for cost allocation. This becomes part of namespace labels.

### Entra ID Groups

Tenants can bind Azure Entra ID (formerly Azure AD) security groups to Kubernetes RBAC roles:
- **Admin Group**: Mapped to the `admin` ClusterRole
- **Read Group**: Mapped to the `view` ClusterRole

---

## Prerequisites

### Cluster Requirements

- AKS cluster (v1.27+)
- Cilium CNI plugin (for NetworkPolicy enforcement)
- Pod Security Standards (PSS) enabled
- User-Assigned Managed Identity (UAMI) with:
  - `Kubernetes Service Account Operator` on the cluster
  - `Directory Readers` role in Entra ID (for group validation)

### Local Development

- `kubectl` configured to access your AKS cluster
- `helm` v3.12+
- `yq` v4.0+ (for YAML querying)
- `az` CLI with authenticated context
- `bats` (optional, for running test suite)

---

## Installation

### 1. Clone the Repository

```bash
git clone https://github.com/your-org/aks-tenant-platform.git
cd aks-tenant-platform
```

### 2. Validate Helm Chart

```bash
helm lint charts/aks-tenant-baseline/
```

### 3. Dry Run (Optional)

```bash
helm template test-tenant charts/aks-tenant-baseline/ \
  --values environments/prod/demo-tenant-values.yaml \
  --namespace test-tenant \
  --output-dir /tmp/test-output/
```

### 4. Set Up Entra ID Groups

Before deploying tenants with RBAC, create security groups in your Entra ID tenant and obtain their Object IDs:

```bash
# Create admin group
az ad group create --display-name "aks-finance-admin" --mail-nickname "aksfin-admin"

# Create read-only group
az ad group create --display-name "aks-finance-read" --mail-nickname "aksfin-read"

# Get group Object IDs
az ad group list --display-name "aks-finance-admin" --query "[0].id" -o tsv
az ad group list --display-name "aks-finance-read" --query "[0].id" -o tsv
```

---

## Configuration Reference

### Top-Level Schema

```yaml
# Tenant identity
tenant:
  name: ""                    # Required: DNS-safe identifier (e.g. "finance-api-prod")
  costCenter: ""              # Required: billing code (e.g. "FIN-001")
  labels: {}                  # Optional: extra metadata labels

# Isolation level
isolation:
  level: "soft-multitenancy"  # Options: soft-multitenancy | network-isolation | dedicated-nodepool

# Compute resources
compute:
  quota:
    requests:
      cpu: ""                 # e.g. "4", "4000m"
      memory: ""              # e.g. "8Gi", "8000Mi"
    limits:
      cpu: ""
      memory: ""
  defaultLimits:
    default:
      cpu: ""                 # Applied to container.resources.limits if omitted
      memory: ""
    defaultRequest:
      cpu: ""                 # Applied to container.resources.requests if omitted
      memory: ""
    max:
      cpu: ""                 # Hard ceiling per container
      memory: ""

# RBAC and access control
security:
  entraAdminGroupId: ""       # Optional: UUID of Entra ID admin group
  entraReadGroupId: ""        # Optional: UUID of Entra ID read-only group

# Service account (future template expansion)
serviceAccount:
  enabled: false
  name: ""
  automountServiceAccountToken: false
  annotations: {}

# Namespace configuration (future template expansion)
namespace:
  labels: {}
  annotations: {}

# Network policies
network:
  strictIsolation: false      # Enable default-deny + allowlist policies
  allowedIngressNamespaces: []# List of namespaces allowed to send ingress traffic

# RBAC configuration
rbac:
  enableAdminBinding: true
  enableReadBinding: true
  adminRole: "admin"
  readRole: "view"
```

---

## Deployment

### Local/Manual Deployment

Deploy a single tenant using Helm directly:

```bash
helm upgrade --install finance-api-prod \
  charts/aks-tenant-baseline/ \
  --namespace finance-api-prod \
  --create-namespace \
  --values environments/prod/demo-tenant-values.yaml \
  --wait \
  --atomic \
  --timeout 5m0s
```

### Azure DevOps Pipeline Deployment

The platform includes an automated push-based deployment pipeline (`.ado/deploy-tenants.yml`):

1. **Trigger**: On commit to `main` branch or nightly schedule
2. **Auth**: Logs in using UAMI (`az login --identity --client-id ...`)
3. **Discovery**: Recursively finds all `*-values.yaml` files under `environments/prod/`
4. **Preflight**: Validates each tenant's Entra ID groups via `scripts/preflight-checks.sh`
5. **Deploy**: Runs `helm upgrade --install` for each tenant

#### Running the Pipeline

```bash
# Push changes to main branch
git add environments/prod/my-usecase-values.yaml
git commit -m "Add new tenant: my-usecase"
git push origin main

# Pipeline triggers automatically and deploys all tenants
```

---

## Examples

### Example 1: Single Tenant, Soft Multitenancy

**Use Case**: Development team sharing a cluster, minimal isolation

**File**: `environments/prod/dev-team-values.yaml`

```yaml
tenant:
  name: dev-team-apps
  costCenter: "ENG-001"
  labels:
    environment: dev
    team: engineering

isolation:
  level: soft-multitenancy

compute:
  quota:
    requests:
      cpu: "4"
      memory: "8Gi"
    limits:
      cpu: "8"
      memory: "16Gi"
  defaultLimits:
    default:
      cpu: "250m"
      memory: "256Mi"
    defaultRequest:
      cpu: "50m"
      memory: "64Mi"
    max:
      cpu: "1"
      memory: "2Gi"

security:
  entraAdminGroupId: ""
  entraReadGroupId: ""

namespace:
  labels:
    tier: dev
  annotations: {}

network:
  strictIsolation: false
  allowedIngressNamespaces: []

rbac:
  enableAdminBinding: false
  enableReadBinding: false
```

**Result**: Namespace `dev-team-apps` with quotas and default limits; no network isolation or RBAC bindings.

---

### Example 2: Single Tenant, Network Isolation

**Use Case**: Production finance API with strict isolation

**File**: `environments/prod/finance-api/tenant-values.yaml`

```yaml
tenant:
  name: finance-api-prod
  costCenter: "FIN-001"
  labels:
    environment: prod
    team: finance
    compliance: pci-dss

isolation:
  level: network-isolation

compute:
  quota:
    requests:
      cpu: "8"
      memory: "16Gi"
    limits:
      cpu: "16"
      memory: "32Gi"
  defaultLimits:
    default:
      cpu: "1"
      memory: "1Gi"
    defaultRequest:
      cpu: "250m"
      memory: "256Mi"
    max:
      cpu: "4"
      memory: "8Gi"

security:
  entraAdminGroupId: "a1b2c3d4-e5f6-7890-abcd-ef1234567890"
  entraReadGroupId: "b2c3d4e5-f6a7-8901-bcde-f12345678901"

namespace:
  labels:
    tier: prod
    compliance: pci-dss
  annotations:
    description: "Finance API production workloads"

network:
  strictIsolation: true
  allowedIngressNamespaces:
    - ingress-nginx
    - monitoring
    - logging

rbac:
  enableAdminBinding: true
  enableReadBinding: true
  adminRole: admin
  readRole: view
```

**Result**: 
- Namespace `finance-api-prod` with strict quotas
- Default-deny network policies (all ingress/egress blocked)
- Egress allowed to kube-system (DNS)
- Intra-namespace pod traffic allowed
- Ingress allowed from `ingress-nginx`, `monitoring`, `logging` namespaces
- RBAC roles bound to Entra ID groups

---

### Example 3: Multiple Tenants, Isolated Namespaces

**Use Case**: Multiple teams, each in their own namespace, different isolation levels

**File**: `environments/prod/team-alpha/api-values.yaml`

```yaml
tenant:
  name: team-alpha-api
  costCenter: "ALPHA-001"
  labels:
    team: alpha
    service: api

isolation:
  level: network-isolation

compute:
  quota:
    requests:
      cpu: "4"
      memory: "8Gi"
    limits:
      cpu: "8"
      memory: "16Gi"
  defaultLimits:
    default:
      cpu: "500m"
      memory: "512Mi"
    defaultRequest:
      cpu: "100m"
      memory: "128Mi"
    max:
      cpu: "2"
      memory: "4Gi"

security:
  entraAdminGroupId: "11111111-2222-3333-4444-555555555555"
  entraReadGroupId: "22222222-3333-4444-5555-666666666666"

network:
  strictIsolation: true
  allowedIngressNamespaces:
    - ingress-nginx

rbac:
  enableAdminBinding: true
  enableReadBinding: true
```

**File**: `environments/prod/team-beta/worker-values.yaml`

```yaml
tenant:
  name: team-beta-worker
  costCenter: "BETA-001"
  labels:
    team: beta
    service: worker

isolation:
  level: soft-multitenancy

compute:
  quota:
    requests:
      cpu: "2"
      memory: "4Gi"
    limits:
      cpu: "4"
      memory: "8Gi"
  defaultLimits:
    default:
      cpu: "250m"
      memory: "256Mi"
    defaultRequest:
      cpu: "50m"
      memory: "64Mi"
    max:
      cpu: "1"
      memory: "2Gi"

security:
  entraAdminGroupId: ""
  entraReadGroupId: ""

network:
  strictIsolation: false
  allowedIngressNamespaces: []

rbac:
  enableAdminBinding: false
  enableReadBinding: false
```

**Deployment Result**:
- Two separate Helm releases: `team-alpha-api` and `team-beta-worker`
- Two namespaces: `team-alpha-api` (strict) and `team-beta-worker` (soft)
- Each enforces its own quotas, limits, and policies independently

---

### Example 4: Multiple Tenants, Mixed Isolation Levels

**Use Case**: Organization with varying compliance requirements

**File**: `environments/prod/sandbox/tenant-values.yaml`

```yaml
# Low-friction development environment
tenant:
  name: sandbox
  costCenter: "DEV-SANDBOX"

isolation:
  level: soft-multitenancy

compute:
  quota:
    requests:
      cpu: "2"
      memory: "4Gi"
    limits:
      cpu: "4"
      memory: "8Gi"
  defaultLimits:
    default:
      cpu: "200m"
      memory: "256Mi"
    defaultRequest:
      cpu: "50m"
      memory: "64Mi"
    max:
      cpu: "1"
      memory: "2Gi"

security:
  entraAdminGroupId: ""
  entraReadGroupId: ""

network:
  strictIsolation: false
  allowedIngressNamespaces: []

rbac:
  enableAdminBinding: false
  enableReadBinding: false
```

**File**: `environments/prod/staging/tenant-values.yaml`

```yaml
# Pre-production with moderate isolation
tenant:
  name: staging
  costCenter: "STAGE-001"

isolation:
  level: network-isolation

compute:
  quota:
    requests:
      cpu: "6"
      memory: "12Gi"
    limits:
      cpu: "12"
      memory: "24Gi"
  defaultLimits:
    default:
      cpu: "500m"
      memory: "512Mi"
    defaultRequest:
      cpu: "100m"
      memory: "128Mi"
    max:
      cpu: "2"
      memory: "4Gi"

security:
  entraAdminGroupId: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
  entraReadGroupId: "bbbbbbbb-cccc-dddd-eeee-ffffffffffff"

network:
  strictIsolation: true
  allowedIngressNamespaces:
    - ingress-nginx
    - monitoring

rbac:
  enableAdminBinding: true
  enableReadBinding: true
```

**File**: `environments/prod/production/tenant-values.yaml`

```yaml
# Production with strict isolation and maximum resources
tenant:
  name: production
  costCenter: "PROD-001"

isolation:
  level: network-isolation

compute:
  quota:
    requests:
      cpu: "16"
      memory: "32Gi"
    limits:
      cpu: "32"
      memory: "64Gi"
  defaultLimits:
    default:
      cpu: "1"
      memory: "1Gi"
    defaultRequest:
      cpu: "250m"
      memory: "256Mi"
    max:
      cpu: "4"
      memory: "8Gi"

security:
  entraAdminGroupId: "cccccccc-dddd-eeee-ffff-000000000000"
  entraReadGroupId: "dddddddd-eeee-ffff-0000-111111111111"

network:
  strictIsolation: true
  allowedIngressNamespaces:
    - ingress-nginx
    - monitoring
    - logging
    - observability

rbac:
  enableAdminBinding: true
  enableReadBinding: true
```

**Deployment Result**:
- Three namespaces with progressively stricter isolation
- Sandbox: minimal controls, fast iteration
- Staging: moderate controls, pre-prod validation
- Production: maximum controls, compliance enforcement

---

### Example 5: Shared Namespace, Multiple Use Cases

**Use Case**: Multiple applications within a single namespace (requires chart modification)

> **Note**: The current chart creates a namespace per Helm release. To support shared namespaces, you would need to:
> 1. Modify the chart to accept an explicit `namespace` parameter
> 2. Skip namespace creation if it already exists
> 3. Create resource bindings (quotas, network policies) for each "use case" within the namespace

**Proposed Directory Structure** (future enhancement):

```
environments/prod/shared-namespace/
├── use-case-1.yaml
├── use-case-2.yaml
└── use-case-3.yaml
```

**Workaround (Current)**: Deploy multiple small releases within the same namespace using separate values files with unique release names.

---

## Isolation Tiers

### Soft Multitenancy

**Isolation Level**: Low  
**Typical Use**: Development, CI/CD runners, shared services

**Applied Controls**:
- ✅ Namespace isolation (Kubernetes API boundary)
- ✅ Resource quotas (CPU/memory limits)
- ✅ Container limit ranges (per-container ceilings)
- ✅ Pod Security Standards (restricted profile)
- ❌ No network policies (pods can communicate across namespaces)
- ❌ No RBAC isolation (optional binding)

**Example**:

```yaml
isolation:
  level: soft-multitenancy
network:
  strictIsolation: false
rbac:
  enableAdminBinding: false
```

### Network Isolation

**Isolation Level**: Medium-High  
**Typical Use**: Production, compliance-required workloads

**Applied Controls**:
- ✅ All soft-multitenancy controls
- ✅ Default-deny network policies (all ingress/egress blocked)
- ✅ Allowlist-based ingress policies (only specified namespaces/pods)
- ✅ DNS egress (to kube-system)
- ✅ Intra-namespace pod communication
- ✅ RBAC bindings to Entra ID groups

**Example**:

```yaml
isolation:
  level: network-isolation
network:
  strictIsolation: true
  allowedIngressNamespaces:
    - ingress-nginx
    - monitoring
rbac:
  enableAdminBinding: true
  enableReadBinding: true
```

### Dedicated Nodepool

**Isolation Level**: High  
**Typical Use**: High-security workloads, billing isolation, sensitive data

**Applied Controls**:
- ✅ All network-isolation controls
- ✅ Node affinity (pods only scheduled on dedicated nodes)
- ✅ Node taints/tolerations (prevents other tenants)
- ✅ Separate cost tracking per nodepool

> **Note**: Dedicated nodepool support is planned for a future template expansion.

---

## Network Policies

### Default Policy: Default-Deny-All

When `network.strictIsolation: true`, the first policy blocks all ingress and egress:

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: default-deny-all
  namespace: {{ release-namespace }}
spec:
  podSelector: {}
  policyTypes:
    - Ingress
    - Egress
```

### DNS Egress Policy

Allows all pods to reach CoreDNS in `kube-system` (TCP/UDP port 53):

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: allow-dns-egress
  namespace: {{ release-namespace }}
spec:
  podSelector: {}
  policyTypes:
    - Egress
  egress:
    - ports:
        - port: 53
          protocol: UDP
        - port: 53
          protocol: TCP
      to:
        - namespaceSelector:
            matchLabels:
              kubernetes.io/metadata.name: kube-system
```

### Intra-Namespace Ingress Policy

Allows any pod to receive traffic from other pods in the same namespace:

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: allow-same-namespace-ingress
  namespace: {{ release-namespace }}
spec:
  podSelector: {}
  policyTypes:
    - Ingress
  ingress:
    - from:
        - podSelector: {}
```

### Allowed Namespaces Ingress Policy

For each namespace in `network.allowedIngressNamespaces`, a policy allows ingress from that namespace:

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: allow-ingress-from-ingress-nginx
  namespace: {{ release-namespace }}
spec:
  podSelector: {}
  policyTypes:
    - Ingress
  ingress:
    - from:
        - namespaceSelector:
            matchLabels:
              kubernetes.io/metadata.name: ingress-nginx
```

### Example: Ingress Controller Traffic

To allow external traffic via Ingress, whitelist the ingress controller namespace:

```yaml
network:
  strictIsolation: true
  allowedIngressNamespaces:
    - ingress-nginx  # Traffic from ingress-nginx pods is allowed
```

---

## Testing

### Helm Chart Tests

Run Helm unit tests using the `helm-unittest` plugin:

```bash
# Install plugin
helm plugin install https://github.com/helm-unittest/helm-unittest

# Run tests for all templates
helm unittest charts/aks-tenant-baseline/ -t tests/helm/*_test.yaml

# Run specific template tests
helm unittest charts/aks-tenant-baseline/ -t tests/helm/namespace_test.yaml
```

### Preflight Script Tests

Run BATS tests for the preflight validation script:

```bash
# Install bats-core
brew install bats-core   # macOS
apt-get install bats     # Ubuntu/Debian

# Run tests
bats tests/scripts/preflight_checks.bats
```

### Integration Test: Dry Run

Render templates without applying to cluster:

```bash
helm template my-tenant \
  charts/aks-tenant-baseline/ \
  --namespace my-tenant \
  --values environments/prod/my-tenant-values.yaml \
  --output-dir /tmp/my-tenant-templates/

# Inspect rendered manifests
cat /tmp/my-tenant-templates/aks-tenant-baseline/namespace.yaml
cat /tmp/my-tenant-templates/aks-tenant-baseline/rbac.yaml
```

### Integration Test: Deploy to Staging

```bash
helm upgrade --install staging-test \
  charts/aks-tenant-baseline/ \
  --namespace staging-test \
  --create-namespace \
  --values environments/prod/staging/tenant-values.yaml \
  --wait \
  --timeout 5m0s

# Verify objects created
kubectl get ns staging-test
kubectl get quota -n staging-test
kubectl get networkpolicies -n staging-test
kubectl get rolebindings -n staging-test
```

---

## Troubleshooting

### Preflight Validation Fails

**Error**: `Admin group ID was not found in Azure Entra ID.`

**Solution**:
1. Verify the Entra ID group Object ID is correct:
   ```bash
   az ad group show --id "your-group-id" --output json | jq .id
   ```
2. Ensure the UAMI has `Directory Readers` role:
   ```bash
   az role assignment list --assignee "uami-principal-id"
   ```
3. Update the group ID in your values file

---

### NetworkPolicy Not Enforcing

**Symptom**: Traffic flows between namespaces despite `strictIsolation: true`

**Possible Causes**:
1. Cilium CNI not installed or misconfigured
2. NetworkPolicy enforcement disabled in kube-apiserver

**Solution**:
```bash
# Verify Cilium is running
kubectl get pods -n kube-system -l k8s-app=cilium

# Check NetworkPolicy admission webhook
kubectl get validatingwebhookconfigurations | grep cilium

# Test policy with netcat
kubectl run -it --rm debug --image=nicolaka/netshoot --restart=Never -- \
  nc -zv my-target-pod 8080
```

---

### RBAC Binding Not Active

**Symptom**: Entra ID group members cannot access the namespace

**Possible Causes**:
1. Entra ID group not propagated (sync delay)
2. RBAC binding applied to wrong namespace
3. Wrong group Object ID in values

**Solution**:
```bash
# Verify RoleBinding exists
kubectl get rolebindings -n my-namespace

# Describe the binding
kubectl describe rolebinding my-namespace-admin-binding -n my-namespace

# Test permissions
kubectl auth can-i get pods -n my-namespace --as=<user-email>

# Check Entra ID group membership
az ad group member list --group "group-name"
```

---

### Helm Template Rendering Errors

**Error**: `values.tenant.name is required`

**Solution**: Ensure all required fields are present in your values file:

```yaml
tenant:
  name: my-tenant        # Required
  costCenter: "COST-001" # Required
```

---

### Quota/LimitRange Not Applied

**Symptom**: Pods deploy without enforcing quota limits

**Possible Causes**:
1. ResourceQuota or LimitRange objects not created
2. Incorrect resource field names in pod spec

**Solution**:
```bash
# Verify quota exists
kubectl get resourcequota -n my-namespace
kubectl describe resourcequota -n my-namespace

# Check current usage
kubectl top nodes
kubectl top pods -n my-namespace

# Inspect pod resource spec
kubectl get pod my-pod -n my-namespace -o json | jq '.spec.containers[].resources'
```

---

## Future Enhancements

### Planned Features

1. **Service Account Templates** ✅ (Now Available)
   - Auto-create service accounts per tenant
   - Configure Azure Workload Identity federation
   - Support workload identity binding to UAMI
   - Terraform infrastructure-as-code for per-tenant identities

2. **Pod Disruption Budgets (PDB)**
   - Ensure minimum availability during cluster updates
   - Configurable per tenant

3. **Network Egress Control**
   - Egress to external APIs / databases
   - FQDN-based routing policies
   - Private Link integration

4. **Observability**
   - Default metrics collection labels
   - Prometheus scrape job templates
   - Log aggregation namespace filters

5. **Database-Backed Configuration**
   - Migrate from filesystem YAML to database
   - API-driven tenant provisioning
   - Audit trail for configuration changes

6. **Multi-Cluster Support**
   - Tenant placement across clusters
   - Cross-cluster network policies
   - Disaster recovery / failover

7. **Dedicated Nodepool Support**
   - Node affinity templates
   - Taint/toleration configuration
   - Cost allocation per nodepool

---

## Contributing

1. Create a feature branch: `git checkout -b feature/my-feature`
2. Make changes and test: `bats tests/scripts/*.bats && helm unittest ...`
3. Commit with clear messages
4. Push and create a pull request

---

## License

MIT License

---

## Support

For issues, questions, or feature requests, contact the Platform Engineering team or open an issue in the repository.
