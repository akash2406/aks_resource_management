# AKS Tenant Platform - Configuration Reference Guide

This guide provides detailed explanations for every configuration option in the tenant values file.

---

## Tenant Identity

### `tenant.name` (Required)

**Type**: `string`  
**Pattern**: DNS-safe (lowercase, hyphens, no underscores)  
**Examples**: `finance-api-prod`, `team-alpha`, `data-pipeline`

Unique identifier for the tenant. Used as:
- Kubernetes namespace name
- Helm release name
- Label value across all resources

```yaml
tenant:
  name: my-application
```

### `tenant.costCenter` (Required)

**Type**: `string`  
**Pattern**: Your org's cost allocation code  
**Examples**: `FIN-001`, `ENG-002`, `PROD-SANDBOX`

Billing tag for chargeback and cost analysis. Becomes a namespace label:

```yaml
metadata:
  labels:
    tenant.platform/cost-center: "FIN-001"
```

### `tenant.labels` (Optional)

**Type**: `object` (key-value pairs)  
**Default**: `{}`

Extra metadata labels propagated to the namespace:

```yaml
tenant:
  labels:
    environment: prod
    team: finance
    data-classification: confidential
    compliance: pci-dss
```

Results in namespace labels:
```yaml
metadata:
  labels:
    environment: prod
    team: finance
    data-classification: confidential
    compliance: pci-dss
```

---

## Isolation Configuration

### `isolation.level` (Required)

**Type**: `string` (enum)  
**Options**:
- `soft-multitenancy`
- `network-isolation`
- `dedicated-nodepool`

**Default**: `soft-multitenancy`

Determines the security boundary and controls applied:

```yaml
isolation:
  level: network-isolation
```

| Level | Namespace | Quotas | Network Policies | RBAC | Use Case |
|-------|-----------|--------|------------------|------|----------|
| `soft-multitenancy` | ✅ | ✅ | ❌ | Optional | Dev, shared |
| `network-isolation` | ✅ | ✅ | ✅ | ✅ | Prod, compliance |
| `dedicated-nodepool` | ✅ | ✅ | ✅ | ✅ | High-security, billing |

---

## Compute Resources

### `compute.quota.requests` (Required)

**Type**: `object`  
**Fields**: `cpu`, `memory`

Minimum resources guaranteed to the tenant namespace:

```yaml
compute:
  quota:
    requests:
      cpu: "4"         # 4 cores
      memory: "8Gi"    # 8 gigabytes
```

Kubernetes will not schedule pods if cluster lacks these resources.

**Valid CPU formats**: `"100m"`, `"1"`, `"1000m"` (all equal 1 core)  
**Valid memory formats**: `"128Mi"`, `"1Gi"`, `"1000M"`

### `compute.quota.limits` (Required)

**Type**: `object`  
**Fields**: `cpu`, `memory`

Maximum resources the tenant can consume:

```yaml
compute:
  quota:
    limits:
      cpu: "8"        # Hard ceiling
      memory: "16Gi"
```

Pods exceeding these cannot be created in the namespace. Must be >= `quota.requests`.

### `compute.defaultLimits.default` (Required)

**Type**: `object`  
**Fields**: `cpu`, `memory`

Applied to `container.resources.limits` if omitted in pod spec:

```yaml
compute:
  defaultLimits:
    default:
      cpu: "500m"
      memory: "512Mi"
```

If a pod doesn't specify limits, these defaults are injected.

### `compute.defaultLimits.defaultRequest` (Required)

**Type**: `object`  
**Fields**: `cpu`, `memory`

Applied to `container.resources.requests` if omitted in pod spec:

```yaml
compute:
  defaultLimits:
    defaultRequest:
      cpu: "100m"
      memory: "128Mi"
```

Scheduler uses these for bin-packing if pod doesn't specify requests.

### `compute.defaultLimits.max` (Required)

**Type**: `object`  
**Fields**: `cpu`, `memory`

Hard ceiling per container. Pods with higher limits are rejected:

```yaml
compute:
  defaultLimits:
    max:
      cpu: "2"        # No single container can exceed 2 cores
      memory: "4Gi"
```

**Relationship**:
- `min (per container)`: not directly set, but implicit from `defaultRequest`
- `max (per container)`: set here
- `total (namespace)`: sum of all pod limits, capped by `quota.limits`

---

## Security & Access Control

### `security.entraAdminGroupId` (Optional)

**Type**: `string`  
**Format**: UUID (Entra ID Object ID)  
**Default**: `""`

Entra ID (Azure AD) security group mapped to Kubernetes `admin` role:

```yaml
security:
  entraAdminGroupId: "a1b2c3d4-e5f6-7890-abcd-ef1234567890"
```

