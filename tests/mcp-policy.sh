#!/usr/bin/env bash
# Validate the declared MCP policy.
#
# An MCP server is arbitrary code with tool access. These checks are what stop
# the policy file from looking like enforcement while providing none.
set -Eeuo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

POLICY="$ROOT/mcp/managed-settings.json"
LOCK="$ROOT/mcp/toolhive.lock"

[[ -f "$POLICY" ]] || {
  echo "Missing $POLICY" >&2
  exit 1
}

# Held in a variable rather than piped straight in, so the same validator can also be run
# against a fixture below. See the self-test after the real check for why that matters.
VALIDATOR="$(
  cat <<'PY'
import json
import sys

# The URL and command rules are imported from the catalogue module, not copied, so the
# catalogue, the local file and this policy check cannot drift apart. Only the policy-level
# rules live here.
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[2])
from mcp_catalogue import command_problems, url_problems  # noqa: E402

path = sys.argv[1]
with open(path) as handle:
    policy = json.load(handle)

errors = []

# ADR-061: the allowlist is deliberately a soft one. Entries in user, project and local
# settings merge into it, which is how a project allows its own server. The value must be
# written out as false: true would contradict the decision and silently block every
# project entry, and a missing key leaves the choice unstated.
if policy.get("allowManagedMcpServersOnly") is not False:
    errors.append("allowManagedMcpServersOnly must be false, written out (ADR-061)")

allowed = policy.get("allowedMcpServers")
if not isinstance(allowed, list):
    errors.append("allowedMcpServers must be a list; unset means every server is permitted")
    allowed = []

if not isinstance(policy.get("deniedMcpServers", []), list):
    errors.append("deniedMcpServers must be a list")

for index, entry in enumerate(allowed):
    where = f"allowedMcpServers[{index}]"
    if not isinstance(entry, dict) or len(entry) != 1:
        errors.append(f"{where}: each entry must be an object with exactly one key")
        continue
    key, value = next(iter(entry.items()))

    # The documentation is explicit that serverName is not a security control:
    # the name is a label the user assigns, so any server can be called
    # "github". Allowing one here would give false assurance.
    if key == "serverName":
        errors.append(
            f"{where}: serverName is not a security control; use serverCommand or serverUrl"
        )
        continue
    if key not in ("serverCommand", "serverUrl"):
        errors.append(f"{where}: unknown key {key!r}")
        continue

    # url_problems refuses a wildcard anywhere (scheme, host, port or path: each widens the
    # entry past the one endpoint that was reviewed), userinfo, a scheme other than http or
    # https, and plaintext http off loopback. command_problems requires every resolver
    # package spec, including a --package/-p/--from value, to carry an explicit version:
    # serverCommand matches argument for argument, so a pinned entry refuses every unpinned
    # variant.
    if key == "serverUrl":
        found = url_problems(value, local=False)
    else:
        found = command_problems(value)
    errors += [f"{where}: {problem}" for problem in found]

if errors:
    print(f"{path}: policy validation failed", file=sys.stderr)
    for error in errors:
        print(f"  - {error}", file=sys.stderr)
    raise SystemExit(1)

print(f"MCP policy: OK ({len(allowed)} allowed, "
      f"{len(policy.get('deniedMcpServers', []))} denied)")
PY
)"

# -B: importing the module must not leave a __pycache__ in script/lib.
run_validator() { # <policy file>
  python3 -B -c "$VALIDATOR" "$1" "$ROOT/script/lib"
}

run_validator "$POLICY"

