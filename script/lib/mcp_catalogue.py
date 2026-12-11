#!/usr/bin/env python3
"""The named MCP catalogue: validate it, render the Claude Code policy from it.

mcp/catalogue.json is the source of truth. mcp/managed-settings.json is its committed
render, and tests/mcp-policy.sh fails when the two differ. The render format is byte for
byte what setup-dev-linux-wsl's script/agent-policy produces.

Standard library only: a clean macOS has a python3 shim and nothing else.

    mcp_catalogue.py validate FILE [--local --catalogue CAT]
    mcp_catalogue.py render-policy FILE
    mcp_catalogue.py render-dropin FILE [--local --catalogue CAT --out OUT]
                                                       (--local: owner, mode and rules checked
                                                        from one read; prints the sha256 of OUT)
    mcp_catalogue.py check-dropin FILE --sha256 HEX    (a staged drop-in, before its rename)
    mcp_catalogue.py canonical FILE
    mcp_catalogue.py rows FILE [--origin catalogue|local]
    mcp_catalogue.py set-version FILE NAME VERSION
    mcp_catalogue.py registration CONFIG FILE NAME     (yes|differs|no)
    mcp_catalogue.py command-args FILE NAME            (one argument per NUL-terminated record)
    mcp_catalogue.py latest-version npm|pypi          (registry JSON on stdin)
    mcp_catalogue.py in-policy INSTALLED FILE NAME
"""

import argparse
import hashlib
import json
import os
import re
import sys
import stat
import tempfile
from urllib.parse import urlsplit

NAME_RE = re.compile(r"^[a-z0-9][a-z0-9-]*$")
SOURCES = ("user", "plugin", "connector", "project")
# Package specs that resolve at run time rather than to a fixed version (ADR-006).
RESOLVERS = {"npx", "uvx", "pipx", "bunx", "pnpm", "dlx"}
REGISTRY = {"npx": "npm", "uvx": "pypi"}
# A concrete version starts with a digit: it cannot be a tag such as latest or next.
VERSION_RE = re.compile(r"^[0-9][0-9A-Za-z.+!_-]*$")
CONTROL = re.compile(r"[\x00-\x1f\x7f]")
UNPINNED = re.compile(r"@(latest|next|beta|canary|\*)$")
LOOPBACK = ("localhost", "127.0.0.1", "[::1]")


def spec_is_pinned(arg):
    """A package spec must carry an explicit version."""
    if UNPINNED.search(arg):
        return False
    # Strip a leading scope so @scope/name is not mistaken for a version.
    body = arg[1:] if arg.startswith("@") else arg
    return "@" in body


# Resolver flags whose value names a package: npm exec --package/-p, uvx --from. Each one is a
# package spec too, so it must be pinned, or `npx --package=evil safe@1.0` runs evil unpinned.
VALUE_FLAGS = ("--package", "-p", "--from")
# The only other flags allowed before the package spec. Anything else (--with, --registry,
# --with-requirements, ...) lets a pinned spec run unpinned code or fetch from elsewhere (ADR-060).
NO_VALUE_FLAGS = ("-y", "--yes", "-q", "--quiet")


def resolver_scan(command):
    """(index of the package spec or None, problems with value-taking flags before it)."""
    problems = []
    if not command or command[0].rsplit("/", 1)[-1] not in RESOLVERS:
        return None, problems
    program = command[0].rsplit("/", 1)[-1]
    index = 1
    while index < len(command):
        arg = command[index]
        flag, equals, value = arg.partition("=")
        if flag in VALUE_FLAGS:
            if not equals:
                if index + 1 >= len(command):
                    problems.append(f"{program} {flag} names no value")
                    return None, problems
                index += 1
                value = command[index]
            if not spec_is_pinned(value):
                problems.append(
                    f"{program} {flag} {value!r} is unpinned; require an explicit version (ADR-006)"
                )
        elif arg in NO_VALUE_FLAGS:
            pass
        elif arg.startswith("-"):
            problems.append(
                f"{program} flag {flag} is not allowed before the package spec;"
                " only -y, --yes, -q, --quiet and pinned --package/-p/--from are"
            )
            return None, problems
        else:
            # The first non-flag argument is the package spec; everything after it belongs to
            # the server being run, not to the resolver.
            return index, problems
        index += 1
    return None, problems


def package_spec_index(command):
    """Index of the package spec in a resolver command, or None."""
    return resolver_scan(command)[0]


def split_spec(spec):
    """'@scope/name@1.2' -> ('@scope/name', '1.2'). The version is after the LAST '@'."""
    package, _, version = spec.rpartition("@")
    return package, version