Members of this group can:
- View, create, edit, delete all resources in the namespace
- Modify RBAC bindings
- Delete the namespace (if cluster role allows)

If empty, no admin binding is created.

**To find your group's Object ID**:
```bash
az ad group show --group "my-admin-group" --query id -o tsv
```

### `security.entraReadGroupId` (Optional)

**Type**: `string`  
**Format**: UUID (Entra ID Object ID)  
**Default**: `""`

Entra ID security group mapped to Kubernetes `view` role:

```yaml
security:
  entraReadGroupId: "b2c3d4e5-f6a7-8901-bcde-f12345678901"
```

Members can:
- View (get, list) all resources
- Cannot modify or delete anything

If empty, no view binding is created.

---

## Service Account Configuration

### `serviceAccount.enabled` (Optional)

**Type**: `boolean`  
**Default**: `false`

Whether to create a service account for the tenant:

```yaml
serviceAccount:
  enabled: true
```

> **Note**: Currently, the chart does not include a service account template. This field is reserved for future use.

### `serviceAccount.name` (Optional)

**Type**: `string`  
**Default**: `""`

Name of the service account:

```yaml
serviceAccount:
  name: my-app-sa
```

### `serviceAccount.automountServiceAccountToken` (Optional)

**Type**: `boolean`  
**Default**: `false`

Whether to automatically mount the service account token into pod containers:

```yaml
serviceAccount:
  automountServiceAccountToken: false  # Recommended: explicit opt-in
```

### `serviceAccount.annotations` (Optional)

**Type**: `object`  
**Default**: `{}`

Extra annotations for the service account (e.g., workload identity binding):

```yaml
serviceAccount:
  annotations:
    azure.workload.identity/client-id: "00000000-0000-0000-0000-000000000000"
```

---

## Namespace Configuration

### `namespace.labels` (Optional)

**Type**: `object`  
**Default**: `{}`

Extra labels applied to the namespace resource:

```yaml
namespace:
  labels:
    tier: prod
    managed-by: helm
    team: finance
```

Useful for:
- Identifying namespaces by environment
- Filtering by team or project
- Integration with other tools (monitoring, logging)

### `namespace.annotations` (Optional)

**Type**: `object`  
**Default**: `{}`

Extra annotations applied to the namespace (arbitrary metadata):

```yaml
namespace:
  annotations:
    description: "Finance API production workloads"
    owner: "platform-team"
    sla: "99.9%"
    slack-channel: "#finance-alerts"
    runbook: "https://wiki.company.com/finance-api-runbook"
```

---

## Network Policies

### `network.strictIsolation` (Optional)

**Type**: `boolean`  
**Default**: `false`

Enable default-deny network policies:

```yaml
network:
  strictIsolation: true
```

When `true`:
- ✅ All ingress is blocked by default
- ✅ All egress is blocked by default
- ✅ DNS egress to kube-system is allowed
- ✅ Intra-namespace pod traffic is allowed
- ✅ Traffic from `allowedIngressNamespaces` is allowed

When `false`:
- ❌ Network policies are not rendered
- ❌ All traffic allowed (Kubernetes default)

### `network.allowedIngressNamespaces` (Optional)

**Type**: `array` of strings  
**Default**: `[]`

List of namespaces whose pods can send ingress traffic to this tenant:

```yaml
network:
  allowedIngressNamespaces:
    - ingress-nginx   # External traffic routing
    - monitoring      # Prometheus scraping metrics
    - logging         # Log collectors
    - observability   # Additional monitoring
```

Each entry generates a NetworkPolicy:

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: allow-ingress-from-ingress-nginx
spec:
  podSelector: {}
  ingress:
    - from:
        - namespaceSelector:
            matchLabels:
              kubernetes.io/metadata.name: ingress-nginx
```

**Common namespaces**:
- `ingress-nginx`: Ingress controller (required for HTTP/HTTPS)
- `monitoring`: Prometheus (for metrics)
- `logging`: ELK/Loki (for logs)
- `observability`: Jaeger/Zipkin (for traces)
- Other tenant namespaces for microservice communication

---

## RBAC Configuration

### `rbac.enableAdminBinding` (Optional)

**Type**: `boolean`  
**Default**: `true`

Whether to create an admin RoleBinding (when `entraAdminGroupId` is set):

```yaml
rbac:
  enableAdminBinding: true
```

If `true` and `security.entraAdminGroupId` is provided, creates:
```yaml
kind: RoleBinding
metadata:
  name: {{ namespace }}-admin-binding
roleRef:
  kind: ClusterRole
  name: admin
subjects:
  - kind: Group
    name: {{ entraAdminGroupId }}