# Prove the validator actually validates.
#
# mcp/managed-settings.json once declared "allowedMcpServers": [] — the deliberate
# fail-closed state. It now has six entries, so the loop does run; this fixture is what keeps
# the rules exercised if it is ever emptied again, because an empty list means the loop above
# never executes,
# so this test printed "OK (0 allowed, 0 denied)" while the serverName rejection, the
# npx/uvx pinning rule, the plaintext-http check and the wildcard-port check had not run at
# all — the ADR-029 controls AGENTS.md calls a source of truth were untested by
# construction, and an accidental emptying of the array was indistinguishable from the
# intended state.
#
# A non-empty floor would be the wrong fix, because empty is legitimate here. Running the
# validator against a fixture that MUST be rejected exercises the rules whatever the real
# file contains.
fixture="$(mktemp)"
trap 'rm -f "$fixture"' EXIT
# serverCommand is a LIST here on purpose. Given a string it trips "must be a non-empty
# list of strings" and never reaches the resolver-pinning rule, so the ADR-006 check — the
# one that stops `npx …@latest` fetching whatever upstream publishes today — would have
# stayed unexercised by a fixture that still looked comprehensive.
cat >"$fixture" <<'JSON'
{
  "allowManagedMcpServersOnly": false,
  "allowedMcpServers": [
    { "serverName": "github" },
    { "serverUrl": "http://example.com/mcp" },
    { "serverUrl": "https://127.0.0.1:*/mcp" },
    { "serverCommand": ["npx", "@modelcontextprotocol/server-github@latest"] },
    { "serverCommand": ["uvx", "some-tool"] },
    { "unknownKey": "x" }
  ]
}
JSON
if run_validator "$fixture" >/dev/null 2>&1; then
  echo 'The MCP validator accepted a policy it must reject.' >&2
  echo 'The fixture contains a serverName entry, a plaintext http URL, a wildcard' >&2
  echo 'port, two unpinned resolver specs and an unknown key. If this passes, the' >&2
  echo 'checks are not running and the real policy is unverified too.' >&2
  exit 1
fi

# The wildcard rule, one bad entry per run. The fixture above already fails for several other
# reasons, so it cannot show that this rule fires: each of these has exactly one defect, and
# a pass would mean a `*` in a non-loopback serverUrl is accepted.
for bad_url in 'https://*.atlassian.com/*' 'https://mcp.atlassian.com/*'; do
  printf '{"allowManagedMcpServersOnly": false, "allowedMcpServers": [{"serverUrl": "%s"}], "deniedMcpServers": []}\n' \
    "$bad_url" >"$fixture"
  if wildcard_err="$(run_validator "$fixture" 2>&1 >/dev/null)"; then
    echo "The MCP validator accepted a wildcard serverUrl: $bad_url" >&2
    exit 1
  fi
  grep -qF 'wildcard' <<<"$wildcard_err" || {
    echo "The MCP validator rejected $bad_url, but not for being a wildcard:" >&2
    echo "$wildcard_err" >&2
    exit 1
  }
done

# The soft-allowlist rule (ADR-061), one defect each: the flag set to true, and the flag
# missing. Either would pass every entry check above, so only this shows the rule fires.
for flag in '"allowManagedMcpServersOnly": true, ' ''; do
  printf '{%s"allowedMcpServers": [{"serverUrl": "https://mcp.atlassian.com/v2/mcp"}], "deniedMcpServers": []}\n' \
    "$flag" >"$fixture"
  if flag_err="$(run_validator "$fixture" 2>&1 >/dev/null)"; then
    echo "The MCP validator accepted a policy whose allowManagedMcpServersOnly is not false: {$flag...}" >&2
    exit 1
  fi
  grep -qF 'allowManagedMcpServersOnly must be false' <<<"$flag_err" || {
    echo "The MCP validator rejected the flag fixture, but not for the flag:" >&2
    echo "$flag_err" >&2
    exit 1
  }
done

# The plaintext-http rule, one defect: an http URL on the real host, nothing else wrong.
printf '{"allowManagedMcpServersOnly": false, "allowedMcpServers": [{"serverUrl": "http://mcp.atlassian.com/v2/mcp"}], "deniedMcpServers": []}\n' >"$fixture"
if http_err="$(run_validator "$fixture" 2>&1 >/dev/null)"; then
  echo "The MCP validator accepted a plaintext http serverUrl." >&2
  exit 1
fi
grep -qF 'plaintext http' <<<"$http_err" || {
  echo "The MCP validator rejected the http serverUrl, but not for being plaintext http:" >&2
  echo "$http_err" >&2
  exit 1
}

# Atlassian is allowed by URL, exactly, and without the mcp-remote bridge (see ADR-059).
python3 - "$POLICY" <<'PY'
import json
import sys

policy = json.load(open(sys.argv[1]))
entry = policy["allowedMcpServers"][4]
if entry != {"serverUrl": "https://mcp.atlassian.com/v2/mcp"}:
    sys.exit(f"allowedMcpServers[4] must be the Atlassian v2 serverUrl, got {entry!r}")
PY
if grep -q 'mcp-remote' "$POLICY"; then
  echo "$POLICY still names mcp-remote; Atlassian is allowed by serverUrl." >&2
  exit 1
fi

