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
# The real catalogue and its render must be untouched at the end, whatever else is in mcp/.
REAL_SUMS="$(cksum "$ROOT/mcp/catalogue.json" "$ROOT/mcp/managed-settings.json")"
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

# ---------------------------------------------------------------------------------------
# list, install, versions, repin. A fake claude logs its argv, a fake curl answers from
# fixtures, and CLAUDE_CONFIG_FILE points at a fake ~/.claude.json: no network, no real CLI.
# ---------------------------------------------------------------------------------------
CLAUDE_LOG="$TMP/claude.log"
export CLAUDE_LOG
export CLAUDE_CONFIG_FILE="$TMP/claude.json"
export CURL_FIXTURES="$TMP/fixtures"
mkdir -p "$CURL_FIXTURES"
cat >"$TMP/bin/claude" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$CLAUDE_LOG"
printf '<%s>' "$@" >>"$CLAUDE_LOG.argv"
printf '\n' >>"$CLAUDE_LOG.argv"
SH
cat >"$TMP/bin/curl" <<'SH'
#!/usr/bin/env bash
url="${*: -1}"
file="$CURL_FIXTURES/$(printf '%s' "$url" | tr '/:@' '___')"
[[ -f "$file" ]] || exit 22
cat "$file"
SH
chmod +x "$TMP/bin/claude" "$TMP/bin/curl"

fixture() { # <url> <json>
  printf '%s\n' "$2" >"$CURL_FIXTURES/$(printf '%s' "$1" | tr '/:@' '___')"
}
fixture https://registry.npmjs.org/@playwright/mcp '{"dist-tags":{"latest":"0.0.90"}}'
fixture https://registry.npmjs.org/@upstash/context7-mcp '{"dist-tags":{"latest":"4.9.1"}}'
fixture https://pypi.org/pypi/mcp-server-fetch/json '{"info":{"version":"2026.12.1"}}'
# The other registry URLs are absent: curl fails for them, which is the "unknown" case.

write_config() {
  printf '%s\n' "$1" >"$CLAUDE_CONFIG_FILE"
}
claude_calls() {
  [[ -f "$CLAUDE_LOG" ]] && cat "$CLAUDE_LOG" || true
}
reset_claude() {
  rm -f "$CLAUDE_LOG" "$CLAUDE_LOG.argv"
}

# These checks run against a temporary copy of the repository whose catalogue carries FIXED
# pins, so a real `script/mcp repin` (which moves the live pins) cannot turn them red, and
# repin never edits the working tree.
REPO="$TMP/repo"
rm -rf "$REPO"
mkdir -p "$REPO"
cp -R "$ROOT/script" "$ROOT/tests" "$ROOT/mcp" "$REPO/"
CAT="$REPO/mcp/catalogue.json"
RENDER="$REPO/mcp/managed-settings.json"
for pin in playwright=0.0.86 context7=4.9.1 fetch=2026.11.27 git=2026.11.27 sequential-thinking=2.2.0 slack=1.3.0 chrome-devtools=1.11.0; do
  python3 "$REPO/script/lib/mcp_catalogue.py" set-version "$CAT" "${pin%%=*}" "${pin#*=}"
done
python3 "$REPO/script/lib/mcp_catalogue.py" render-policy "$CAT" >"$RENDER"
bash "$REPO/tests/mcp-policy.sh" >/dev/null || fail 'the fixture catalogue fails tests/mcp-policy.sh'
MCP="$REPO/script/mcp"
FIXED_RENDER="$TMP/fixed-render.json"
cp "$RENDER" "$FIXED_RENDER"

