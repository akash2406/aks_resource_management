# Quick Start & Common Deployment Patterns

## Quick Start: Deploy Your First Tenant

### Step 1: Create a Values File

```bash
mkdir -p environments/prod/my-app
cat > environments/prod/my-app/tenant-values.yaml << 'EOF'
tenant:
  name: my-app
  costCenter: "APP-001"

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
  entraAdminGroupId: "your-admin-group-id"
  entraReadGroupId: "your-read-group-id"

network:
  strictIsolation: true
  allowedIngressNamespaces:
    - ingress-nginx
    - monitoring

rbac:
  enableAdminBinding: true
  enableReadBinding: true
EOF
```

### Step 2: Validate with Dry Run

```bash
helm template my-app charts/aks-tenant-baseline/ \
  --namespace my-app \
  --values environments/prod/my-app/tenant-values.yaml
```

### Step 3: Deploy

```bash
# Run preflight checks
scripts/preflight-checks.sh environments/prod/my-app/tenant-values.yaml

# Deploy with Helm
helm upgrade --install my-app \
  charts/aks-tenant-baseline/ \
  --namespace my-app \
  --create-namespace \
  --values environments/prod/my-app/tenant-values.yaml \
  --wait \
  --atomic \
  --timeout 5m0s
```

### Step 4: Verify

```bash
# Check namespace
kubectl get namespace my-app

# Check resources
kubectl get quota,limitrange,networkpolicies,rolebindings -n my-app

# Describe details
kubectl describe namespace my-app
kubectl describe quota my-app-compute-quota -n my-app
```

---

## Common Deployment Patterns

### Pattern 1: Progressive Environment Promotion

Deploy the same application across dev → staging → production with different isolation levels:

```bash
# 1. Update all three configs
cat > environments/prod/dev/app-values.yaml << 'EOF'
tenant:
  name: my-app-dev
  costCenter: "DEV"
isolation:
  level: soft-multitenancy
compute:
  quota:
    requests: { cpu: "2", memory: "4Gi" }
    limits: { cpu: "4", memory: "8Gi" }
network:
  strictIsolation: false
EOF

cat > environments/prod/staging/app-values.yaml << 'EOF'
tenant:
  name: my-app-staging
  costCenter: "STAGING"
isolation:
  level: network-isolation
compute:
  quota:
    requests: { cpu: "4", memory: "8Gi" }
    limits: { cpu: "8", memory: "16Gi" }
network:
  strictIsolation: true
  allowedIngressNamespaces: [ingress-nginx, monitoring]
EOF

cat > environments/prod/production/app-values.yaml << 'EOF'
tenant:
  name: my-app-prod
  costCenter: "PROD"
isolation:
  level: network-isolation
compute:
  quota:
    requests: { cpu: "8", memory: "16Gi" }
    limits: { cpu: "16", memory: "32Gi" }
network:
  strictIsolation: true
  allowedIngressNamespaces: [ingress-nginx, monitoring, logging]
EOF

# 2. Commit and push (pipeline auto-deploys all three)
git add environments/prod/*/app-values.yaml
git commit -m "Deploy my-app across dev, staging, production"
git push origin main
```

### Pattern 2: Multi-Team Shared Cluster

Each team gets its own namespace with its own isolation policy:

```bash
mkdir -p environments/prod/team-{alpha,beta,gamma}

# Team Alpha (strict)
cat > environments/prod/team-alpha/tenant-values.yaml << 'EOF'
tenant:
  name: team-alpha
  costCenter: "ALPHA-001"
isolation:
  level: network-isolation
security:
  entraAdminGroupId: "alpha-admin-group-id"
  entraReadGroupId: "alpha-read-group-id"
network:
  strictIsolation: true
  allowedIngressNamespaces: [ingress-nginx, monitoring]
EOF

# Team Beta (moderate)
cat > environments/prod/team-beta/tenant-values.yaml << 'EOF'
tenant:
  name: team-beta
  costCenter: "BETA-001"
isolation:
  level: network-isolation
security:
  entraAdminGroupId: "beta-admin-group-id"
  entraReadGroupId: "beta-read-group-id"
network:
  strictIsolation: true
  allowedIngressNamespaces: [ingress-nginx]
EOF

# Team Gamma (permissive - development)
cat > environments/prod/team-gamma/tenant-values.yaml << 'EOF'
tenant:
  name: team-gamma
  costCenter: "GAMMA-001"
isolation:
  level: soft-multitenancy
network:
  strictIsolation: false
EOF

# Deploy all at once via pipeline
git add environments/prod/team-{alpha,beta,gamma}/
git commit -m "Onboard teams alpha, beta, gamma"
git push origin main
```

### Pattern 3: Service-Oriented Architecture

Multiple related services with specific network access patterns:

