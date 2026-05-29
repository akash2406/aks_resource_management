# AKS Tenant Platform - User Managed Identity Infrastructure
# 
# This Terraform configuration provisions per-tenant User Managed Identities (UMIs)
# and configures Azure Workload Identity Federation for namespace-level isolation.
#
# Usage:
#   terraform init
#   terraform plan -var-file=tenants.tfvars
#   terraform apply -var-file=tenants.tfvars

terraform {
  required_version = ">= 1.0"
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 3.50"
    }
  }

  # Uncomment to use remote state
  # backend "azurerm" {
  #   resource_group_name  = "rg-terraform-state"
  #   storage_account_name = "tfstateprod"
  #   container_name       = "aks-tenant-platform"
  #   key                  = "terraform.tfstate"
  # }
}

provider "azurerm" {
  features {}
}

variable "subscription_id" {
  description = "Azure Subscription ID"
  type        = string
}

variable "resource_group_name" {
  description = "Resource group where UMIs will be created"
  type        = string
}

variable "location" {
  description = "Azure region"
  type        = string
  default     = "eastus"
}

variable "aks_cluster_name" {
  description = "AKS cluster name"
  type        = string
}

variable "aks_resource_group" {
  description = "AKS cluster resource group"
  type        = string
}

variable "tenants" {
  description = "Map of tenant configurations"
  type = map(object({
    uami_name           = string
    namespace           = string
    service_account     = string
    cost_center         = string
    rbac_roles          = optional(list(string), [])
    azure_rbac_role_id  = optional(string)
  }))
}

data "azurerm_subscription" "current" {}

data "azurerm_client_config" "current" {}

data "azurerm_kubernetes_cluster" "aks" {
  name                = var.aks_cluster_name
  resource_group_name = var.aks_resource_group
}

# ============================================================================
# Create User Managed Identities (UMI) for each tenant
# ============================================================================

resource "azurerm_user_assigned_identity" "tenant_uami" {
  for_each = var.tenants

  name                = each.value.uami_name
  resource_group_name = var.resource_group_name
  location            = var.location

  tags = {
    tenant           = each.key
    namespace        = each.value.namespace
    cost_center      = each.value.cost_center
    managed_by       = "terraform"
    platform         = "aks-tenant-platform"
    created_date     = timestamp()
  }

  lifecycle {
    ignore_changes = [tags["created_date"]]
  }
}

# ============================================================================
# Create Federated Credentials (for Workload Identity)
# Enables pods in specific namespace/service account to use the UMI
# ============================================================================

resource "azurerm_federated_identity_credential" "tenant_workload_identity" {
  for_each = var.tenants

  name                = "${each.value.uami_name}-workload-identity"
  resource_group_name = var.resource_group_name
  audience            = ["api://AzureADTokenExchange"]
  issuer              = data.azurerm_kubernetes_cluster.aks.oidc_issuer_url
  parent_id           = azurerm_user_assigned_identity.tenant_uami[each.key].id

  # This specific service account in this specific namespace can use this UMI
  subject = "system:serviceaccount:${each.value.namespace}:${each.value.service_account}"

  depends_on = [
    azurerm_user_assigned_identity.tenant_uami
  ]
}

# ============================================================================
# Assign Azure RBAC roles to tenant UMIs
# Each tenant UMI gets specific roles (e.g., Contributor to a resource group)
# ============================================================================

resource "azurerm_role_assignment" "tenant_uami_roles" {
  for_each = {
    for tenant_key, tenant in var.tenants :
    tenant_key => tenant
    if tenant.azure_rbac_role_id != null
  }

  scope              = "/subscriptions/${var.subscription_id}/resourceGroups/${var.resource_group_name}"
  role_definition_id = "/subscriptions/${var.subscription_id}${each.value.azure_rbac_role_id}"
  principal_id       = azurerm_user_assigned_identity.tenant_uami[each.key].principal_id

  depends_on = [
    azurerm_user_assigned_identity.tenant_uami
  ]
}

# ============================================================================
# Outputs for use in Helm values
# ============================================================================

output "tenant_umis" {
  description = "UMI information for each tenant (for Helm values)"
  value = {
    for key, uami in azurerm_user_assigned_identity.tenant_uami :
    key => {
      client_id   = uami.client_id
      principal_id = uami.principal_id
      name        = uami.name
      annotations = "azure.workload.identity/client-id: '${uami.client_id}'"
    }
  }
}

output "deployment_guide" {
  description = "Guide for updating tenant values files"
  value = "Update each tenant's values.yaml with serviceAccount configuration:\n" +
    join("\n", [
      for key, uami in azurerm_user_assigned_identity.tenant_uami :
      "Tenant '${key}': Add to values.yaml:\n" +
      "  serviceAccount:\n" +
      "    enabled: true\n" +
      "    name: ${var.tenants[key].service_account}\n" +
      "    automountServiceAccountToken: true\n" +
      "    annotations:\n" +
      "      azure.workload.identity/client-id: '${uami.client_id}'"
    ])
}
