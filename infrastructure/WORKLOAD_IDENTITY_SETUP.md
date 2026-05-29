# Azure Workload Identity Integration Guide

## Overview

This guide explains how to provision per-tenant **User Managed Identities (UMIs)** for namespace-level isolation and secure Azure service access.

---

## Problem Solved

Without per-tenant identities:
- ❌ All pods in cluster share same identity
- ❌ Cannot enforce fine-grained Azure RBAC
- ❌ Credential leaks affect entire cluster
- ❌ Audit trail shows cluster identity, not tenant

With per-tenant UMI + Workload Identity:
- ✅ Each tenant has isolated Azure identity
- ✅ Pods authenticate as tenant service account
- ✅ Azure RBAC enforced per-tenant
- ✅ Audit logs show tenant identity
- ✅ No credential storage needed

---

## Architecture

```
┌──────────────────────────────────────────────────────────────┐
│                      AKS Cluster                             │
│                                                              │
│  ┌─────────────────────────────────────────────────────┐   │
│  │  Namespace: finance-api-prod                        │   │
│  │                                                     │   │
│  │  ServiceAccount: finance-api-sa                     │   │
│  │  ↓ (annotation: azure.workload.identity/client-id) │   │
│  │                                                     │   │
│  │  Pod: my-app                                        │   │
│  │  - Uses finance-api-sa                             │   │
│  │  - Receives projected token                        │   │
│  │  - Exchanges token for Azure access_token         │   │
│  │                                                     │   │
│  └──────────────┬──────────────────────────────────────┘   │
│                 │                                            │
│                 │ (OIDC Token Exchange)                     │
│                 ↓                                            │
│  ┌──────────────────────────────┐                          │
│  │ Workload Identity Webhook    │                          │
│  │ (Mutating Admission)         │                          │
│  └──────────────┬───────────────┘                          │
│                 │                                            │
│                 │ (OIDC Token + Client ID)                 │
│                 ↓                                            │
└──────────────────────────────────────────────────────────────┘
                   │
                   │ (HTTPS)
                   ↓
     ┌─────────────────────────────────┐
     │  Entra ID (Azure AD)            │
     │                                 │
     │  ┌──────────────────────────┐  │
     │  │ Federated Credential     │  │
     │  │ - Issuer: AKS OIDC URL   │  │
     │  │ - Audience: Azure        │  │
     │  │ - Subject: ns/sa         │  │
     │  └──────────────────────────┘  │
     │                                 │
     │  Issues: access_token           │
     └─────────────────────────────────┘
                   │
                   │ (Access Token)
                   ↓
     ┌──────────────────────────────────────┐
     │  Azure Service (Key Vault, Storage)  │
     │  Validates token, grants access      │
     └──────────────────────────────────────┘
```

---

## Prerequisites

### Azure Prerequisites

1. **Entra ID (Azure AD) access** for creating/managing identities
2. **Subscription access** for creating UMIs
3. **AKS cluster** with:
   - Workload Identity enabled (default on new clusters)
   - OIDC provider configured
   - Azure AD Workload Identity admission webhook deployed

### Verify AKS Setup

```bash
# Check if workload identity is enabled
az aks show --resource-group rg-aks-prod --name aks-prod-cluster \
  --query oidcIssuerProfile

# Output should show: oidcIssuerProfile: { issuerUrl: "https://..." }

# Verify webhook is running
kubectl get pods -n azure-workload-identity-system
```

### Local Prerequisites

1. **Terraform** v1.0+
2. **Azure CLI** v2.50+
3. **kubectl** v1.24+
4. Service principal or user with permissions to:
   - Create User Managed Identities
   - Create Federated Credentials
   - Assign Azure RBAC roles

---

## Step 1: Configure Terraform

### 1a. Create Terraform variables file

```bash
cd infrastructure
cp tenants.tfvars.example tenants.tfvars
```

### 1b. Edit `tenants.tfvars` with your values