def url_problems(value, local):
    """Problems with one URL, as plain strings. Shared with the policy check in tests/mcp-policy.sh."""
    if not isinstance(value, str) or not value:
        return ["url must be a non-empty string"]
    if CONTROL.search(value) or re.search(r"\s", value):
        return ["url must not contain whitespace or control characters"]
    problems = []
    # Literally, not after urlsplit's lowercasing: the allowlist compares the string as written.
    scheme = value.split("://", 1)[0] if "://" in value else ""
    if scheme not in ("http", "https"):
        problems.append(f"url scheme must be http or https (got {scheme!r})")
    # A wildcard anywhere widens the entry past the one endpoint that was reviewed:
    # https://127.0.0.1:443* also matches https://127.0.0.1:443@attacker.example/, and
    # https://*.example.com/* every subdomain. ToolHive's loopback ports are fixed
    # (thv run --proxy-port <port>), so no entry needs one.
    if "*" in value:
        problems.append(
            "wildcard in a url allows endpoints that were never reviewed; pin the exact URL"
            " (for a ToolHive server, thv run --proxy-port <port>)"
        )
    try:
        netloc = urlsplit(value).netloc
    except ValueError as error:
        return problems + [f"url cannot be parsed: {error}"]
    if "@" in netloc:
        # Everything before '@' is userinfo, so the real host is whatever follows it.
        problems.append("url must not carry userinfo ('@' before the host)")
        return problems
    if netloc.startswith("["):
        close = netloc.find("]")
        host, rest = netloc[: close + 1], netloc[close + 1 :]
        if close < 0 or (rest and not rest.startswith(":")):
            return problems + ["url host is not a valid bracketed address"]
        port = rest[1:]
    else:
        host, _, port = netloc.partition(":")
    if not host:
        problems.append("url must name a host")
    if port and not re.fullmatch(r"[0-9]{1,5}", port):
        problems.append(f"url port must be empty or digits (got {port!r})")
    loopback = host.lower() in LOOPBACK
    if scheme == "http" and not loopback:
        problems.append("plaintext http is only acceptable on loopback")
    if local and loopback and scheme == "http" and not port:
        problems.append("a loopback http url needs an explicit numeric port")
    return problems


def command_problems(value):
    if not isinstance(value, list) or not value or not all(isinstance(a, str) for a in value):
        return ["command must be a non-empty list of strings"]
    # A tab or newline would corrupt the tab-separated listing and the NUL-separated hand-off
    # to the shell. A space is fine: machine-local paths need them and arguments are passed whole.
    if any(CONTROL.search(a) for a in value):
        return ["command arguments must not contain control characters (tab, newline, ...)"]
    index, problems = resolver_scan(value)
    if problems:
        return problems
    program = value[0].rsplit("/", 1)[-1]
    if program in RESOLVERS:
        if index is None:
            return [f"{program} invocation names no package"]
        if re.search(r"\s", value[index]):
            return [f"{program} package {value[index]!r} must not contain whitespace"]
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


def read_local(path):
    """Read the local file ONCE: (data, problems).

    The file is rendered into a drop-in that root installs, so it must belong to the operator
    alone. Owner and mode are taken from the open descriptor, so they describe the bytes read.
    """
    try:
        handle = open(path, "rb")
    except OSError as error:
        return None, [("file", f"cannot be read: {error}")]
    with handle:
        info = os.fstat(handle.fileno())
        if not stat.S_ISREG(info.st_mode):
            return None, [("file", "must be a regular file")]
        problems = []
        if info.st_uid != os.getuid():
            problems.append(
                ("file", f"must be owned by you (uid {os.getuid()}); it is owned by uid {info.st_uid}")
            )
        if info.st_mode & 0o022:
            problems.append(
                ("file", f"is writable by group or others (mode {info.st_mode & 0o777:o}); run chmod go-w")
            )
        if problems:
            return None, problems
        raw = handle.read()
    try:
        return json.loads(raw.decode("utf-8")), []
    except (UnicodeDecodeError, ValueError) as error:
        return None, [("file", f"cannot be read as JSON: {error}")]


def reserved_names(catalogue):
    """The catalogue's names, or raise ValueError."""
    try:
        return {e.get("name") for e in load(catalogue) if isinstance(e, dict)}
    except (OSError, ValueError, TypeError) as error:
        raise ValueError(f"cannot be read as a catalogue: {error}") from error


def validate_data(data, local=False, reserved=frozenset()):
    if not isinstance(data, list):
        return [("file", "top level must be a list")]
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


