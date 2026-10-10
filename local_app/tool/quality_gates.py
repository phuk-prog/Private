"""Offline CI gates. Uses only Python's standard library; emits JSON evidence."""

import argparse
from fnmatch import fnmatchcase
import json
from pathlib import Path
import re
import sys
import zipfile


def source_key(value):
    value = value.replace("\\", "/")
    if "/local_app/lib/" in value:
        return "lib/" + value.split("/local_app/lib/", 1)[1]
    if value.startswith("local_app/lib/"):
        return value[len("local_app/"):]
    return value.removeprefix("./")


def check_coverage(path, thresholds):
    if not thresholds:
        raise ValueError("Coverage policy is empty.")
    sources = {}
    current = None
    for line in path.read_text().splitlines():
        if line.startswith("SF:"):
            current = source_key(line[3:])
            sources.setdefault(current, {})
        elif line == "end_of_record":
            current = None
        elif line.startswith("DA:"):
            if current is None:
                raise ValueError("Coverage line is missing its source.")
            fields = line[3:].split(",")
            number, hits = int(fields[0]), int(fields[1])
            if number <= 0 or hits < 0:
                raise ValueError("Invalid coverage line number or hit count.")
            sources[current][number] = max(sources[current].get(number, 0), hits)
    results = []
    for name, minimum in sorted(thresholds.items()):
        if not isinstance(minimum, (int, float)) or not 0 < minimum <= 100:
            raise ValueError("Invalid coverage minimum.")
        # A glob key (e.g. lib/database*.dart) measures one library split
        # into part files as a single unit, so the minimum stays the same.
        if any(char in name for char in "*?["):
            matched = sorted(key for key in sources if fnmatchcase(key, name))
        else:
            matched = [name] if name in sources else []
        hits = [hit for key in matched for hit in sources[key].values()]
        covered = sum(hit > 0 for hit in hits)
        total = len(hits)
        results.append({
            "file": name, "covered": covered, "total": total,
            "percent": round(100 * covered / total, 2) if total else 0,
            "minimum_percent": minimum,
            "passed": bool(total) and 100 * covered >= minimum * total,
            **({"sources": matched} if matched != [name] else {}),
        })
    return {"gate": "coverage", "passed": all(r["passed"] for r in results),
            "files": results}


def check_size(path, limits):
    archive_limit = limits["archive_bytes"]
    native_limit = limits["native_bytes_per_abi"]
    if any(type(value) is not int or value <= 0 for value in (archive_limit, native_limit)):
        raise ValueError("Size limits must be positive byte counts.")
    archive_bytes = path.stat().st_size
    native = {}
    libraries = []
    with zipfile.ZipFile(path) as archive:
        for item in archive.infolist():
            match = re.fullmatch(r"(?:[^/]+/)?lib/([^/]+)/[^/]+\.so", item.filename)
            if match:
                abi = match.group(1)
                native[abi] = native.get(abi, 0) + item.file_size
                libraries.append({"path": item.filename, "bytes": item.file_size})
    passed = (bool(native) and archive_bytes <= archive_limit
              and all(size <= native_limit for size in native.values()))
    return {"gate": "size", "artifact": path.name, "passed": passed,
            "archive_bytes": archive_bytes, "limits": limits,
            "native_bytes": native,
            "libraries": sorted(libraries, key=lambda item: item["path"])}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--policy", type=Path,
                        default=Path(__file__).with_name("quality_budgets.json"))
    commands = parser.add_subparsers(dest="command", required=True)
    coverage = commands.add_parser("coverage")
    coverage.add_argument("lcov", type=Path)
    size = commands.add_parser("size")
    size.add_argument("profile")
    size.add_argument("artifact", type=Path)
    args = parser.parse_args()
    try:
        policy = json.loads(args.policy.read_text())
        if args.command == "coverage":
            result = check_coverage(args.lcov, policy["coverage"])
        else:
            result = check_size(args.artifact, policy["size"][args.profile])
    except (OSError, ValueError, KeyError, IndexError, TypeError, zipfile.BadZipFile) as error:
        print(json.dumps({"passed": False, "error": str(error)}))
        return 1
    print(json.dumps(result, indent=2, sort_keys=True))
    return 0 if result["passed"] else 1


if __name__ == "__main__":
    sys.exit(main())
