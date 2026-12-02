#!/usr/bin/env bash
# script/mcp policy: apply, verify, the machine-local drop-in, suspend and resume.
#
# Runs against a scratch policy directory (MCP_POLICY_DIR) with a fake sudo that drops
# -o/-g and runs the rest unprivileged, so it needs neither macOS nor root.
set -Eeuo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=tests/lib.sh
source "$ROOT/tests/lib.sh"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/bin"
cat >"$TMP/bin/sudo" <<'SH'
#!/usr/bin/env bash
args=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    -o | -g) shift 2 ;;
    *)
      args+=("$1")
      shift
      ;;
  esac
done
exec "${args[@]}"
SH
chmod +x "$TMP/bin/sudo"

export PATH="$TMP/bin:$PATH"
export ASSUME_YES=1
export MCP_POLICY_DIR="$TMP/policy"
export MCP_LOCAL_FILE="$TMP/local/mcp-local.json"
export XDG_CONFIG_HOME="$TMP/config"
MCP="$ROOT/script/mcp"
MANAGED="$MCP_POLICY_DIR/managed-settings.json"
DROPIN="$MCP_POLICY_DIR/managed-settings.d/50-local.json"
SUSPENDED="$MCP_POLICY_DIR/suspended"

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

# Run a command, expect a non-zero exit and require its output to contain a string.
expect_failure() {
  local needle="$1"
  shift
  local out status=0
  out="$("$@" 2>&1)" || status=$?
  ((status != 0)) || fail "expected a failure from: $*"
  [[ "$out" == *"$needle"* ]] || fail "expected '$needle' in output of: $*
$out"
}

reset_policy() {
  rm -rf "$MCP_POLICY_DIR" "$TMP/local"
}

write_local() {
  mkdir -p "$TMP/local"
  printf '%s\n' "$1" >"$MCP_LOCAL_FILE"
}

GOOD='[ { "name": "bi-toolbox", "url": "http://127.0.0.1:5055/mcp" } ]'

# No subcommand, or an unknown one, prints usage and fails.
expect_failure 'Usage: script/mcp' "$MCP"
expect_failure 'Usage: script/mcp' "$MCP" bogus
expect_failure 'Usage: script/mcp policy' "$MCP" policy bogus

# apply with no local file: the render, no drop-in.
reset_policy
"$MCP" policy apply >/dev/null
cmp -s "$MANAGED" "$ROOT/mcp/managed-settings.json" || fail 'managed file differs from the declared render'
[[ ! -e "$DROPIN" ]] || fail 'a drop-in was installed without a local file'
"$MCP" policy verify >/dev/null || fail 'verify failed after apply'

# apply with a local file installs the drop-in; deleting the file is drift; apply removes it.
write_local "$GOOD"
"$MCP" policy dry-run | grep -q '50-local.json' || fail 'dry-run does not mention the drop-in'
"$MCP" policy apply >/dev/null
python3 "$ROOT/script/lib/mcp_catalogue.py" render-dropin "$MCP_LOCAL_FILE" >"$TMP/expected-dropin"
cmp -s "$DROPIN" "$TMP/expected-dropin" || fail 'drop-in differs from render-dropin'
"$MCP" policy verify >/dev/null || fail 'verify failed with the drop-in installed'
rm -f "$MCP_LOCAL_FILE"
expect_failure '50-local.json' "$MCP" policy verify
"$MCP" policy apply >/dev/null
[[ ! -e "$DROPIN" ]] || fail 'apply did not remove the stale drop-in'
"$MCP" policy verify >/dev/null || fail 'verify failed after the drop-in was removed'

# Bad local files are refused before anything is written.
check_bad() {
  local label="$1" content="$2" needle="$3"
  reset_policy
  mkdir -p "$MCP_POLICY_DIR"
  write_local "$content"
  expect_failure "$needle" "$MCP" policy apply
  [[ -z "$(ls -A "$MCP_POLICY_DIR")" ]] || fail "$label: the policy directory was modified"
}
check_bad wildcard '[ { "name": "wild", "url": "https://example.com/*" } ]' wild
check_bad unpinned '[ { "name": "loose", "command": ["npx", "-y", "some-server"] } ]' loose
check_bad collision '[ { "name": "atlassian", "url": "https://example.com/mcp" } ]' atlassian
check_bad plaintext '[ { "name": "plain", "url": "http://example.com/mcp" } ]' plain
check_bad noport '[ { "name": "noport", "url": "http://127.0.0.1/mcp" } ]' noport

