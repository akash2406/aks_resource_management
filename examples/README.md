# Documentation Index

This directory contains comprehensive documentation for the AKS Tenant Platform framework.

## Documents

### 1. **README.md** (Root)
Complete platform overview including:
- Architecture and components
- Core concepts (tenants, isolation tiers, cost centers)
- Prerequisites and installation
- Configuration reference
- Multiple deployment examples
- Isolation tiers explanation
- Network policies detail
- Testing instructions
- Troubleshooting guide
- Future enhancements

**Start here** for general understanding of the platform.

---

### 2. **examples/DEPLOYMENT_PATTERNS.md**
Quick start guide and common deployment patterns:
- Step-by-step first deployment
- Progressive environment promotion (dev → staging → prod)
- Multi-team shared cluster setup
- Service-oriented architecture patterns
- Migration guide from manual kubectl to GitOps
- Troubleshooting common scenarios
- Best practices

**Use this** when deploying real tenants or learning deployment patterns.

---

### 3. **examples/CONFIGURATION_REFERENCE.md**
Detailed configuration option documentation:
- Every field explained with type, default, valid values
- Examples for each configuration option
- Validation rules and constraints
- Complete minimal example
- Complete production example
- Common configuration patterns

**Reference this** when customizing values files.

---

### 4. **examples/example-1-soft-multitenancy.yaml**
Single tenant deployment example:
- Development team environment
- Soft multitenancy isolation (no network policies)
- Shows minimal but complete values file

**Use as template** for development/low-isolation tenants.

---

### 5. **examples/example-2-network-isolation.yaml**
Single tenant deployment example:
- Production finance API
- Network isolation (strict policies + RBAC)
- Includes service account and namespace metadata

**Use as template** for production/high-isolation tenants.

---

### 6. **examples/example-3-multiple-tenants.yaml**
Multiple tenant deployment example:
- Team Alpha (strict network isolation)
- Team Beta (soft multitenancy)
- Shows how multiple teams share cluster
- Includes deployment commands and verification steps

**Use as template** for multi-team setups.

---

### 7. **examples/example-4-mixed-isolation.yaml**
Multiple tenants with mixed isolation levels:
- Sandbox (development, permissive)
- Staging (pre-production, moderate isolation)
- Production (critical, strict isolation)
- Progressive isolation from dev to prod
- Includes verification and comparison commands

**Use as template** for environment promotion pipelines.

---

### 8. **examples/network-policy-examples.yaml**
Network policy deep dive and scenarios:
- Scenario 1: Strict isolation with allowed namespaces
- Scenario 2: Permissive network (default Kubernetes behavior)
- Scenario 3: Cross-namespace service communication
- Scenario 4: Microservices with internal communication
- Scenario 5: Multiple trusted namespaces
- Troubleshooting network policies

**Use as reference** when designing network policies.

---

## Quick Navigation

### I want to...

**Understand the platform**
→ Read [README.md](../README.md) sections on Overview, Architecture, Core Concepts

**Deploy my first tenant**
→ Follow [DEPLOYMENT_PATTERNS.md](./DEPLOYMENT_PATTERNS.md#quick-start--deploy-your-first-tenant)

**Set up multiple environments**
→ See [example-4-mixed-isolation.yaml](./example-4-mixed-isolation.yaml)

**Configure RBAC and Entra ID**
→ Check [CONFIGURATION_REFERENCE.md](./CONFIGURATION_REFERENCE.md#security--access-control) Security section

**Design network policies**
→ Review [network-policy-examples.yaml](./network-policy-examples.yaml)

**Learn isolation levels**
→ Read [README.md](../README.md#isolation-tiers) Isolation Tiers section

**Troubleshoot a deployment**
→ See [README.md](../README.md#troubleshooting) Troubleshooting section and [DEPLOYMENT_PATTERNS.md](./DEPLOYMENT_PATTERNS.md#troubleshooting-common-scenarios)

**Migrate from manual kubectl**
→ See [DEPLOYMENT_PATTERNS.md](./DEPLOYMENT_PATTERNS.md#migration-from-manual-kubectl-to-platform)

**Set up multi-team cluster**
→ See [DEPLOYMENT_PATTERNS.md](./DEPLOYMENT_PATTERNS.md#pattern-2-multi-team-shared-cluster)

**Reference all config options**
→ Use [CONFIGURATION_REFERENCE.md](./CONFIGURATION_REFERENCE.md)

---

## File Structure

```
aks-tenant-platform/
├── README.md                              # Main documentation (START HERE)
├── examples/
│   ├── DEPLOYMENT_PATTERNS.md             # Patterns & quick start
│   ├── CONFIGURATION_REFERENCE.md         # Field-by-field config guide
│   ├── example-1-soft-multitenancy.yaml   # Template: dev tenant
│   ├── example-2-network-isolation.yaml   # Template: prod tenant
│   ├── example-3-multiple-tenants.yaml    # Template: multi-team
│   ├── example-4-mixed-isolation.yaml     # Template: env promotion
│   ├── network-policy-examples.yaml       # Network policy scenarios
│   └── README.md                          # This file
├── charts/aks-tenant-baseline/
│   ├── Chart.yaml
│   ├── values.yaml                        # Chart defaults
│   └── templates/
│       ├── namespace.yaml
│       ├── rbac.yaml
│       ├── quota.yaml
│       ├── limitrange.yaml
│       └── networkpolicy.yaml
├── environments/prod/
│   ├── demo-tenant-values.yaml            # Example prod tenant
│   └── [your-tenants]/
└── scripts/
    └── preflight-checks.sh                # Entra ID validation
```

---

## Key Concepts to Understand

1. **Tenant**: Logical grouping of resources for one team/app (maps to 1 Helm release → 1 namespace)

2. **Isolation Level**: Controls what security boundaries are enforced
   - `soft-multitenancy`: Basic isolation
   - `network-isolation`: Strict with policies
   - `dedicated-nodepool`: Maximum isolation (future)

3. **Cost Center**: Billing tag for chargeback

4. **Entra ID Group**: Azure AD security groups mapped to Kubernetes RBAC roles

5. **Network Policy**: Default-deny with allowlist for cross-namespace traffic

6. **Resource Quota**: Namespace-level CPU/memory ceiling

7. **Limit Range**: Per-container CPU/memory defaults and ceiling

---

## Common Tasks & Commands

### Validate configuration
```bash
helm template my-tenant charts/aks-tenant-baseline/ \
  --values environments/prod/my-tenant-values.yaml
```

### Run preflight checks
```bash
scripts/preflight-checks.sh environments/prod/my-tenant-values.yaml
```

### Deploy a tenant
```bash
helm upgrade --install my-tenant \
  charts/aks-tenant-baseline/ \
  --namespace my-tenant \
  --create-namespace \
  --values environments/prod/my-tenant-values.yaml \
  --wait
```

### List all tenants
```bash
kubectl get namespaces -L tenant.platform/isolation-level
```

### Check tenant quotas
```bash
kubectl describe resourcequota -n my-tenant my-tenant-compute-quota
```

### Test network policies
```bash
kubectl exec -it pod-a -n my-tenant -- nc -zv pod-b 8080
```

---

## Support & Contributions

- For questions: Contact Platform Engineering team
- For issues: Open GitHub issue
- For contributions: See README.md Contributing section
- For examples: Add new example file in `examples/` directory
