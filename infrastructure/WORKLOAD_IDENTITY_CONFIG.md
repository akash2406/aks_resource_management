# User Managed Identity Configuration
# 
# This section of the values file configures Azure Workload Identity
# for tenant service accounts.
#
# When enabled, pods using this service account can authenticate to Azure services
# (Key Vault, Storage, Databases, etc.) without storing credentials in secrets.

serviceAccount:
  # Create a Kubernetes service account
  enabled: true

  # Name of the service account (must match namespace naming conventions)
  name: ""  # e.g., "finance-api-sa", "data-processor-sa"

  # Whether to automatically mount this service account token into pods
  # Set to 'true' only if workload identity is enabled
  automountServiceAccountToken: true

  # Annotations for workload identity binding
  annotations:
    # Azure Workload Identity client ID
    # This value comes from the Terraform output: tenant_umis[tenant-name].client_id
    azure.workload.identity/client-id: ""  # e.g., "00000000-0000-0000-0000-000000000000"

# ============================================================================
# Example: Finance API Production Tenant
# ============================================================================
#
# serviceAccount:
#   enabled: true
#   name: finance-api-sa
#   automountServiceAccountToken: true
#   annotations:
#     azure.workload.identity/client-id: "a1b2c3d4-e5f6-7890-abcd-ef1234567890"
#
# ============================================================================
# How it works:
# ============================================================================
#
# 1. Terraform provisions a User Managed Identity (UMI)
#    - Creates Azure resource with unique client ID
#    - Sets up federated credential for workload identity
#    - Assigns Azure RBAC roles
#
# 2. Helm creates Kubernetes ServiceAccount
#    - With annotation pointing to UMI client ID
#    - In the tenant's namespace
#
# 3. Pod using this service account can:
#    - Read the projected service account token from /var/run/secrets/azure
#    - Exchange it for an Azure access token
#    - Call Azure APIs (Key Vault, Storage, CosmosDB, etc.)
#
# ============================================================================
# Pod Example:
# ============================================================================
#
# apiVersion: v1
# kind: Pod
# metadata:
#   name: my-app
#   namespace: finance-api-prod
# spec:
#   serviceAccountName: finance-api-sa  # Matches our service account
#   containers:
#   - name: app
#     image: myapp:latest
#     env:
#     - name: AZURE_CLIENT_ID
#       value: "a1b2c3d4-e5f6-7890-abcd-ef1234567890"
#     - name: AZURE_TENANT_ID
#       value: "00000000-0000-0000-0000-111111111111"
#     - name: AZURE_FEDERATED_TOKEN_FILE
#       value: "/var/run/secrets/azure/tokens/azure-identity-token"
#
# The application (using Azure SDK) will automatically use workload identity
# without needing stored credentials!
#
# ============================================================================
# Setup Steps:
# ============================================================================
#
# 1. Provision UMIs and federated credentials via Terraform:
#    cd infrastructure
#    terraform init
#    terraform plan -var-file=tenants.tfvars
#    terraform apply -var-file=tenants.tfvars
#
# 2. Get outputs:
#    terraform output tenant_umis
#    This gives you the client IDs for each tenant
#
# 3. Update your tenant values files:
#    serviceAccount:
#      enabled: true
#      name: finance-api-sa
#      automountServiceAccountToken: true
#      annotations:
#        azure.workload.identity/client-id: "from-terraform-output"
#
# 4. Deploy tenant via Helm:
#    helm upgrade --install my-tenant \
#      charts/aks-tenant-baseline/ \
#      --namespace my-namespace \
#      --create-namespace \
#      --values environments/prod/my-tenant-values.yaml \
#      --wait
#
# ============================================================================
# Verify Setup:
# ============================================================================
#
# Check service account created:
#   kubectl get serviceaccount -n finance-api-prod
#   kubectl describe sa finance-api-sa -n finance-api-prod
#
# Verify pod can use workload identity:
#   kubectl run -it --image=mcr.microsoft.com/azure-cli:latest \
#     --serviceaccount=finance-api-sa \
#     --namespace=finance-api-prod \
#     test-workload-identity -- bash
#
#   Inside pod:
#   az login --federated-token "$(cat $AZURE_FEDERATED_TOKEN_FILE)" \
#            --username "${AZURE_CLIENT_ID}"
#   az keyvault secret list --vault-name my-vault
#
# ============================================================================
