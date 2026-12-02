#!/usr/bin/env python3
"""The named MCP catalogue: validate it, render the Claude Code policy from it.

mcp/catalogue.json is the source of truth. mcp/managed-settings.json is its committed
render, and tests/mcp-policy.sh fails when the two differ. The render format is byte for
byte what setup-dev-linux-wsl's script/agent-policy produces.

Standard library only: a clean macOS has a python3 shim and nothing else.

    mcp_catalogue.py validate FILE [--local --catalogue CAT]
    mcp_catalogue.py render-policy FILE
    mcp_catalogue.py render-dropin FILE
    mcp_catalogue.py canonical FILE
    mcp_catalogue.py rows FILE [--origin catalogue|local]
    mcp_catalogue.py set-version FILE NAME VERSION
"""

import argparse
import json
import re
import sys

NAME_RE = re.compile(r"^[a-z0-9][a-z0-9-]*$")
SOURCES = ("user", "plugin", "connector", "project")
# Package specs that resolve at run time rather than to a fixed version (ADR-006).
RESOLVERS = {"npx", "uvx", "pipx", "bunx", "pnpm", "dlx"}
REGISTRY = {"npx": "npm", "uvx": "pypi"}
UNPINNED = re.compile(r"@(latest|next|beta|canary|\*)$")
LOOPBACK = ("localhost", "127.0.0.1", "[::1]")


def spec_is_pinned(arg):
    """A package spec must carry an explicit version."""
    if UNPINNED.search(arg):
        return False
    # Strip a leading scope so @scope/name is not mistaken for a version.
    body = arg[1:] if arg.startswith("@") else arg
    return "@" in body


def package_spec_index(command):
    """Index of the package spec in a resolver command, or None."""
    if not command or command[0].rsplit("/", 1)[-1] not in RESOLVERS:
        return None
    for index, arg in enumerate(command[1:], 1):
        if not arg.startswith("-"):
            return index
    return None


def split_spec(spec):
    """'@scope/name@1.2' -> ('@scope/name', '1.2'). The version is after the LAST '@'."""
    package, _, version = spec.rpartition("@")
    return package, version


def url_problems(value, local):
    problems = []
    if not isinstance(value, str) or not value:
        return ["url must be a non-empty string"]
    match = re.match(r"^(https?|\*)://([^/]+)", value)
    if not match:
        return ["url must start with a scheme and host"]
    scheme, authority = match.group(1), match.group(2)
    if authority.startswith("["):
        close = authority.find("]")
        host, rest = authority[: close + 1], authority[close + 1 :]
        port = rest[1:] if rest.startswith(":") else ""
    elif ":" in authority:
        host, _, port = authority.partition(":")
    else:
        host, port = authority, ""
    loopback = host.lower() in LOOPBACK
    if scheme == "http" and not loopback:
        problems.append("plaintext http is only acceptable on loopback")
    if loopback and port == "*":
        problems.append(
            "wildcard loopback port allows any local listener; pin an explicit port"
        )
    elif not loopback and "*" in value:
        problems.append(
            "wildcard in a non-loopback url allows endpoints that were never reviewed; "
            "pin the exact URL"
        )
    if local and loopback and scheme == "http" and not port.isdigit():
        problems.append("a loopback http url needs an explicit numeric port")
    return problems


def command_problems(value):
    if not isinstance(value, list) or not value or not all(isinstance(a, str) for a in value):
        return ["command must be a non-empty list of strings"]
    index = package_spec_index(value)
    program = value[0].rsplit("/", 1)[-1]
    if program in RESOLVERS:
        if index is None:
            return [f"{program} invocation names no package"]
        if not spec_is_pinned(value[index]):
            return [f"{program} package {value[index]!r} is unpinned; require an explicit version (ADR-006)"]
    return []


def entry_problems(entry, local):
    """Problems with one entry, as plain strings."""
    if not isinstance(entry, dict):
        return ["each entry must be an object"]
    problems = []
    keys = set(entry)
    allowed_keys = [{"name", "command"}, {"name", "url"}]
    if not local:
        allowed_keys = [k | {"source"} for k in allowed_keys]
    else:
        allowed_keys += [k | {"source"} for k in allowed_keys]
    if keys not in allowed_keys:
        problems.append(
            "keys must be exactly name, source and one of command or url "
            f"(got {sorted(keys)})"
        )
    name = entry.get("name")
    if not isinstance(name, str) or not NAME_RE.match(name):
        problems.append(f"name {name!r} must match {NAME_RE.pattern}")
    source = entry.get("source", "user" if local else None)
    if source not in SOURCES:
        problems.append(f"source {source!r} must be one of {', '.join(SOURCES)}")
    if source == "connector" and "url" not in entry:
        problems.append("a connector must have a url, not a command")
    if "command" in entry:
        problems += command_problems(entry["command"])
    if "url" in entry:
        problems += url_problems(entry["url"], local)
    return problems


def load(path):
    with open(path) as handle:
        return json.load(handle)


