#!/usr/bin/env python3
"""Reads and writes <config dir>/setup-settings.json, the /setup layer of install.sh --settings.

python settings.py show <file>          prints one <key>=<JSON value> line per key; nothing when missing
python settings.py apply <file> <out>   lays the <key>=<value> lines on stdin over <file>, writes <out>

A key is a top-level settings key, or permissions.<subkey>. A value is read as JSON where it parses
(true, 60, null, "x", {...}) and as a plain string otherwise; null puts the key back to Claude Code's
default, since hooks/settings_merge.py removes a key whose layer value is null. hooks, permissions as
a whole, permissions.allow and permissions.additionalDirectories are refused: the merge never takes
them from this layer. Output is UTF-8, LF, indent 2, keys sorted. Exit 1, writing nothing, on a
refused line or an unreadable file, with one `NOT WRITTEN: <why>` line.
"""

import json
import sys

REFUSED = ("hooks", "permissions", "permissions.allow", "permissions.additionalDirectories")


def load(path):
    try:
        with open(path, encoding="utf-8-sig") as f:
            data = json.load(f)
    except FileNotFoundError:
        return {}
    except (OSError, ValueError) as e:
        raise ValueError(f"{path} cannot be read as JSON: {e}") from e
    if not isinstance(data, dict) or not isinstance(data.get("permissions", {}), (dict, type(None))):
        raise ValueError(f"{path} is not a settings object")
    return data


def flat(data):
    for key in sorted(data):
        if key == "permissions" and isinstance(data[key], dict):
            for sub in sorted(data[key]):
                yield f"permissions.{sub}", data[key][sub]
        else:
            yield key, data[key]


def parse(line):
    key, sep, raw = line.partition("=")
    key = key.strip()
    if not sep or not key:
        raise ValueError(f"'{line}' is not <key>=<value>")
    if key in REFUSED:
        raise ValueError(f"{key} is not a /setup choice")
    if "." in key and not (key.startswith("permissions.") and key.count(".") == 1):
        raise ValueError(f"{key}: only a top-level key or permissions.<subkey>")
    try:
        value = json.loads(raw)
    except ValueError:
        value = raw.strip()
    return key, value


def apply(data, choices):
    for key, value in choices:
        if key.startswith("permissions."):
            perms = data.get("permissions")
            if not isinstance(perms, dict):
                perms = data["permissions"] = {}
            perms[key.split(".", 1)[1]] = value
        else:
            data[key] = value
    return data


def main(argv):
    sys.stdout.reconfigure(encoding="utf-8", newline="\n")
    try:
        if len(argv) == 3 and argv[1] == "show":
            for key, value in flat(load(argv[2])):
                print(f"{key}={json.dumps(value, ensure_ascii=False)}")
            return 0
        if len(argv) != 4 or argv[1] != "apply":
            sys.stderr.write(__doc__)
            return 2
        sys.stdin.reconfigure(encoding="utf-8")
        lines = [ln.strip() for ln in sys.stdin.read().splitlines()]
        choices = [parse(ln) for ln in lines if ln]
        data = apply(load(argv[2]), choices)
    except ValueError as e:
        print(f"NOT WRITTEN: {e}")
        return 1
    with open(argv[3], "w", encoding="utf-8", newline="\n") as f:
        f.write(json.dumps(data, indent=2, sort_keys=True, ensure_ascii=False) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