# list
reset_policy
write_config '{"mcpServers":{"atlassian":{"type":"http","url":"https://mcp.atlassian.com/v2/mcp"},"slack":{"type":"stdio","command":"npx","args":["-y","slack-mcp-server@1.3.0"]},"git":{"type":"stdio","command":"uvx","args":["mcp-server-git@0.0.1"]}}}'
write_local "$GOOD"
list_out="$("$MCP" list)"
[[ "$(sed -n 1p <<<"$list_out")" == $'NAME\tSOURCE\tORIGIN\tENTRY\tREGISTERED' ]] || fail 'list header is wrong'
((($(wc -l <<<"$list_out")) == 21)) || fail "list expected a header, 19 catalogue rows and 1 local row, got $(wc -l <<<"$list_out") lines"
grep -qE $'^playwright\tuser\tcatalogue\tnpx -y @playwright/mcp@0.0.86\tno$' <<<"$list_out" || fail 'list: playwright should be registered no'
grep -qE $'^atlassian\tuser\tcatalogue\thttps://mcp.atlassian.com/v2/mcp\tyes$' <<<"$list_out" || fail 'list: atlassian should be yes'
grep -qE $'^slack\tuser\tcatalogue\t.*\tyes$' <<<"$list_out" || fail 'list: slack should be yes'
grep -qE $'^git\tuser\tcatalogue\t.*\tdiffers$' <<<"$list_out" || fail 'list: git should be differs'
grep -qE $'^gmail\tconnector\tcatalogue\t.*\t-$' <<<"$list_out" || fail 'list: gmail should be -'
grep -qE $'^bi-toolbox\tuser\tlocal\thttp://127.0.0.1:5055/mcp\tno$' <<<"$list_out" || fail 'list: the local row is wrong'
write_config '{"mcpServers":{"atlassian":{"type":"http","url":"https://other.example/mcp"}}}'
grep -qE $'^atlassian\t.*\tdiffers$' <<<"$("$MCP" list)" || fail 'list: atlassian with another URL should be differs'
rm -f "$CLAUDE_CONFIG_FILE"
grep -qE $'^playwright\t.*\tno$' <<<"$("$MCP" list)" || fail 'list without a config file should say no'
rm -f "$MCP_LOCAL_FILE"

# install: refused while the policy is not installed, and claude is never called
reset_policy
reset_claude
expect_failure 'playwright is not in the installed policy; run script/mcp policy apply first.' "$MCP" install playwright
[[ -z "$(claude_calls)" ]] || fail 'install called claude although the policy is not installed'

"$MCP" policy apply >/dev/null
[[ -f "$MANAGED" ]] || fail 'policy apply did not install the fixture policy'
# Not installable here
expect_failure 'gmail is brought by claude.ai; there is nothing to install.' "$MCP" install gmail
expect_failure 'chrome-devtools is brought by its plugin; there is nothing to install.' "$MCP" install chrome-devtools
expect_failure "context7-remote is brought by a project's .mcp.json; there is nothing to install." "$MCP" install context7-remote
expect_failure 'Unknown MCP server: nonesuch' "$MCP" install nonesuch
[[ -z "$(claude_calls)" ]] || fail 'install called claude for a name it cannot install'

# a fresh registration
rm -f "$CLAUDE_CONFIG_FILE"
"$MCP" install playwright >/dev/null
[[ "$(claude_calls)" == 'mcp add -s user playwright -- npx -y @playwright/mcp@0.0.86' ]] || fail "install playwright ran: $(claude_calls)"
# a URL entry
reset_claude
"$MCP" install atlassian >/dev/null
[[ "$(claude_calls)" == 'mcp add --transport http -s user atlassian https://mcp.atlassian.com/v2/mcp' ]] || fail "install atlassian ran: $(claude_calls)"
# registered with another command: remove, then add
reset_claude
write_config '{"mcpServers":{"playwright":{"type":"stdio","command":"npx","args":["-y","@playwright/mcp@0.0.1"]}}}'
"$MCP" install playwright >/dev/null
[[ "$(claude_calls)" == $'mcp remove -s user playwright\nmcp add -s user playwright -- npx -y @playwright/mcp@0.0.86' ]] || fail "install over a different registration ran: $(claude_calls)"
# already equal: no call
reset_claude
write_config '{"mcpServers":{"playwright":{"type":"stdio","command":"npx","args":["-y","@playwright/mcp@0.0.86"]}}}'
"$MCP" install playwright >/dev/null
[[ -z "$(claude_calls)" ]] || fail 'install called claude although the registration is equal'
# a policy that lacks the entry refuses it by content, not by name
reset_claude
python3 - "$MANAGED" <<'PY'
import sys

path = sys.argv[1]
text = open(path).read()
open(path, "w").write(text.replace("@playwright/mcp@0.0.86", "@playwright/mcp@0.0.1"))
PY
expect_failure 'playwright is not in the installed policy' "$MCP" install playwright
[[ -z "$(claude_calls)" ]] || fail 'install called claude although the installed policy lacks the entry'
"$MCP" policy apply >/dev/null

# --all installs the user-source entries only; a local entry needs the drop-in
reset_claude
rm -f "$CLAUDE_CONFIG_FILE"
"$MCP" install --all >/dev/null
adds="$(grep -c '^mcp add ' <<<"$(claude_calls)")"
((adds == 7)) || fail "install --all expected 7 adds (the user-source catalogue entries), got $adds"
[[ "$(claude_calls)" != *gmail* ]] || fail 'install --all touched a connector'
reset_claude
write_local "$GOOD"
expect_failure 'bi-toolbox is not in the installed policy' "$MCP" install bi-toolbox
"$MCP" policy apply >/dev/null
"$MCP" install bi-toolbox >/dev/null
[[ "$(claude_calls)" == 'mcp add --transport http -s user bi-toolbox http://127.0.0.1:5055/mcp' ]] || fail "install of a local entry ran: $(claude_calls)"
reset_claude
rm -f "$CLAUDE_CONFIG_FILE"
"$MCP" install --all >/dev/null
[[ "$(claude_calls)" == *bi-toolbox* ]] || fail 'install --all skipped the local entry'
rm -f "$MCP_LOCAL_FILE"
"$MCP" policy apply >/dev/null

