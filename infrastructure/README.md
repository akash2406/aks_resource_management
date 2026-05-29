# Per-Tenant User Managed Identity Implementation

## Summary

I've added **complete Azure Workload Identity infrastructure** to ensure each tenant has its own isolated identity for accessing Azure services.

---

## What Was Missing

Previously, the platform had:
- ✅ Kubernetes-level isolation (namespaces, RBAC, quotas, network policies)
- ❌ **Azure-level isolation** (no per-tenant identities)

This meant:
- All pods in the cluster shared the same Azure identity
- Can't enforce fine-grained Azure RBAC per tenant
- Audit logs show cluster identity, not tenant
- Credential exposure affects entire cluster

---

## What's Now Added

### 1. **Service Account Template** (Helm Chart)
**File**: `charts/aks-tenant-baseline/templates/serviceaccount.yaml`

Creates a Kubernetes ServiceAccount per tenant with:
- Workload identity annotations
- Azure client ID binding
- Optional token mounting

### 2. **Terraform Infrastructure-as-Code**
**Directory**: `infrastructure/`

Three files:

#### `main.tf`
- Provisions User Managed Identities (UMIs) for each tenant
- Creates Federated Credentials for workload identity
- Assigns Azure RBAC roles
- Outputs client IDs for Helm values

**Key resources created**:
```
For each tenant:
├── azurerm_user_assigned_identity
├── azurerm_federated_identity_credential
└── azurerm_role_assignment (optional)
```

#### `tenants.tfvars.example`
Template showing how to define tenants:
```hcl
tenants = {
  "finance-api-prod" = {
    uami_name          = "uami-finance-api-prod"
    namespace          = "finance-api-prod"
    service_account    = "finance-api-sa"
    cost_center        = "FIN-001"
    azure_rbac_role_id = "/roleDefinitions/b24988ac-..."  # Role for Azure services
  }
}
```

### 3. **Documentation**

#### `infrastructure/WORKLOAD_IDENTITY_CONFIG.md`
Reference guide for values.yaml serviceAccount section with:
- What each field means
- Complete examples
- Setup verification steps

#### `infrastructure/WORKLOAD_IDENTITY_SETUP.md`
Step-by-step implementation guide:
- Prerequisites (AKS setup)
- Terraform provisioning
- Tenant values file updates
- Verification commands
- Common scenarios (Key Vault, Storage, Database access)
- Troubleshooting
- Azure RBAC roles reference

---

## Architecture

```
Terraform                    AKS Cluster              Azure
─────────────────────────────────────────────────────────────

Creates:
  ├─ UMI (identity)
  ├─ Federated Credential    
  └─ Role Assignment              
                             │
                             ↓
                    ┌─────────────────┐
                    │ Service Account │
                    │ (annotation:    │
                    │  client-id)     │
                    └────────┬────────┘
                             │
                             ↓
                    ┌─────────────────┐
                    │ Pod             │
                    │ (workload       │
                    │  identity token)│
                    └────────┬────────┘
                             │
                             ├─→ OIDC Exchange ───→ Entra ID
                             │                       │
                             │                   (validates)
                             │                       ↓
                             │                   access_token
                             │                       ↑
                             ├──────────────────────┘
                             │
                             ↓
                    ┌─────────────────┐
                    │ Azure Service   │
                    │ (Key Vault,     │
                    │  Storage, DB)   │
                    └─────────────────┘
```

---

## Implementation Steps

### 1. Provision UMIs (One-Time)

```bash
cd infrastructure
terraform init
terraform plan -var-file=tenants.tfvars
terraform apply -var-file=tenants.tfvars

# Get client IDs
terraform output tenant_umis
```

### 2. Update Tenant Values Files

```yaml
serviceAccount:
  enabled: true
  name: my-app-sa
  automountServiceAccountToken: true
  annotations:
    azure.workload.identity/client-id: "a1b2c3d4-e5f6-..."  # From terraform output
```