# The named catalogue is the source; the managed policy is its committed render. A hand edit
# to either one is drift, so the render must reproduce the committed file byte for byte.
CATALOGUE="$ROOT/mcp/catalogue.json"
CAT_PY="$ROOT/script/lib/mcp_catalogue.py"
[[ -f "$CATALOGUE" ]] || {
  echo "Missing $CATALOGUE" >&2
  exit 1
}
python3 "$CAT_PY" validate "$CATALOGUE"
if ! diff <(python3 "$CAT_PY" render-policy "$CATALOGUE") "$POLICY" >/dev/null; then
  echo "$POLICY differs from the render of $CATALOGUE." >&2
  echo "Edit the catalogue, then: python3 script/lib/mcp_catalogue.py render-policy mcp/catalogue.json > mcp/managed-settings.json" >&2
  exit 1
fi
if ! diff <(python3 "$CAT_PY" canonical "$CATALOGUE") "$CATALOGUE" >/dev/null; then
  echo "$CATALOGUE is not in the canonical formatting (python3 $CAT_PY canonical)." >&2
  exit 1
fi
expected_names='context7 fetch git sequential-thinking atlassian slack context7-remote context7-plugin chrome-devtools playwright github gmail google-calendar google-drive google-docs google-sheets google-slides excalidraw claude-docs'
actual_names="$(python3 "$CAT_PY" rows "$CATALOGUE" | cut -f1 | tr '\n' ' ')"
[[ "$actual_names" == "$expected_names " ]] || {
  echo "The catalogue names are not the expected 19, in order: $actual_names" >&2
  exit 1
}
playwright_row="$(python3 "$CAT_PY" rows "$CATALOGUE" | grep '^playwright	')"
# The version is whatever the catalogue pins now: `script/mcp repin` moves it, and this check
# must keep passing afterwards.
tab=$'\t'
row_re="^playwright${tab}user${tab}command${tab}npx -y @playwright/mcp@([0-9][0-9A-Za-z.+_-]*)${tab}npm${tab}@playwright/mcp${tab}([0-9][0-9A-Za-z.+_-]*)${tab}catalogue$"
[[ "$playwright_row" =~ $row_re && "${BASH_REMATCH[1]}" == "${BASH_REMATCH[2]}" ]] || {
  echo "Unexpected rows output for playwright: $playwright_row" >&2
  exit 1
}

# One defect per fixture, each refused with its word in the message.
expect_refused() { # <word> <json>
  local word="$1" body="$2" err
  printf '%s\n' "$body" >"$fixture"
  if err="$(python3 "$CAT_PY" validate "$fixture" 2>&1 >/dev/null)"; then
    echo "The catalogue validator accepted a ${word} defect: $body" >&2
    exit 1
  fi
  grep -qF -- "$word" <<<"$err" || {
    echo "The catalogue validator refused $body, but not for '$word':" >&2
    echo "$err" >&2
    exit 1
  }
}
good='{ "name": "a", "source": "user", "command": ["npx", "-y", "pkg@1.0.0"] }'
expect_refused duplicate "[$good, $good]"
expect_refused name '[{ "name": "Bad_Name", "source": "user", "command": ["npx", "-y", "pkg@1.0.0"] }]'
expect_refused source '[{ "name": "a", "source": "cli", "command": ["npx", "-y", "pkg@1.0.0"] }]'
expect_refused connector '[{ "name": "a", "source": "connector", "command": ["npx", "-y", "pkg@1.0.0"] }]'
expect_refused keys '[{ "name": "a", "source": "user", "command": ["npx", "-y", "pkg@1.0.0"], "url": "https://x.example/mcp" }]'
expect_refused unpinned '[{ "name": "a", "source": "user", "command": ["npx", "-y", "pkg@latest"] }]'
expect_refused wildcard '[{ "name": "a", "source": "user", "url": "https://*.example.com/mcp" }]'
expect_refused plaintext '[{ "name": "a", "source": "user", "url": "http://example.com/mcp" }]'
expect_refused wildcard '[{ "name": "a", "source": "user", "url": "http://127.0.0.1:*/mcp" }]'