# suspend: both files move under one stamp; verify reports it; a second suspend refuses.
reset_policy
write_local "$GOOD"
"$MCP" policy apply >/dev/null
"$MCP" policy suspend >/dev/null 2>&1
[[ ! -e "$MANAGED" && ! -e "$DROPIN" ]] || fail 'suspend left a file in place'
shopt -s nullglob
moved=("$SUSPENDED"/managed-settings.json.* "$SUSPENDED"/50-local.json.*)
shopt -u nullglob
((${#moved[@]} == 2)) || fail "expected two suspended files, got ${#moved[@]}"
[[ "${moved[0]##*.}" == "${moved[1]##*.}" ]] || fail 'the suspended files carry different stamps'
[[ "${moved[0]##*.}" =~ ^[0-9]{8}T[0-9]{6}Z$ ]] || fail 'the stamp is not UTC yyyymmddThhmmssZ'
expect_failure 'Claude Code MCP policy SUSPENDED since 20' "$MCP" policy verify
expect_failure 'run script/mcp policy resume' "$MCP" policy verify
expect_failure 'already suspended' "$MCP" policy suspend

# resume installs the declared render, not the (edited) moved copy.
for file in "${moved[@]}"; do
  printf 'tampered\n' >"$file"
done
"$MCP" policy resume >/dev/null
cmp -s "$MANAGED" "$ROOT/mcp/managed-settings.json" || fail 'resume did not install the declared render'
cmp -s "$DROPIN" "$TMP/expected-dropin" || fail 'resume did not restore the drop-in from the local file'
[[ ! -e "$SUSPENDED" ]] || fail 'resume left the suspended directory'
"$MCP" policy verify >/dev/null || fail 'verify failed after resume'

# apply also clears a suspension.
"$MCP" policy suspend >/dev/null 2>&1
"$MCP" policy apply >/dev/null
[[ ! -e "$SUSPENDED" ]] || fail 'apply left the suspended directory'

# Refusals.
expect_failure 'The MCP policy is not suspended.' "$MCP" policy resume
reset_policy
expect_failure 'No MCP policy is installed; nothing to suspend.' "$MCP" policy suspend

# Nothing may call the retired script.
# This file is excluded: its pattern and message name the script it looks for.
status=0
(cd "$ROOT" && git grep -n 'script/mcp-policy' -- . ':!docs/superpowers' ':!docs/DECISIONS.md' ':!*.md' ':!tests/mcp.sh') || status=$?
((status == 1)) || fail 'the retired policy script is still referenced'

# No temporary directory survives an apply or a dry-run with a local file.
reset_policy
write_local "$GOOD"
mkdir -p "$TMP/tmpd"
TMPDIR="$TMP/tmpd" "$MCP" policy apply >/dev/null
TMPDIR="$TMP/tmpd" "$MCP" policy dry-run >/dev/null
[[ -z "$(ls -A "$TMP/tmpd")" ]] || fail 'a temporary directory was left behind'

# A failed render installs nothing and exits non-zero.
reset_policy
write_local "$GOOD"
REAL_PY="$(command -v python3)"
mkdir -p "$TMP/failbin"
cat >"$TMP/failbin/python3" <<SH
#!/usr/bin/env bash
if [[ "\$*" == *render-dropin* ]]; then exit 3; fi
exec "$REAL_PY" "\$@"
SH
chmod +x "$TMP/failbin/python3"
status=0
PATH="$TMP/failbin:$PATH" "$MCP" policy apply >/dev/null 2>&1 || status=$?
((status != 0)) || fail 'apply succeeded although the render failed'
[[ ! -e "$MANAGED" && ! -e "$DROPIN" ]] || fail 'a failed render still installed files'

echo 'MCP command checks passed.'