```

### `rbac.enableReadBinding` (Optional)

**Type**: `boolean`  
**Default**: `true`

Whether to create a read-only RoleBinding (when `entraReadGroupId` is set):

```yaml
rbac:
  enableReadBinding: true
```

If `true` and `security.entraReadGroupId` is provided, creates:
```yaml
kind: RoleBinding
metadata:
  name: {{ namespace }}-view-binding
roleRef:
  kind: ClusterRole
  name: view
subjects:
  - kind: Group
    name: {{ entraReadGroupId }}
```

### `rbac.adminRole` (Optional)

**Type**: `string`  
**Default**: `"admin"`

Name of the ClusterRole to bind to admin group:

```yaml
rbac:
  adminRole: admin  # Standard Kubernetes admin role
```

Can be set to custom roles (future expansion).

### `rbac.readRole` (Optional)

**Type**: `string`  
**Default**: `"view"`

Name of the ClusterRole to bind to read group:

```yaml
rbac:
  readRole: view  # Standard Kubernetes view role
```

Can be set to custom roles (future expansion).

---

## Complete Minimal Example

```yaml
tenant:
  name: minimal-app
  costCenter: "APP-001"

isolation:
  level: soft-multitenancy

compute:
  quota:
    requests:
      cpu: "1"
      memory: "2Gi"
    limits:
      cpu: "2"
      memory: "4Gi"
  defaultLimits:
    default:
      cpu: "100m"
      memory: "128Mi"
    defaultRequest:
      cpu: "50m"
      memory: "64Mi"
    max:
      cpu: "500m"
      memory: "512Mi"

security:
  entraAdminGroupId: ""
  entraReadGroupId: ""

namespace:
  labels: {}
  annotations: {}

network:
  strictIsolation: false
  allowedIngressNamespaces: []

rbac:
  enableAdminBinding: false
  enableReadBinding: false
```

---

## Complete Production Example

```yaml
tenant:
  name: production-critical
  costCenter: "PROD-001"
  labels:
    environment: production
    tier: critical
    data-classification: sensitive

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
  entraAdminGroupId: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
  entraReadGroupId: "bbbbbbbb-cccc-dddd-eeee-ffffffffffff"

serviceAccount:
  enabled: true
  name: prod-app-sa
  automountServiceAccountToken: false
  annotations:
    azure.workload.identity/client-id: "cccccccc-dddd-eeee-ffff-000000000000"

namespace:
  labels:
    tier: prod
    compliance: pci-dss
  annotations:
    description: "Production critical workload"
    owner: "platform-engineering"
    sla: "99.99%"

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
  adminRole: admin
  readRole: view
```

---

## Validation Rules

| Field | Required | Mutually Exclusive | Notes |
|-------|----------|-------------------|-------|
| `tenant.name` | ✅ | N/A | Must match DNS-1123 |
| `tenant.costCenter` | ✅ | N/A | Your org's code |
| `isolation.level` | ✅ | N/A | One of 3 values |
| `compute.quota.requests` | ✅ | N/A | Both cpu & memory |
| `compute.quota.limits` | ✅ | N/A | >= requests |
| `compute.defaultLimits` | ✅ | N/A | All 3 fields required |
| `security.entraAdminGroupId` | ❌ | N/A | Empty string OK |
| `security.entraReadGroupId` | ❌ | N/A | Empty string OK |
| `network.strictIsolation` | ✅ | N/A | Default false |
| `network.allowedIngressNamespaces` | ✅ | N/A | Default `[]` |

---

## Common Patterns

### Development Team (Permissive)
```yaml
isolation:
  level: soft-multitenancy
network:
  strictIsolation: false
rbac:
  enableAdminBinding: false
compute:
  quota:
    requests: { cpu: "2", memory: "4Gi" }
    limits: { cpu: "4", memory: "8Gi" }
```

### Production API (Strict)
```yaml
isolation:
  level: network-isolation
network:
  strictIsolation: true
  allowedIngressNamespaces: [ingress-nginx, monitoring]
rbac:
  enableAdminBinding: true
  enableReadBinding: true
compute:
  quota:
    requests: { cpu: "8", memory: "16Gi" }
    limits: { cpu: "16", memory: "32Gi" }
```

### Data Processing (Very Strict)
```yaml
isolation:
  level: network-isolation
network:
  strictIsolation: true
  allowedIngressNamespaces: [monitoring, logging, data-orchestrator]
rbac:
  enableAdminBinding: true
  enableReadBinding: false  # Read-only not needed
compute:
  quota:
    requests: { cpu: "16", memory: "32Gi" }
    limits: { cpu: "32", memory: "64Gi" }
```