```bash
mkdir -p environments/prod/services/{api,database,cache,workers}

# Frontend API Gateway
cat > environments/prod/services/api/tenant-values.yaml << 'EOF'
tenant:
  name: api-gateway
  costCenter: "API-001"
isolation:
  level: network-isolation
network:
  strictIsolation: true
  allowedIngressNamespaces:
    - ingress-nginx  # external traffic
    - monitoring
compute:
  quota:
    requests: { cpu: "4", memory: "8Gi" }
    limits: { cpu: "8", memory: "16Gi" }
EOF

# Backend Database
cat > environments/prod/services/database/tenant-values.yaml << 'EOF'
tenant:
  name: database
  costCenter: "DB-001"
isolation:
  level: network-isolation
network:
  strictIsolation: true
  allowedIngressNamespaces:
    - api-gateway  # only API can access
    - workers      # batch jobs need access
compute:
  quota:
    requests: { cpu: "8", memory: "16Gi" }
    limits: { cpu: "16", memory: "32Gi" }
EOF

# Cache Layer
cat > environments/prod/services/cache/tenant-values.yaml << 'EOF'
tenant:
  name: cache
  costCenter: "CACHE-001"
isolation:
  level: network-isolation
network:
  strictIsolation: true
  allowedIngressNamespaces:
    - api-gateway  # primary consumer
    - workers      # batch jobs
compute:
  quota:
    requests: { cpu: "2", memory: "4Gi" }
    limits: { cpu: "4", memory: "8Gi" }
EOF

# Worker Jobs
cat > environments/prod/services/workers/tenant-values.yaml << 'EOF'
tenant:
  name: workers
  costCenter: "WORKERS-001"
isolation:
  level: network-isolation
network:
  strictIsolation: true
  allowedIngressNamespaces:
    - monitoring  # for metrics export
compute:
  quota:
    requests: { cpu: "6", memory: "12Gi" }
    limits: { cpu: "12", memory: "24Gi" }
EOF

git add environments/prod/services/
git commit -m "Deploy service-oriented architecture"
git push origin main
```

---

## Migration: From Manual Kubectl to Platform

If you manage tenants manually today:

```bash
# BEFORE: Manual namespace + RBAC + quotas
kubectl create namespace my-app
kubectl create rolebinding my-app-admin --clusterrole=admin --group=... -n my-app
kubectl apply -f quota.yaml -n my-app
# ... repeat for every tenant

# AFTER: Single values file + Helm
cat > environments/prod/my-app/tenant-values.yaml << 'EOF'
# One file defines everything
tenant:
  name: my-app
  costCenter: "APP-001"
isolation:
  level: network-isolation
compute:
  quota:
    requests: { cpu: "4", memory: "8Gi" }
    limits: { cpu: "8", memory: "16Gi" }
security:
  entraAdminGroupId: "your-group-id"
  entraReadGroupId: "your-read-group-id"
network:
  strictIsolation: true
  allowedIngressNamespaces: [ingress-nginx, monitoring]
EOF

# Deploy via GitOps
git add environments/prod/my-app/tenant-values.yaml
git push origin main
# Pipeline auto-deploys
```

---

## Troubleshooting Common Scenarios

### Scenario: Pod can't reach external API

**Symptom**: Network policy blocks egress
**Solution**: 
- If it's a DNS lookup failure → Already allowed (DNS to kube-system)
- If it's HTTP/HTTPS to external service → Not in allowedIngressNamespaces (one-way policy)
- Workaround: Use egress proxy or sidecar, or relax network policies

### Scenario: Monitoring can't scrape metrics

**Solution**: Add monitoring namespace to allowedIngressNamespaces

```yaml
network:
  strictIsolation: true
  allowedIngressNamespaces:
    - ingress-nginx
    - monitoring  # Add this
```

### Scenario: Quota limit exceeded

**Symptom**: Pods pending, quota error
**Solution**: Check current usage and increase quota

```bash
# View current usage
kubectl describe resourcequota my-app-compute-quota -n my-app

# Update values.yaml
# compute:
#   quota:
#     limits:
#       cpu: "16"  # increase from 8

# Redeploy
helm upgrade my-app charts/aks-tenant-baseline/ ...
```

---

## Best Practices

1. **Start permissive, tighten over time**
   - Deploy with soft-multitenancy first
   - Validate functionality
   - Upgrade to network-isolation when stable

2. **Use meaningful cost centers**
   - Align with your internal cost structure
   - Enables accurate billing chargeback

3. **Document Entra ID groups**
   - Keep a mapping of tenant → admin group
   - Centralize group management

4. **Monitor network policies**
   - Use Cilium observability tools
   - Track policy rejections

5. **Version control everything**
   - Commit all values files to git
   - Use branches for changes
   - Leverage code review before merging

6. **Test before production**
   - Validate with helm template (dry run)
   - Deploy to staging first
   - Monitor staging for 24 hours

7. **Automate RBAC provisioning**
   - Script Entra ID group creation
   - Sync groups with tenant configs
   - Avoid manual errors