```hcl
subscription_id     = "your-subscription-id"
resource_group_name = "rg-aks-tenant-umis"
location            = "eastus"
aks_cluster_name    = "aks-prod-cluster"
aks_resource_group  = "rg-aks-prod"

tenants = {
  "finance-api-prod" = {
    uami_name          = "uami-finance-api-prod"
    namespace          = "finance-api-prod"
    service_account    = "finance-api-sa"
    cost_center        = "FIN-001"
    rbac_roles         = ["Contributor"]
    azure_rbac_role_id = "/roleDefinitions/b24988ac-6180-42a0-ab88-20f7382dd24c"
  }
}
```

---

## Step 2: Provision UMIs with Terraform

```bash
cd infrastructure

# Initialize Terraform (downloads providers)
terraform init

# Preview what will be created
terraform plan -var-file=tenants.tfvars

# Apply changes
terraform apply -var-file=tenants.tfvars

# Get outputs (including client IDs)
terraform output tenant_umis

# Example output:
# {
#   "finance-api-prod" = {
#     "client_id"   = "a1b2c3d4-e5f6-7890-abcd-ef1234567890"
#     "principal_id" = "p1q2r3s4-t5u6-7890-vwxy-z1a2b3c4d5e6"
#     "name"        = "uami-finance-api-prod"
#     "annotations" = "azure.workload.identity/client-id: 'a1b2c3d4-e5f6-7890-abcd-ef1234567890'"
#   }
# }
```

---

## Step 3: Update Tenant Values Files

For each tenant, update `environments/prod/{tenant}/tenant-values.yaml`:

```yaml
serviceAccount:
  enabled: true
  name: finance-api-sa           # From tenants.tfvars
  automountServiceAccountToken: true
  annotations:
    # Use the client_id from terraform output
    azure.workload.identity/client-id: "a1b2c3d4-e5f6-7890-abcd-ef1234567890"

# ... rest of tenant config
```

---

## Step 4: Deploy Tenant with Helm

```bash
# Deploy with updated values
helm upgrade --install finance-api-prod \
  charts/aks-tenant-baseline/ \
  --namespace finance-api-prod \
  --create-namespace \
  --values environments/prod/finance-api-prod/tenant-values.yaml \
  --wait
```

---

## Verification

### Check 1: Service Account Created

```bash
kubectl get serviceaccount -n finance-api-prod
kubectl describe sa finance-api-sa -n finance-api-prod

# Should show annotation:
# Annotations: azure.workload.identity/client-id=a1b2c3d4-e5f6-7890-abcd-ef1234567890
```

### Check 2: UMI Created in Azure

```bash
az identity list --resource-group rg-aks-tenant-umis

# Should list: uami-finance-api-prod with your client ID
```

### Check 3: Federated Credential Configured

```bash
az identity federated-credential list \
  --resource-group rg-aks-tenant-umis \
  --identity-name uami-finance-api-prod
```

### Check 4: Test Pod Can Use Workload Identity

```bash
# Create a test pod
kubectl run -it --rm test-workload \
  --image=mcr.microsoft.com/azure-cli:latest \
  --serviceaccount=finance-api-sa \
  --namespace=finance-api-prod \
  -- bash

# Inside pod, test authentication
az login --federated-token "$(cat $AZURE_FEDERATED_TOKEN_FILE)" \
         --username "${AZURE_CLIENT_ID}"

# Try accessing Azure resource
az keyvault secret list --vault-name my-vault

# Should work without storing credentials!
```

---

## Common Scenarios

### Scenario 1: Tenant Needs Key Vault Access

**Problem**: App needs to read secrets from Azure Key Vault

**Solution**:

1. Update Terraform:
```hcl
tenants = {
  "my-app" = {
    ...
    azure_rbac_role_id = "/roleDefinitions/4633458b-17de-408a-b874-0445c86b69e6"  # Key Vault Secrets User
  }
}
terraform apply
```

2. App code (using Azure SDK):
```python
from azure.identity import DefaultAzureCredential
from azure.keyvault.secrets import SecretClient

credential = DefaultAzureCredential()  # Uses workload identity automatically
client = SecretClient(vault_url="https://my-vault.vault.azure.net/", credential=credential)
secret = client.get_secret("my-secret")
```