def validate(path, local=False, catalogue=None):
    if local:
        data, problems = read_local(path)
        if problems:
            return problems
    else:
        try:
            data = load(path)
        except (OSError, ValueError) as error:
            return [("file", f"cannot be read as JSON: {error}")]
    reserved = set()
    if local and catalogue:
        try:
            reserved = reserved_names(catalogue)
        except ValueError as error:
            return [("catalogue", str(error))]
    return validate_data(data, local, reserved)


def local_dropin(path, catalogue, out):
    """Validate the local file and render its drop-in to OUT, from one read of the file.

    Returns (sha256 of the bytes written, problems).
    """
    data, problems = read_local(path)
    if problems:
        return None, problems
    try:
        reserved = reserved_names(catalogue)
    except ValueError as error:
        return None, [("catalogue", str(error))]
    problems = validate_data(data, True, reserved)
    if problems:
        return None, problems
    text = render_dropin(data).encode("ascii")
    with open(out, "wb") as handle:
        handle.write(text)
    return hashlib.sha256(text).hexdigest(), []


def dropin_problems(path, sha256):
    """Problems with a staged, root-owned drop-in: it must be byte for byte what was shown, and
    exactly {"allowedMcpServers": [...]} with one-key entries that pass the catalogue's rules."""
    try:
        with open(path, "rb") as handle:
            raw = handle.read()
    except OSError as error:
        return [f"cannot be read: {error}"]
    problems = []
    if hashlib.sha256(raw).hexdigest() != sha256:
        problems.append("is not what was shown before the confirmation (sha256 differs)")
    try:
        data = json.loads(raw.decode("utf-8"))
    except (UnicodeDecodeError, ValueError) as error:
        return problems + [f"cannot be read as JSON: {error}"]
    if not isinstance(data, dict) or set(data) != {"allowedMcpServers"}:
        got = sorted(data) if isinstance(data, dict) else type(data).__name__
        return problems + [f"keys must be exactly allowedMcpServers (got {got})"]
    allowed = data["allowedMcpServers"]
    if not isinstance(allowed, list):
        return problems + ["allowedMcpServers must be a list"]
    for index, entry in enumerate(allowed):
        where = f"allowedMcpServers[{index}]"
        if not isinstance(entry, dict) or len(entry) != 1:
            problems.append(f"{where}: each entry must be an object with exactly one key")
            continue
        key, value = next(iter(entry.items()))
        if key == "serverUrl":
            found = url_problems(value, local=True)
        elif key == "serverCommand":
            found = command_problems(value)
        else:
            found = [f"unknown key {key!r}"]
        problems += [f"{where}: {problem}" for problem in found]
    return problems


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
    # false, written out (ADR-061): the allowlist is a soft one, so a project's or the user's
    # settings can add entries to it. Explicit rather than absent, so the render states it.
    out = ["{", '  "allowManagedMcpServersOnly": false,']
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


def write_atomically(path, text):
    """Replace path with text via a temporary file in the same directory."""
    directory = os.path.dirname(os.path.abspath(path))
    handle, temporary = tempfile.mkstemp(dir=directory, prefix=".mcp-catalogue-")
    try:
        with os.fdopen(handle, "w") as out:
            out.write(text)
        os.chmod(temporary, os.stat(path).st_mode & 0o777)
        os.replace(temporary, path)
    except BaseException:
        if os.path.exists(temporary):
            os.unlink(temporary)
        raise


def set_version(path, data, name, version):
    """Return an error message, or None after rewriting path with the new version."""
    if not isinstance(version, str) or not VERSION_RE.fullmatch(version):
        return f"{version!r} is not a concrete version (it must start with a digit; no tags, spaces or '@')"
    if not isinstance(data, list):
        return f"{path}: top level must be a list"
    for entry in data:
        if isinstance(entry, dict) and entry.get("name") == name:
            break
    else:
        return f"{name} is not in {path}"
    command = entry.get("command")
    index = package_spec_index(command) if isinstance(command, list) else None
    if index is None:
        return f"{name} has no version to pin"
    package, _ = split_spec(command[index])
    command[index] = f"{package}@{version}"
    # Build and check the whole result before the file is touched.
    try:
        text = canonical(data)
    except (KeyError, TypeError) as error:
        return f"{path}: cannot be rendered ({error!r}); nothing was written"
    handle, temporary = tempfile.mkstemp(prefix="mcp-check-", suffix=".json")
    try:
        with os.fdopen(handle, "w") as out:
            out.write(text)
        problems = validate(temporary)
    finally:
        os.unlink(temporary)
    if problems:
        return "the result would fail validation; nothing was written: " + "; ".join(
            f"{label}: {problem}" for label, problem in problems
        )
    write_atomically(path, text)
    return None


