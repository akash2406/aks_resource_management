#!/usr/bin/env bash
# Validate Entra ID group Object IDs in a tenant values file before Helm runs.
# Usage: preflight-checks.sh <path-to-values.yaml>
set -euo pipefail

# ---- argument validation --------------------------------------------------
VALUES_FILE="${1:-}"
if [[ -z "$VALUES_FILE" ]]; then
  echo "ERROR: No values file supplied." >&2
  echo "Usage: $0 <path-to-values.yaml>" >&2
  exit 1
fi

if [[ ! -f "$VALUES_FILE" ]]; then
  echo "ERROR: Values file not found: $VALUES_FILE" >&2
  exit 1
fi

# ---- dependency checks ----------------------------------------------------
for bin in yq az; do
  if ! command -v "$bin" &>/dev/null; then
    echo "ERROR: Required tool '$bin' is not installed or not in PATH." >&2
    exit 1
  fi
done

# ---- extract group IDs (empty string when key is absent or null) ----------
ADMIN_GROUP_ID=$(yq '.security.entraAdminGroupId // ""' "$VALUES_FILE")
READ_GROUP_ID=$(yq '.security.entraReadGroupId // ""'  "$VALUES_FILE")

# ---- helper: validate a single Entra group ID ----------------------------
validate_group() {
  local role="$1"
  local group_id="$2"

  echo "INFO: Validating Entra ID ${role} group: ${group_id}"
  if ! az ad group show --id "$group_id" --output none 2>/dev/null; then
    echo "ERROR: ${role} group ID '${group_id}' was not found in Azure Entra ID." >&2
    echo "       Verify the Object ID is correct and the UAMI has 'Directory Reader' rights." >&2
    exit 1
  fi
  echo "INFO: ${role} group validated OK."
}

# ---- validate each ID that is present ------------------------------------
if [[ -n "$ADMIN_GROUP_ID" ]]; then
  validate_group "Admin" "$ADMIN_GROUP_ID"
fi

if [[ -n "$READ_GROUP_ID" ]]; then
  validate_group "Read" "$READ_GROUP_ID"
fi

echo "INFO: Preflight checks passed for $(basename "$VALUES_FILE")"
