#!/usr/bin/env bats
# BATS test suite for scripts/preflight-checks.sh
# Requires: bats-core >= 1.7  (https://github.com/bats-core/bats-core)
#
# Run: bats tests/scripts/preflight_checks.bats
#      or from repo root: bats tests/scripts/

SCRIPT="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)/scripts/preflight-checks.sh"

# ---------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------
create_values_file() {
  local admin_group="${1:-}"
  local read_group="${2:-}"
  local tmpfile
  tmpfile=$(mktemp "/tmp/values-XXXXXX.yaml")
  cat > "$tmpfile" <<YAML
security:
  entraAdminGroupId: "${admin_group}"
  entraReadGroupId:  "${read_group}"
YAML
  echo "$tmpfile"
}

# ---------------------------------------------------------------------------
# setup / teardown: inject stub binaries ahead of real PATH
# ---------------------------------------------------------------------------
setup() {
  STUB_DIR=$(mktemp -d)
  export PATH="$STUB_DIR:$PATH"
  export YQ_CALL_LOG="$STUB_DIR/yq.calls"
  export AZ_CALL_LOG="$STUB_DIR/az.calls"
  touch "$YQ_CALL_LOG" "$AZ_CALL_LOG"

  # --- yq stub ---------------------------------------------------------------
  # Parses entraAdminGroupId / entraReadGroupId from the YAML file by grep.
  # Supports the exact queries issued by preflight-checks.sh.
  cat > "$STUB_DIR/yq" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$YQ_CALL_LOG"
QUERY="$1"
FILE="$2"
if [[ "$QUERY" == *"entraAdminGroupId"* ]]; then
  val=$(grep 'entraAdminGroupId' "$FILE" | sed 's/.*: *"\(.*\)"/\1/' | tr -d '[:space:]')
  echo "${val:-}"
elif [[ "$QUERY" == *"entraReadGroupId"* ]]; then
  val=$(grep 'entraReadGroupId' "$FILE" | sed 's/.*: *"\(.*\)"/\1/' | tr -d '[:space:]')
  echo "${val:-}"
else
  echo ""
fi
EOF
  chmod +x "$STUB_DIR/yq"

  # --- az stub ---------------------------------------------------------------
  # Default behaviour: succeed for any group show call.
  # Individual tests can override by rewriting this stub.
  cat > "$STUB_DIR/az" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$AZ_CALL_LOG"
# Simulate success
exit 0
EOF
  chmod +x "$STUB_DIR/az"
}

teardown() {
  rm -rf "$STUB_DIR"
}

# ---------------------------------------------------------------------------
# Argument / file validation
# ---------------------------------------------------------------------------
@test "fails with exit 1 when no argument is supplied" {
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"No values file supplied"* ]]
}

@test "fails with exit 1 when values file does not exist" {
  run bash "$SCRIPT" "/tmp/nonexistent-values-file-xyz.yaml"
  [ "$status" -eq 1 ]
  [[ "$output" == *"not found"* ]]
}

# ---------------------------------------------------------------------------
# Dependency checks
# ---------------------------------------------------------------------------
@test "fails when yq is not installed" {
  rm "$STUB_DIR/yq"
  VALUES=$(create_values_file)
  run bash "$SCRIPT" "$VALUES"
  rm -f "$VALUES"
  [ "$status" -eq 1 ]
  [[ "$output" == *"yq"* ]]
}

@test "fails when az CLI is not installed" {
  rm "$STUB_DIR/az"
  VALUES=$(create_values_file)
  run bash "$SCRIPT" "$VALUES"
  rm -f "$VALUES"
  [ "$status" -eq 1 ]
  [[ "$output" == *"az"* ]]
}

# ---------------------------------------------------------------------------
# Happy path — no group IDs present
# ---------------------------------------------------------------------------
@test "succeeds with exit 0 when both group IDs are empty" {
  VALUES=$(create_values_file "" "")
  run bash "$SCRIPT" "$VALUES"
  rm -f "$VALUES"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Preflight checks passed"* ]]
}

@test "does not call az when both group IDs are empty" {
  VALUES=$(create_values_file "" "")
  run bash "$SCRIPT" "$VALUES"
  rm -f "$VALUES"
  [ "$status" -eq 0 ]
  # az.calls log should be empty — az was never invoked
  [ ! -s "$AZ_CALL_LOG" ]
}

# ---------------------------------------------------------------------------
# Happy path — admin group only
# ---------------------------------------------------------------------------
@test "succeeds when only entraAdminGroupId is set and group exists" {
  VALUES=$(create_values_file "aaaa-bbbb-cccc-dddd" "")
  run bash "$SCRIPT" "$VALUES"
  rm -f "$VALUES"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Admin group validated OK"* ]]
}