# versions
write_local "$GOOD"
ver_out="$("$MCP" versions)"
grep -qxF 'behind   playwright 0.0.86 -> 0.0.90' <<<"$ver_out" || fail "versions: playwright is behind: $ver_out"
grep -qxF 'current  context7 4.9.1' <<<"$ver_out" || fail 'versions: context7 is current'
grep -qxF 'behind   fetch 2026.11.27 -> 2026.12.1' <<<"$ver_out" || fail 'versions: fetch is behind (PyPI)'
grep -qxF 'unknown  git 2026.11.27 (registry unreachable)' <<<"$ver_out" || fail 'versions: git is unknown'
grep -qxF 'no pin   atlassian (url)' <<<"$ver_out" || fail 'versions: atlassian has no pin'
grep -q '^unknown  chrome-devtools 1.11.0 (registry unreachable) (pin follows the plugin)$' <<<"$ver_out" || fail "versions: chrome-devtools suffix: $(grep chrome <<<"$ver_out")"
grep -qxF 'no pin   github (url) (pin follows the plugin)' <<<"$ver_out" || fail 'versions: a plugin URL entry'
grep -qxF 'no pin   bi-toolbox (url)' <<<"$ver_out" || fail 'versions: the local entry'
fixture https://registry.npmjs.org/chrome-devtools-mcp '{"dist-tags":{"latest":"1.11.0"}}'
grep -qxF 'current  chrome-devtools 1.11.0 (pin follows the plugin)' <<<"$("$MCP" versions)" || fail 'versions: chrome-devtools current line'
rm -f "$MCP_LOCAL_FILE"

# repin, against the same temporary copy
RMCP="$REPO/script/mcp"
before="$(cat "$CAT")"

"$RMCP" repin --dry-run playwright >"$TMP/dry.out"
grep -q 'playwright 0.0.86 -> 0.0.90' "$TMP/dry.out" || fail 'repin --dry-run does not show the change'
[[ "$(cat "$CAT")" == "$before" ]] || fail 'repin --dry-run changed the catalogue'
cmp -s "$RENDER" "$FIXED_RENDER" || fail 'repin --dry-run changed the render'

"$RMCP" repin playwright >"$TMP/repin.out"
grep -qF '"@playwright/mcp@0.0.90"' "$CAT" || fail 'repin did not rewrite the playwright pin'
# Parsed JSON, not bash pattern substitution (its escaping differs between bash versions):
# the repinned catalogue is the original with exactly one argument changed.
printf '%s\n' "$before" >"$TMP/cat.original"
python3 - "$TMP/cat.original" "$CAT" <<'PY' || fail 'repin changed more than the playwright version'
import json
import sys

old = json.load(open(sys.argv[1]))
new = json.load(open(sys.argv[2]))
for entry in old:
    if entry["name"] == "playwright":
        entry["command"] = [a.replace("@playwright/mcp@0.0.86", "@playwright/mcp@0.0.90") for a in entry["command"]]
if old != new or new[9]["command"][-1] != "@playwright/mcp@0.0.90":
    sys.exit(1)
PY
diff <(python3 "$REPO/script/lib/mcp_catalogue.py" canonical "$CAT") "$CAT" >/dev/null || fail 'the repinned catalogue is not canonical'
diff <(python3 "$REPO/script/lib/mcp_catalogue.py" render-policy "$CAT") "$RENDER" >/dev/null || fail 'repin did not re-render managed-settings.json'
grep -qxF 'Make the same change in setup-dev-win (mcp\catalogue.json) and setup-dev-linux-wsl (mcp/catalogue.json):' "$TMP/repin.out" || fail 'repin footer is missing'
grep -qxF '  playwright 0.0.86 -> 0.0.90' "$TMP/repin.out" || fail 'repin footer line is missing'
grep -qxF 'Next: commit, then script/mcp policy apply && script/mcp install playwright' "$TMP/repin.out" || fail 'repin Next line is missing'