def validate(path, local=False, catalogue=None):
    try:
        data = load(path)
    except (OSError, ValueError) as error:
        return [("file", f"cannot be read as JSON: {error}")]
    if not isinstance(data, list):
        return [("file", "top level must be a list")]
    reserved = set()
    if local and catalogue:
        try:
            reserved = {e.get("name") for e in load(catalogue) if isinstance(e, dict)}
        except (OSError, ValueError, TypeError) as error:
            return [("catalogue", f"cannot be read as a catalogue: {error}")]
    found = []
    seen = set()
    for index, entry in enumerate(data):
        label = entry.get("name") if isinstance(entry, dict) and isinstance(entry.get("name"), str) else f"[{index}]"
        for problem in entry_problems(entry, local):
            found.append((label, problem))
        name = entry.get("name") if isinstance(entry, dict) else None
        if not isinstance(name, str):
            continue
        if name in seen:
            found.append((label, f"duplicate name {name!r}"))
        seen.add(name)
        if name in reserved:
            found.append((label, f"name {name!r} is already in the catalogue"))
    return found


def line(entry):
    """One entry in the catalogue formatting."""
    parts = [f'"name": {json.dumps(entry["name"])}']
    if "source" in entry:
        parts.append(f'"source": {json.dumps(entry["source"])}')
    for key in ("command", "url"):
        if key in entry:
            parts.append(f'"{key}": {json.dumps(entry[key])}')
    return "  { " + ", ".join(parts) + " }"


def canonical(data):
    if not data:
        return "[]\n"
    return "[\n" + ",\n".join(line(e) for e in data) + "\n]\n"


def policy_line(entry):
    if "url" in entry:
        return f'    {{ "serverUrl": {json.dumps(entry["url"])} }}'
    return f'    {{ "serverCommand": {json.dumps(entry["command"])} }}'


def render_policy(data):
    out = ["{", '  "allowManagedMcpServersOnly": true,']
    if data:
        out.append('  "allowedMcpServers": [')
        out.append(",\n".join(policy_line(e) for e in data))
        out.append("  ],")
    else:
        out.append('  "allowedMcpServers": [],')
    out += ['  "deniedMcpServers": []', "}"]
    return "\n".join(out) + "\n"


def render_dropin(data):
    out = ["{", '  "allowedMcpServers": [']
    if data:
        out.append(",\n".join(policy_line(e) for e in data))
    out += ["  ]", "}"]
    return "\n".join(out) + "\n"


def row(entry, origin):
    source = entry.get("source", "user")
    if "url" in entry:
        return [entry["name"], source, "url", entry["url"], "-", "-", "-", origin]
    command = entry["command"]
    registry, package, version = "-", "-", "-"
    index = package_spec_index(command)
    if index is not None and command[0].rsplit("/", 1)[-1] in REGISTRY:
        registry = REGISTRY[command[0].rsplit("/", 1)[-1]]
        package, version = split_spec(command[index])
    return [entry["name"], source, "command", " ".join(command), registry, package, version, origin]


def fail(message):
    print(message, file=sys.stderr)
    return 1


def main(argv=None):
    parser = argparse.ArgumentParser(prog="mcp_catalogue.py")
    sub = parser.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("validate")
    p.add_argument("file")
    p.add_argument("--local", action="store_true")
    p.add_argument("--catalogue")
    for name in ("render-policy", "render-dropin", "canonical"):
        sub.add_parser(name).add_argument("file")
    p = sub.add_parser("rows")
    p.add_argument("file")
    p.add_argument("--origin", choices=("catalogue", "local"), default="catalogue")
    p = sub.add_parser("set-version")
    p.add_argument("file")
    p.add_argument("name")
    p.add_argument("version")
    args = parser.parse_args(argv)

    if args.cmd == "validate":
        if args.local and not args.catalogue:
            return fail("--local needs --catalogue")
        problems = validate(args.file, args.local, args.catalogue)
        if problems:
            print(f"{args.file}: catalogue validation failed", file=sys.stderr)
            for label, problem in problems:
                print(f"  - {label}: {problem}", file=sys.stderr)
            return 1
        return 0

    try:
        data = load(args.file)
    except (OSError, ValueError) as error:
        return fail(f"{args.file}: {error}")

    if args.cmd == "render-policy":
        sys.stdout.write(render_policy(data))
    elif args.cmd == "render-dropin":
        sys.stdout.write(render_dropin(data))
    elif args.cmd == "canonical":
        sys.stdout.write(canonical(data))
    elif args.cmd == "rows":
        for entry in data:
            print("\t".join(row(entry, args.origin)))
    elif args.cmd == "set-version":
        for entry in data:
            if entry.get("name") == args.name:
                break
        else:
            return fail(f"{args.name} is not in {args.file}")
        index = package_spec_index(entry.get("command") or [])
        if index is None:
            return fail(f"{args.name} has no version to pin")
        package, _ = split_spec(entry["command"][index])
        entry["command"][index] = f"{package}@{args.version}"
        with open(args.file, "w") as handle:
            handle.write(canonical(data))
    return 0


if __name__ == "__main__":
    sys.exit(main())