### 3. Deploy with Helm

```bash
helm upgrade --install my-tenant \
  charts/aks-tenant-baseline/ \
  --namespace my-app \
  --create-namespace \
  --values environments/prod/my-app-values.yaml \
  --wait
```

---

## Key Benefits

| Aspect | Before | After |
|--------|--------|-------|
| **Azure Identity per Tenant** | ❌ Cluster identity for all | ✅ Unique UMI per tenant |
| **Azure RBAC Enforcement** | ❌ Can't isolate by tenant | ✅ Tenant-specific roles |
| **Credential Management** | ❌ Secrets in env/vault | ✅ No credentials stored |
| **Audit Trail** | ❌ Shows cluster identity | ✅ Shows tenant identity |
| **Isolation** | ❌ Shared identity risk | ✅ Complete isolation |
| **Access Pattern** | ❌ Manual token refresh | ✅ Automatic OIDC exchange |

---

## Files Added/Modified

### New Files

```
infrastructure/
├── main.tf                              # Terraform main config
├── tenants.tfvars.example              # Example tenant config
├── WORKLOAD_IDENTITY_CONFIG.md         # Values file reference
└── WORKLOAD_IDENTITY_SETUP.md          # Implementation guide

charts/aks-tenant-baseline/templates/
└── serviceaccount.yaml                 # K8s service account template
```

### Modified Files

```
environments/prod/
└── demo-tenant-values.yaml             # Updated with workload identity config

README.md                               # Updated with infrastructure section
```

---

## Security Guarantees

✅ **Per-Tenant Isolation**
- Each UMI is unique and namespace-scoped
- One compromised tenant UMI doesn't affect others

✅ **No Credentials in Secrets**
- Uses federated credential + OIDC token exchange
- No API keys or passwords stored

✅ **Azure RBAC Enforcement**
- Tenant UMI has only assigned roles
- Can't access resources outside its scope

✅ **Auditability**
- Every access attempt logged with tenant identity
- Full trace of who accessed what resource

✅ **Automated Lifecycle**
- Terraform manages creation and updates
- Easy to rotate or revoke access

---

## Next Steps for User

1. **Review** the Terraform template in `infrastructure/main.tf`
2. **Configure** your tenant list in `infrastructure/tenants.tfvars`
3. **Run** Terraform to provision UMIs
4. **Update** tenant values files with client IDs from output
5. **Deploy** tenants with `helm upgrade --install`
6. **Verify** workload identity is working (see setup guide)

---

## Example: Finance API Production

### Terraform Config

```hcl
tenants = {
  "finance-api-prod" = {
    uami_name          = "uami-finance-api-prod"
    namespace          = "finance-api-prod"
    service_account    = "finance-api-sa"
    cost_center        = "FIN-001"
    azure_rbac_role_id = "/roleDefinitions/4633458b-17de-408a-b874-0445c86b69e6"  # Key Vault Secrets User
  }
}
```

### Values File

```yaml
tenant:
  name: finance-api-prod
  costCenter: "FIN-001"

serviceAccount:
  enabled: true
  name: finance-api-sa
  automountServiceAccountToken: true
  annotations:
    azure.workload.identity/client-id: "a1b2c3d4-e5f6-7890-abcd-ef1234567890"
```

### App Code (Python)

```python
from azure.identity import DefaultAzureCredential
from azure.keyvault.secrets import SecretClient

# Automatically uses workload identity - no credentials needed!
credential = DefaultAzureCredential()
client = SecretClient(
    vault_url="https://finance-vault.vault.azure.net/",
    credential=credential
)
secret = client.get_secret("db-password")
```

---

## Documentation References

- **Setup Guide**: `infrastructure/WORKLOAD_IDENTITY_SETUP.md`
- **Values Reference**: `infrastructure/WORKLOAD_IDENTITY_CONFIG.md`
- **Terraform Code**: `infrastructure/main.tf`
- **Example Config**: `infrastructure/tenants.tfvars.example`