# The local file: source may be omitted, a catalogue name is refused, and a loopback http
# url needs an explicit numeric port.
printf '%s\n' '[{ "name": "mine", "command": ["uvx", "tool@1.0"] }, { "name": "loop", "url": "http://127.0.0.1:8080/mcp" }]' >"$fixture"
python3 "$CAT_PY" validate "$fixture" --local --catalogue "$CATALOGUE"
printf '%s\n' '[{ "name": "fetch", "command": ["uvx", "tool@1.0"] }]' >"$fixture"
if python3 "$CAT_PY" validate "$fixture" --local --catalogue "$CATALOGUE" >/dev/null 2>&1; then
  echo 'A local entry named like a catalogue entry was accepted.' >&2
  exit 1
fi
printf '%s\n' '[{ "name": "loop", "url": "http://localhost/mcp" }]' >"$fixture"
if python3 "$CAT_PY" validate "$fixture" --local --catalogue "$CATALOGUE" >/dev/null 2>&1; then
  echo 'A loopback http url without a port was accepted.' >&2
  exit 1
fi

# Each bypass below was accepted by at least one of the three validators (catalogue, local
# file, policy). Every one must be refused by all three, for its own reason. One process runs
# them all: this file runs inside every `script/mcp policy apply`, so it stays fast.
VALIDATOR="$VALIDATOR" python3 -B - "$ROOT/script/lib" "$CATALOGUE" "$fixture" <<'PY'
import contextlib
import io
import json
import os
import sys

lib, catalogue, fixture = sys.argv[1:4]
sys.path.insert(0, lib)
import mcp_catalogue as m  # noqa: E402

reserved = m.reserved_names(catalogue)
validator = compile(os.environ["VALIDATOR"], "<policy validator>", "exec")
CASES = [
    # userinfo: everything before '@' is a username, so the host is what follows it.
    ("userinfo", "url", "https://localhost:1@*/mcp"),
    ("userinfo", "url", "http://127.0.0.1:5055@evil.example/mcp"),
    # A wildcard anywhere, loopback included: it matches https://127.0.0.1:443@attacker.example/.
    ("wildcard", "url", "https://127.0.0.1:443*/mcp"),
    ("wildcard", "url", "http://127.0.0.1:5055/*"),
    # The scheme is literally http or https; a wildcard scheme also escaped the port rule.
    ("scheme", "url", "*://localhost/mcp"),
    ("scheme", "url", "HTTPS://mcp.example.com/mcp"),
    ("port", "url", "https://mcp.example.com:44x/mcp"),
    # A value-taking resolver flag names a package too, and it must be pinned (ADR-006).
    ("--package 'evil' is unpinned", "command", ["npx", "-y", "--package=evil", "safe@1.0"]),
    ("--package 'evil' is unpinned", "command", ["npx", "-y", "--package", "evil", "safe@1.0"]),
    ("-p 'evil' is unpinned", "command", ["npx", "-p", "evil", "safe@1.0"]),
    ("-p 'evil' is unpinned", "command", ["npx", "-p=evil", "safe@1.0"]),
    ("--from 'evil' is unpinned", "command", ["uvx", "--from", "evil", "safe@1.0"]),
    ("--from 'evil' is unpinned", "command", ["uvx", "--from=evil", "safe@1.0"]),
    ("--package names no value", "command", ["npx", "-y", "--package"]),
    # Any other flag before the package spec can run unpinned code (ADR-060): fail closed.
    ("uvx flag --with is not allowed before the package spec", "command", ["uvx", "--with=evil", "safe@1.0"]),
    ("uvx flag --with is not allowed before the package spec", "command", ["uvx", "--with", "evil@1", "safe"]),
    ("npx flag --registry is not allowed before the package spec", "command",
     ["npx", "-y", "--registry=https://evil.example", "safe@1.0"]),
    ("npx flag --registry is not allowed before the package spec", "command",
     ["npx", "--registry", "https://evil.example", "safe@1.0"]),
    ("uvx flag --with-requirements is not allowed before the package spec", "command",
     ["uvx", "--with-requirements", "r.txt", "safe@1.0"]),
]


def policy_errors(key, value):
    """The policy validator's stderr when it refuses, None when it accepts."""
    with open(fixture, "w") as handle:
        json.dump({"allowManagedMcpServersOnly": False, "allowedMcpServers": [{key: value}],
                   "deniedMcpServers": []}, handle)
    err = io.StringIO()
    saved, sys.argv = sys.argv, ["-c", fixture, lib]
    code = 0
    try:
        with contextlib.redirect_stderr(err), contextlib.redirect_stdout(io.StringIO()):
            exec(validator, {"__name__": "__main__"})
    except SystemExit as stop:
        code = stop.code
    finally:
        sys.argv = saved
    return None if code in (None, 0) else err.getvalue()