@test "calls az ad group show for the admin group ID" {
  VALUES=$(create_values_file "aaaa-bbbb-cccc-dddd" "")
  run bash "$SCRIPT" "$VALUES"
  rm -f "$VALUES"
  [ "$status" -eq 0 ]
  grep -q "ad group show" "$AZ_CALL_LOG"
  grep -q "aaaa-bbbb-cccc-dddd" "$AZ_CALL_LOG"
}

# ---------------------------------------------------------------------------
# Happy path — read group only
# ---------------------------------------------------------------------------
@test "succeeds when only entraReadGroupId is set and group exists" {
  VALUES=$(create_values_file "" "1111-2222-3333-4444")
  run bash "$SCRIPT" "$VALUES"
  rm -f "$VALUES"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Read group validated OK"* ]]
}

@test "calls az ad group show for the read group ID" {
  VALUES=$(create_values_file "" "1111-2222-3333-4444")
  run bash "$SCRIPT" "$VALUES"
  rm -f "$VALUES"
  [ "$status" -eq 0 ]
  grep -q "1111-2222-3333-4444" "$AZ_CALL_LOG"
}

# ---------------------------------------------------------------------------
# Happy path — both groups
# ---------------------------------------------------------------------------
@test "succeeds when both group IDs are set and both groups exist" {
  VALUES=$(create_values_file "aaaa-bbbb-cccc-dddd" "1111-2222-3333-4444")
  run bash "$SCRIPT" "$VALUES"
  rm -f "$VALUES"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Admin group validated OK"* ]]
  [[ "$output" == *"Read group validated OK"* ]]
}

@test "calls az twice when both group IDs are set" {
  VALUES=$(create_values_file "aaaa-bbbb-cccc-dddd" "1111-2222-3333-4444")
  run bash "$SCRIPT" "$VALUES"
  rm -f "$VALUES"
  [ "$status" -eq 0 ]
  # az.calls should have exactly 2 entries
  [ "$(wc -l < "$AZ_CALL_LOG")" -eq 2 ]
}

# ---------------------------------------------------------------------------
# Failure path — az returns non-zero (group not found in Entra ID)
# ---------------------------------------------------------------------------
@test "fails with exit 1 when admin group ID is not found in Entra ID" {
  # Override az stub to fail
  cat > "$STUB_DIR/az" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$AZ_CALL_LOG"
exit 1
EOF
  chmod +x "$STUB_DIR/az"

  VALUES=$(create_values_file "invalid-group-id" "")
  run bash "$SCRIPT" "$VALUES"
  rm -f "$VALUES"
  [ "$status" -eq 1 ]
  [[ "$output" == *"not found in Azure Entra ID"* ]]
}

@test "fails with exit 1 when read group ID is not found in Entra ID" {
  cat > "$STUB_DIR/az" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$AZ_CALL_LOG"
exit 1
EOF
  chmod +x "$STUB_DIR/az"

  VALUES=$(create_values_file "" "invalid-read-group")
  run bash "$SCRIPT" "$VALUES"
  rm -f "$VALUES"
  [ "$status" -eq 1 ]
  [[ "$output" == *"not found in Azure Entra ID"* ]]
}

@test "fails on first invalid group and does not proceed to second group" {
  # az fails only for admin group; read group call should never happen
  CALL_COUNT=0
  cat > "$STUB_DIR/az" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$AZ_CALL_LOG"
exit 1
EOF
  chmod +x "$STUB_DIR/az"

  VALUES=$(create_values_file "bad-admin-group" "1111-2222-3333-4444")
  run bash "$SCRIPT" "$VALUES"
  rm -f "$VALUES"
  [ "$status" -eq 1 ]
  # Only one az call should have been made (admin group fails fast)
  [ "$(wc -l < "$AZ_CALL_LOG")" -eq 1 ]
}

# ---------------------------------------------------------------------------
# Output / messaging assertions
# ---------------------------------------------------------------------------
@test "prints the values filename in the success message" {
  VALUES=$(create_values_file "" "")
  BASENAME=$(basename "$VALUES")
  run bash "$SCRIPT" "$VALUES"
  rm -f "$VALUES"
  [ "$status" -eq 0 ]
  [[ "$output" == *"$BASENAME"* ]]
}

@test "prints the group ID being validated in INFO line" {
  VALUES=$(create_values_file "aaaa-bbbb-cccc-dddd" "")
  run bash "$SCRIPT" "$VALUES"
  rm -f "$VALUES"
  [ "$status" -eq 0 ]
  [[ "$output" == *"aaaa-bbbb-cccc-dddd"* ]]
}

@test "INFO lines are prefixed with INFO:" {
  VALUES=$(create_values_file "aaaa-bbbb-cccc-dddd" "")
  run bash "$SCRIPT" "$VALUES"
  rm -f "$VALUES"
  [ "$status" -eq 0 ]
  [[ "$output" == *"INFO:"* ]]
}