### Scenario 2: Tenant Needs Storage Account Access

```hcl
tenants = {
  "data-processor" = {
    ...
    azure_rbac_role_id = "/roleDefinitions/ba92f5b4-2d11-453d-a403-e96b0029c9fe"  # Storage Blob Data Contributor
  }
}
```

App code:
```python
from azure.identity import DefaultAzureCredential
from azure.storage.blob import BlobServiceClient

credential = DefaultAzureCredential()
client = BlobServiceClient(account_url="https://myaccount.blob.core.windows.net", credential=credential)
containers = client.list_containers()
```

### Scenario 3: Tenant Needs Database Access

```hcl
tenants = {
  "db-app" = {
    ...
    azure_rbac_role_id = "/roleDefinitions/9b7fa17d-e63a-4f74-ba29-c2ba2c76b1f7"  # SQL Server Contributor
  }
}
```

---

## Azure RBAC Roles Reference

Common role IDs for Terraform:

| Role | ID |
|------|-------|
| Owner | `/roleDefinitions/8e3af657-a8ff-443c-a75c-2fe8c4bcb635` |
| Contributor | `/roleDefinitions/b24988ac-6180-42a0-ab88-20f7382dd24c` |
| Reader | `/roleDefinitions/acdd72a7-3385-48ef-bd42-f606fba81ae7` |
| Key Vault Secrets User | `/roleDefinitions/4633458b-17de-408a-b874-0445c86b69e6` |
| Storage Blob Data Contributor | `/roleDefinitions/ba92f5b4-2d11-453d-a403-e96b0029c9fe` |
| Storage Queue Data Contributor | `/roleDefinitions/974c5e8b-45b9-4653-ba55-5f855dd0fb88` |
| CosmosDB Account Reader | `/roleDefinitions/fbdf93bf-df7d-467e-a4d2-9458aa1360c8` |

---

## Troubleshooting

### Pod can't authenticate to Azure

**Error**: `"authorization_pending"` or connection failures to Azure services

**Solution**:
```bash
# 1. Verify service account annotation
kubectl describe sa my-sa -n my-namespace

# 2. Check pod has token file
kubectl exec my-pod -n my-namespace -- ls -la /var/run/secrets/azure/tokens/

# 3. Verify OIDC issuer is configured
kubectl get pods -n azure-workload-identity-system

# 4. Check Azure Workload Identity webhook logs
kubectl logs -n azure-workload-identity-system -l app=azure-workload-identity-webhook
```

### Federated credential not working

**Error**: Invalid federated credential or token exchange fails

**Solution**:
```bash
# Verify federated credential matches pod's service account
az identity federated-credential show \
  --resource-group rg-aks-tenant-umis \
  --identity-name uami-my-app \
  --name my-app-workload-identity

# Subject field should be: system:serviceaccount:my-namespace:my-sa-name
```

### Azure RBAC role not working

**Error**: Pod authenticates but permission denied on Azure resource

**Solution**:
```bash
# Verify role assignment
az role assignment list \
  --resource-group rg-aks-tenant-umis \
  --assignee-principal-type ServicePrincipal

# If missing, apply Terraform again
terraform apply -var-file=tenants.tfvars
```

---

## Security Best Practices

1. **Limit Azure RBAC roles**
   - Only assign minimal required roles
   - Use resource-specific scope when possible

2. **Audit pod access**
   - Monitor which pods use workload identity
   - Review Azure activity logs for access

3. **Namespace isolation**
   - Each service account per namespace
   - Don't share service accounts across namespaces

4. **Rotate credentials**
   - Use Terraform to manage identity lifecycle
   - Regularly review and update role assignments

5. **Monitor Entra ID activity**
   - Track federated credential usage
   - Alert on suspicious authentication patterns

---

## Next Steps

1. Run Terraform to provision UMIs
2. Update tenant values files with client IDs
3. Deploy tenants with `helm upgrade --install`
4. Test pod access to Azure services
5. Monitor in Azure activity logs