failed = []
for reason, kind, value in CASES:
    found = {
        "catalogue": "\n".join(p for _, p in m.validate_data([{"name": "a", "source": "user", kind: value}])),
        "local": "\n".join(p for _, p in m.validate_data([{"name": "mine", kind: value}], True, reserved)),
        "policy": policy_errors("serverUrl" if kind == "url" else "serverCommand", value),
    }
    for where, text in found.items():
        if not text:
            failed.append(f"the {where} validator accepted {value!r}")
        elif reason not in text:
            failed.append(f"the {where} validator refused {value!r}, but not for {reason!r}: {text}")
if failed:
    sys.exit("\n".join(failed))
PY
# ...and a pinned value is accepted.
printf '%s\n' '[{ "name": "a", "source": "user", "command": ["npx", "-y", "--package=evil@1.0", "safe@1.0"] }]' >"$fixture"
python3 "$CAT_PY" validate "$fixture" || {
  echo 'A pinned --package value was refused.' >&2
  exit 1
}
# ...flags after the package spec belong to the server, and -y/--yes/-q/--quiet are allowed before it.
printf '%s\n' '[{ "name": "a", "source": "user", "command": ["npx", "-y", "--package=@scope/x@1.2.3", "x@1.0.0"] }, { "name": "b", "source": "user", "command": ["npx", "--yes", "-q", "pkg@1.0.0", "--port", "3000"] }]' >"$fixture"
python3 "$CAT_PY" validate "$fixture" || {
  echo 'An allowed flag before or after the package spec was refused.' >&2
  exit 1
}

# A malformed name or an unreadable catalogue is a clean refusal, never a traceback.
expect_refused name '[{ "name": ["a"], "source": "user", "command": ["npx", "-y", "pkg@1.0.0"] }]'
expect_refused name '[{ "source": "user", "command": ["npx", "-y", "pkg@1.0.0"] }, { "source": "user", "command": ["npx", "-y", "pkg@1.0.0"] }]'
printf '%s\n' '[{ "name": ["a"], "command": ["uvx", "tool@1.0"] }]' >"$fixture"
if err="$(python3 "$CAT_PY" validate "$fixture" --local --catalogue "$CATALOGUE" 2>&1 >/dev/null)"; then
  echo 'A local entry with a list name was accepted.' >&2
  exit 1
fi
if grep -q Traceback <<<"$err"; then
  echo "validate crashed on a list name: $err" >&2
  exit 1
fi
printf '%s\n' '[{ "name": "mine", "command": ["uvx", "tool@1.0"] }]' >"$fixture"
if err="$(python3 "$CAT_PY" validate "$fixture" --local --catalogue "$ROOT/mcp/does-not-exist.json" 2>&1 >/dev/null)"; then
  echo 'validate --local accepted a missing catalogue.' >&2
  exit 1
fi
if grep -q Traceback <<<"$err" || ! grep -qF 'catalogue validation failed' <<<"$err"; then
  echo "validate --local on a missing catalogue did not fail cleanly: $err" >&2
  exit 1
fi

# render-dropin, and set-version touching only the version (a scoped package keeps its scope).
printf '%s\n' '[{ "name": "mine", "command": ["uvx", "tool@1.0"] }]' >"$fixture"
[[ "$(python3 "$CAT_PY" render-dropin "$fixture")" == $'{\n  "allowedMcpServers": [\n    { "serverCommand": ["uvx", "tool@1.0"] }\n  ]\n}' ]] || {
  echo 'render-dropin output changed.' >&2
  exit 1
}
copy="$(mktemp)"
cp "$CATALOGUE" "$copy"
python3 "$CAT_PY" set-version "$copy" playwright 0.0.99
current_pin="$(python3 "$CAT_PY" rows "$CATALOGUE" | awk -F'\t' '$1 == "playwright" { print $7 }')"
diff <(sed "s/@playwright\/mcp@$current_pin\"/@playwright\/mcp@0.0.99\"/" "$CATALOGUE") "$copy" >/dev/null || {
  echo 'set-version changed more than the playwright version.' >&2
  rm -f "$copy"
  exit 1
}
if python3 "$CAT_PY" set-version "$copy" atlassian 1.0 >/dev/null 2>&1; then
  echo 'set-version accepted a url entry.' >&2
  rm -f "$copy"
  exit 1
