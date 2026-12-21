#!/usr/bin/env python3
"""Read-only round-trip gate for QDone application JSON exports, not SQLite files."""
import argparse
import json
import sys
from pathlib import Path


def unique_pairs(items):
    result = {}
    for key, value in items:
        if key in result:
            raise ValueError("duplicate JSON object key")
        result[key] = value
    return result


def read(path):
    def nonfinite(_):
        raise ValueError("nonfinite JSON value")
    root = json.loads(Path(path).read_text(encoding="utf-8-sig"),
                      object_pairs_hook=unique_pairs, parse_constant=nonfinite)
    if not isinstance(root, dict) or root.get("app") != "QDone":
        raise ValueError("not a complete QDone application export")
    if not isinstance(root.get("tasks"), list) or not isinstance(root.get("settings"), dict):
        raise ValueError("tasks/settings missing")
    return root


def indexed(rows):
    by_id = {}
    for row in rows:
        key = row.get("id") if isinstance(row, dict) else None
        if not isinstance(key, str) or not key or key in by_id:
            raise ValueError("duplicate, invalid or missing task ID")
        by_id[key] = row
    return by_id


def normalized_task(raw):
    obj = dict(raw)
    steps = obj.setdefault("subtasks", [])
    if not isinstance(steps, list):
        raise ValueError("invalid subtask list")
    normalized = []
    for step in steps:
        if not isinstance(step, dict):
            raise ValueError("invalid subtask")
        step = dict(step)
        if "isCompleted" in step:
            if "done" in step and step["done"] is not step["isCompleted"]:
                raise ValueError("inconsistent subtask status aliases")
            step["done"] = step.pop("isCompleted")
        if type(step.get("done")) is not bool:
            raise ValueError("missing subtask completion state")
        # No timestamp and null timestamp mean the same thing; a real
        # timestamp is never ignored.
        step.setdefault("completedAt", None)
        normalized.append(step)
    obj["subtasks"] = normalized
    return obj


def compare(before, after, strict=False):
    errors = []
    def walk(a, b, p):
        if isinstance(a, dict) and isinstance(b, dict):
            for k in a:
                if k not in b:
                    errors.append(p + "." + k + ": missing")
                else:
                    walk(a[k], b[k], p + "." + k)
            if strict:
                for k in b.keys() - a.keys():
                    errors.append(p + "." + k + ": added")
        elif isinstance(a, list) and isinstance(b, list):
            if len(a) != len(b):
                errors.append(p + ": length changed")
            for i, (x, y) in enumerate(zip(a, b)):
                walk(x, y, f"{p}[{i}]")
        elif a != b or isinstance(a, bool) != isinstance(b, bool):
            errors.append(p + ": changed")
    old, new = indexed(before["tasks"]), indexed(after["tasks"])
    if old.keys() != new.keys():
        errors.append("tasks: ID set changed")
    for n, (key, row) in enumerate(old.items()):
        if key in new:
            walk(normalized_task(row), normalized_task(new[key]), f"tasks[{n}]")
    walk(before["settings"], after["settings"], "settings")
    for key in before.keys() - {"schemaVersion", "exportedAt", "app", "tasks", "settings"}:
        if key not in after:
            errors.append(key + ": missing")
        else:
            l, r = before[key], after[key]
            if key == "completions" and isinstance(l, list) and isinstance(r, list):
                canonical = lambda obj: json.dumps(obj, sort_keys=True, ensure_ascii=False)
                l, r = sorted(l, key=canonical), sorted(r, key=canonical)
            walk(l, r, key)
    if strict:
        if before.get("schemaVersion") != after.get("schemaVersion"):
            errors.append("schemaVersion: changed")
        if before.keys() != after.keys():
            errors.append("envelope: keys changed")
    return errors


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("original")
    parser.add_argument("exported_again")
    parser.add_argument("--strict", action="store_true", help="same candidate version: reject added fields")
    args = parser.parse_args()
    try:
        problems = compare(read(args.original), read(args.exported_again), args.strict)
    except (OSError, ValueError, RecursionError):
        print("FAIL: invalid, unreadable or ambiguous export", file=sys.stderr)
        return 2
    for problem in problems[:20]:
        print(problem, file=sys.stderr)
    print(f"FAIL: {len(problems)} differences" if problems else "PASS: exported values preserved")
    return int(bool(problems))


if __name__ == "__main__":
    sys.exit(main())