# a scoped package keeps its scope; here the registry says it is already current
fixture https://registry.npmjs.org/@upstash/context7-mcp '{"dist-tags":{"latest":"4.10.0"}}'
"$RMCP" repin context7 >/dev/null
grep -qF '"@upstash/context7-mcp@4.10.0"' "$CAT" || fail 'repin mangled the scoped package'
[[ "$(cksum "$ROOT/mcp/catalogue.json" "$ROOT/mcp/managed-settings.json")" == "$REAL_SUMS" ]] || fail 'the real mcp/ files were modified by a repin test'

# refusals
expect_failure "chrome-devtools's pin follows its plugin" "$RMCP" repin chrome-devtools
expect_failure 'atlassian has no version to pin' "$RMCP" repin atlassian
expect_failure 'Unknown MCP server: nonesuch' "$RMCP" repin nonesuch
write_local '[ { "name": "mine", "command": ["uvx", "tool@1.0"] } ]'
expect_failure "mine is machine-local; edit $MCP_LOCAL_FILE" "$RMCP" repin mine
rm -f "$MCP_LOCAL_FILE"
# a registry that cannot be reached refuses rather than guessing
expect_failure 'git' "$RMCP" repin git
# --all covers the catalogue npx and uvx entries only
"$RMCP" repin --all --dry-run >"$TMP/all.out"
grep -q '^  fetch 2026.11.27 -> 2026.12.1$' "$TMP/all.out" || fail 'repin --all missed fetch'

# An argument with a space stays one argument: registered whole, and compared as a list.
SPACED='[ { "name": "spaced", "command": ["node", "/Users/x/My Projects/s.js"] } ]'
reset_claude
write_local "$SPACED"
"$MCP" policy apply >/dev/null
rm -f "$CLAUDE_CONFIG_FILE"
"$MCP" install spaced >/dev/null
[[ "$(cat "$CLAUDE_LOG.argv")" == '<mcp><add><-s><user><spaced><--><node></Users/x/My Projects/s.js>' ]] || fail "install split an argument: $(cat "$CLAUDE_LOG.argv")"
write_config '{"mcpServers":{"spaced":{"type":"stdio","command":"node","args":["/Users/x/My Projects/s.js"]}}}'
grep -qE $'^spaced\t.*\tyes$' <<<"$("$MCP" list)" || fail 'list: a registered spaced argument should be yes'
reset_claude
"$MCP" install spaced >/dev/null
[[ -z "$(claude_calls)" ]] || fail 'install re-registered an equal command with a space'
write_config '{"mcpServers":{"spaced":{"type":"stdio","command":"node","args":["/Users/x/My","Projects/s.js"]}}}'
grep -qE $'^spaced\t.*\tdiffers$' <<<"$("$MCP" list)" || fail 'list: a re-split command must be differs, not yes'
# A control character in an argument is refused by the validator.
write_local '[ { "name": "tabby", "command": ["node", "a\tb"] } ]'
expect_failure 'control characters' "$MCP" policy dry-run
rm -f "$MCP_LOCAL_FILE"
"$MCP" policy apply >/dev/null

# repin failure paths restore both files byte for byte.
cp "$CAT" "$TMP/cat.before"
cp "$RENDER" "$TMP/render.before"
cp "$REPO/tests/mcp-policy.sh" "$TMP/policy-test.orig"
printf '#!/usr/bin/env bash\nexit 1\n' >"$REPO/tests/mcp-policy.sh"
fixture https://registry.npmjs.org/@playwright/mcp '{"dist-tags":{"latest":"0.0.91"}}'
expect_failure 'were restored' "$RMCP" repin playwright
cmp -s "$CAT" "$TMP/cat.before" || fail 'a failed validation left the catalogue repinned'
cmp -s "$RENDER" "$TMP/render.before" || fail 'a failed validation left the render changed'
[[ ! -e "$RENDER.new" ]] || fail 'repin left a temporary render behind'
cp "$TMP/policy-test.orig" "$REPO/tests/mcp-policy.sh"
# set-version fails for the second name, after the first was already rewritten.
cat >"$TMP/failbin/python3" <<SH
#!/usr/bin/env bash
if [[ "\$*" == *set-version*fetch* ]]; then exit 3; fi
exec "$REAL_PY" "\$@"
SH
status=0
out="$(PATH="$TMP/failbin:$PATH" "$RMCP" repin playwright fetch 2>&1)" || status=$?
((status != 0)) || fail 'repin succeeded although a set-version failed'
[[ "$out" == *'were restored'* ]] || fail "repin did not report the restore: $out"
cmp -s "$CAT" "$TMP/cat.before" || fail 'a failed set-version left a half-repinned catalogue'
cmp -s "$RENDER" "$TMP/render.before" || fail 'a failed set-version changed the render'

echo 'MCP command checks passed.'