def registration_state(config, entry):
    """yes | differs | no: is the entry registered with Claude Code exactly as declared?

    Commands are compared as argument lists, so "a b" is not ["a", "b"].
    """
    server = (config.get("mcpServers") or {}).get(entry["name"]) if isinstance(config, dict) else None
    if not isinstance(server, dict):
        return "no"
    if "url" in entry:
        return "yes" if server.get("url") == entry["url"] else "differs"
    have = None
    if isinstance(server.get("command"), str):
        have = [server["command"], *(server.get("args") or [])]
    return "yes" if have == entry["command"] else "differs"


def in_policy(installed, entry):
    allowed = installed.get("allowedMcpServers") if isinstance(installed, dict) else None
    if not isinstance(allowed, list):
        return False
    wanted = {"serverUrl": entry["url"]} if "url" in entry else {"serverCommand": entry["command"]}
    return wanted in allowed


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
    for name in ("render-policy", "canonical"):
        sub.add_parser(name).add_argument("file")
    p = sub.add_parser("render-dropin")
    p.add_argument("file")
    p.add_argument("--local", action="store_true")
    p.add_argument("--catalogue")
    p.add_argument("--out")
    p = sub.add_parser("check-dropin")
    p.add_argument("file")
    p.add_argument("--sha256", required=True)
    p = sub.add_parser("rows")
    p.add_argument("file")
    p.add_argument("--origin", choices=("catalogue", "local"), default="catalogue")
    p = sub.add_parser("set-version")
    p.add_argument("file")
    p.add_argument("name")
    p.add_argument("version")
    p = sub.add_parser("registration")
    p.add_argument("config")
    p.add_argument("file")
    p.add_argument("name")
    p = sub.add_parser("command-args")
    p.add_argument("file")
    p.add_argument("name")
    p = sub.add_parser("latest-version")
    p.add_argument("registry", choices=("npm", "pypi"))
    p = sub.add_parser("in-policy")
    p.add_argument("installed")
    p.add_argument("file")
    p.add_argument("name")
    args = parser.parse_args(argv)

    if args.cmd == "latest-version":
        try:
            body = json.load(sys.stdin)
            latest = body["dist-tags"]["latest"] if args.registry == "npm" else body["info"]["version"]
        except (ValueError, KeyError, TypeError) as error:
            return fail(f"no version in the registry answer: {error!r}")
        if not isinstance(latest, str) or not VERSION_RE.fullmatch(latest):
            return fail(f"the registry answered {latest!r}, which is not a concrete version")
        print(latest)
        return 0
    if args.cmd == "render-dropin" and args.local:
        if not args.catalogue or not args.out:
            return fail("render-dropin --local needs --catalogue and --out")
        digest, problems = local_dropin(args.file, args.catalogue, args.out)
        if problems:
            print(f"{args.file}: catalogue validation failed", file=sys.stderr)
            for label, problem in problems:
                print(f"  - {label}: {problem}", file=sys.stderr)
            return 1
        print(digest)
        return 0
    if args.cmd == "check-dropin":
        problems = dropin_problems(args.file, args.sha256)
        if problems:
            print(f"{args.file}: the staged drop-in failed its check", file=sys.stderr)
            for problem in problems:
                print(f"  - {problem}", file=sys.stderr)
            return 1
        return 0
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
        error = set_version(args.file, data, args.name, args.version)
        if error:
            return fail(error)
    elif args.cmd == "registration":
        for entry in data:
            if isinstance(entry, dict) and entry.get("name") == args.name:
                try:
                    config = load(args.config)
                except (OSError, ValueError):
                    config = {}
                print(registration_state(config, entry))
                return 0
        return fail(f"{args.name} is not in {args.file}")
    elif args.cmd == "command-args":
        for entry in data:
            if isinstance(entry, dict) and entry.get("name") == args.name:
                if not isinstance(entry.get("command"), list):
                    return fail(f"{args.name} has no command")
                for arg in entry["command"]:
                    sys.stdout.write(arg + "\0")
                return 0
        return fail(f"{args.name} is not in {args.file}")
    elif args.cmd == "in-policy":
        try:
            installed = load(args.installed)
        except (OSError, ValueError):
            return 1
        for entry in data:
            if isinstance(entry, dict) and entry.get("name") == args.name:
                return 0 if in_policy(installed, entry) else 1
        return fail(f"{args.name} is not in {args.file}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
