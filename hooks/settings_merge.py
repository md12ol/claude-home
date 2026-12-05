#!/usr/bin/env python3
"""Composes the settings.json that install.sh places: the live file with the repo's layers laid over it.

python settings_merge.py <live> <out> [<layer>...]

Starts from <live> (empty when missing) and lays each existing <layer> over it in order. A top-level
key is replaced whole, `hooks` included, so a hook entry removed from a layer stops running live;
`permissions` alone is merged by subkey. A key set to null is removed. permissions.allow and
permissions.additionalDirectories are never touched. Writes the result to <out> (UTF-8, LF, indent 2)
and prints the top-level keys whose value changed, comma-separated; an empty line means none did.
Exits 1, writing nothing, when a file cannot be read as a JSON object.
"""

import json
import sys

MACHINE_KEYS = ("allow", "additionalDirectories")


def load(path):
    """The JSON object in <path>, or None when there is no such file."""
    try:
        with open(path, encoding="utf-8-sig") as f:
            data = json.load(f)
    except FileNotFoundError:
        return None
    except (OSError, ValueError) as e:
        raise ValueError(f"{path}: {e}") from e
    if not isinstance(data, dict):
        raise ValueError(f"{path}: not a JSON object")
    if not isinstance(data.get("permissions", {}), (dict, type(None))):
        raise ValueError(f"{path}: permissions is not an object")
    return data


def lay_over(result, layer):
    for key, value in layer.items():
        if key != "permissions":
            if value is None:
                result.pop(key, None)
            else:
                result[key] = value
            continue
        perms = dict(result.get("permissions") or {})
        if value is None:
            perms = {s: v for s, v in perms.items() if s in MACHINE_KEYS}
        else:
            for sub, v in value.items():
                if sub in MACHINE_KEYS:
                    continue
                if v is None:
                    perms.pop(sub, None)
                else:
                    perms[sub] = v
        if perms:
            result["permissions"] = perms
        else:
            result.pop("permissions", None)


def compose(live_path, layer_paths):
    """The live object and the result of laying the layers over it; ValueError on a bad file."""
    live = load(live_path) or {}
    result = json.loads(json.dumps(live))
    for path in layer_paths:
        layer = load(path)
        if layer is not None:
            lay_over(result, layer)
    return live, result


def dumps(data):
    return json.dumps(data, indent=2, ensure_ascii=False) + "\n"


def main(argv):
    if len(argv) < 3:
        sys.stderr.write(__doc__)
        return 2
    try:
        live, result = compose(argv[1], argv[3:])
    except ValueError as e:
        print(f"settings_merge: {e}", file=sys.stderr)
        return 1
    with open(argv[2], "w", encoding="utf-8", newline="\n") as f:
        f.write(dumps(result))
    changed = [k for k in dict.fromkeys([*live, *result]) if live.get(k) != result.get(k)]
    sys.stdout.reconfigure(encoding="utf-8")
    print(", ".join(changed))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