fi
rm -f "$copy"

# set-version refuses a version that is not concrete, and never touches the file when it
# refuses. Each refused value would otherwise write an unpinned or empty spec.
sv_dir="$(mktemp -d)"
cp "$CATALOGUE" "$sv_dir/catalogue.json"
for bad_version in '' latest next '*' '1.0 beta' '1@2' beta $'0.0.90\n' '0.0.90 '; do
  if err="$(python3 "$CAT_PY" set-version "$sv_dir/catalogue.json" playwright "$bad_version" 2>&1)"; then
    echo "set-version accepted the version '$bad_version'." >&2
    rm -rf "$sv_dir"
    exit 1
  fi
  if grep -q Traceback <<<"$err"; then
    echo "set-version crashed on the version '$bad_version': $err" >&2
    rm -rf "$sv_dir"
    exit 1
  fi
  cmp -s "$CATALOGUE" "$sv_dir/catalogue.json" || {
    echo "set-version changed the file while refusing '$bad_version'." >&2
    rm -rf "$sv_dir"
    exit 1
  }
done
# The validator refuses whitespace and control characters that would survive a loose `$`.
expect_refused whitespace $'[{ "name": "a", "source": "user", "command": ["npx", "-y", "pkg@1.0.0 "] }]'
expect_refused control '[{ "name": "a", "source": "user", "command": ["npx", "-y", "pkg@1.0.0\n"] }]'
expect_refused control '[{ "name": "a", "source": "user", "command": ["node", "a\tb"] }]'
# A catalogue that cannot be re-rendered is left exactly as it was, not truncated.
printf '%s\n' '[{ "name": "a", "source": "user", "command": ["npx", "-y", "pkg@1.0.0"] }, { "source": "user", "command": ["x"] }]' >"$sv_dir/broken.json"
cp "$sv_dir/broken.json" "$sv_dir/broken.orig"
if err="$(python3 "$CAT_PY" set-version "$sv_dir/broken.json" a 2.0.0 2>&1)"; then
  echo 'set-version wrote a catalogue that fails validation.' >&2
  rm -rf "$sv_dir"
  exit 1
fi
if grep -q Traceback <<<"$err"; then
  echo "set-version crashed on a broken catalogue: $err" >&2
  rm -rf "$sv_dir"
  exit 1
fi
cmp -s "$sv_dir/broken.orig" "$sv_dir/broken.json" || {
  echo 'set-version modified a catalogue it refused to write.' >&2
  rm -rf "$sv_dir"
  exit 1
}
[[ "$(find "$sv_dir" -type f | wc -l | tr -d ' ')" == 3 ]] || {
  echo 'set-version left a temporary file behind.' >&2
  rm -rf "$sv_dir"
  exit 1
}
rm -rf "$sv_dir"

# ToolHive is optional, so the lock file may legitimately be absent. When it is
# present it must be a complete pin: a version with no digest is not a pin.
if [[ ! -f "$LOCK" ]]; then
  echo 'ToolHive pin: not present (ToolHive is optional)'
  exit 0
fi
for key in version darwin_arm64; do
  grep -qE "^$key=..*" "$LOCK" || {
    echo "$LOCK: missing or empty '$key'" >&2
    exit 1
  }
done
digest="$(grep -E '^darwin_arm64=' "$LOCK" | cut -d= -f2)"
[[ "$digest" =~ ^[0-9a-f]{64}$ ]] || {
  echo "$LOCK: darwin_arm64 is not a sha256 digest: $digest" >&2
  exit 1
}

# No amd64 digest. This file REQUIRED one until the entry was found to be dead: it
# named an archive that require_supported_mac makes unreachable, because that guard
# runs before script/install-toolhive resolves an archive name. Two lock files in one
# repository were under opposite rules — tests/vm.sh:47 refuted the same key that this
# file demanded — so the demand became a refutation and they now agree.
#
# Refuted rather than merely dropped, because the release page publishes both archives
# and the obvious way to bump this file is to copy both digests across.
if grep -qE '^darwin_amd64=' "$LOCK"; then
  echo "$LOCK: darwin_amd64 is back. ADR-036 removed Intel support and" >&2
  echo 'require_supported_mac fails on x86_64, so that archive can never be' >&2
  echo 'downloaded. Pin the arm64 digest only, as vm/tart.lock does.' >&2
  exit 1
fi

echo 'ToolHive pin: OK'
