"""Deterministic direct-dependency policy gate and CycloneDX inventory.

Uses only Python's standard library so the security gate does not introduce
another package-manager dependency or execute third-party scanner code.
"""

import argparse
import hashlib
import json
from pathlib import Path
import re
import sys
from urllib.parse import quote


_PACKAGE_RE = re.compile(r"^[A-Za-z0-9_.+-]+$")
_SHA256_RE = re.compile(r"^[0-9a-fA-F]{64}$")
_EXACT_VERSION_RE = re.compile(r"^[0-9]+(?:\.[0-9]+){1,3}(?:[-+][A-Za-z0-9.-]+)?$")


def _scalar(value):
    value=value.strip()
    if len(value)>=2 and value[0]==value[-1] and value[0] in {'"', "'"}:
        return value[1:-1]
    return value


def parse_pubspec(path):
    dependencies={"main":{},"dev":{}}
    section=None
    app_version=None
    for raw in path.read_text().splitlines():
        if raw.startswith("version:") and not raw.startswith(" "):
            app_version=_scalar(raw.split(":",1)[1])
            continue
        if raw=="dependencies:":
            section="main"
            continue
        if raw=="dev_dependencies:":
            section="dev"
            continue
        if raw and not raw.startswith(" "):
            section=None
            continue
        if section is None:
            continue
        match=re.match(r"^  ([A-Za-z0-9_.+-]+):(?:\s*(.*))?$",raw)
        if not match:
            continue
        name,value=match.groups()
        dependencies[section][name]=(value or "").strip()
    return dependencies,app_version


def parse_lockfile(path):
    packages={}
    current=None
    in_description=False
    for raw in path.read_text().splitlines():
        package=re.match(r"^  ([A-Za-z0-9_.+-]+):$",raw)
        if package:
            current=package.group(1)
            packages[current]={}
            in_description=False
            continue
        if current is None:
            continue
        field=re.match(r"^    (dependency|source|version):\s*(.+)$",raw)
        if field:
            key,value=field.groups()
            packages[current][key]=_scalar(value)
            in_description=False
            continue
        if raw=="    description:":
            in_description=True
            continue
        if in_description:
            detail=re.match(r"^      (sha256|url|name):\s*(.+)$",raw)
            if detail:
                key,value=detail.groups()
                packages[current][key]=_scalar(value)
    return packages


def verify(pubspec_path,lock_path,policy):
    declared,app_version=parse_pubspec(pubspec_path)
    locked=parse_lockfile(lock_path)
    errors=[]

    expected_main=set(policy["direct_main"])
    expected_dev=set(policy["direct_dev"])
    actual_main=set(declared["main"])
    actual_dev=set(declared["dev"])

    if actual_main!=expected_main:
        errors.append(
            "Direct runtime dependencies differ from policy: "
            f"expected={sorted(expected_main)} actual={sorted(actual_main)}"
        )
    if actual_dev!=expected_dev:
        errors.append(
            "Direct dev dependencies differ from policy: "
            f"expected={sorted(expected_dev)} actual={sorted(actual_dev)}"
        )

    allowed_sources=set(policy.get("allowed_sources",["hosted","sdk"]))
    sdk_packages=set(policy.get("sdk_packages",[]))
    native_sensitive=set(policy.get("native_sensitive",[]))

    for name,record in sorted(locked.items()):
        source=record.get("source")
        if source not in allowed_sources:
            errors.append(f"{name}: source {source!r} is not approved.")
        if source=="hosted":
            checksum=record.get("sha256","")
            if not _SHA256_RE.fullmatch(checksum):
                errors.append(f"{name}: hosted package is missing a valid SHA-256 lock hash.")

    for section,lock_dependency in (("main","direct main"),("dev","direct dev")):
        for name,spec in sorted(declared[section].items()):
            record=locked.get(name)
            if record is None:
                errors.append(f"{name}: direct dependency is missing from pubspec.lock.")
                continue
            if record.get("dependency")!=lock_dependency:
                errors.append(
                    f"{name}: lockfile dependency class is {record.get('dependency')!r}, "
                    f"expected {lock_dependency!r}."
                )
            if name in sdk_packages:
                if record.get("source")!="sdk":
                    errors.append(f"{name}: approved SDK dependency must use the sdk source.")
                continue
            version=record.get("version","")
            if not spec or not _EXACT_VERSION_RE.fullmatch(_scalar(spec)):
                errors.append(f"{name}: direct hosted dependency must use one exact version pin.")
            elif _scalar(spec)!=version:
                errors.append(
                    f"{name}: pubspec pin {_scalar(spec)!r} does not match lockfile {version!r}."
                )
            if record.get("source")!="hosted":
                errors.append(f"{name}: non-SDK direct dependency must use the hosted source.")

    unknown_native=native_sensitive-(actual_main|actual_dev)
    if unknown_native:
        errors.append(
            "Native-sensitive policy names are not direct dependencies: "
            +", ".join(sorted(unknown_native))
        )

    return {
        "gate":"dependency-policy",
        "passed":not errors,
        "app_version":app_version,
        "direct_main":sorted(actual_main),
        "direct_dev":sorted(actual_dev),
        "native_sensitive":[
            {
                "name":name,
                "version":locked.get(name,{}).get("version"),
                "source":locked.get(name,{}).get("source"),
            }
            for name in sorted(native_sensitive)
        ],
        "locked_packages":len(locked),
        "errors":errors,
    },locked,app_version


def cyclonedx(lock_path,locked,app_version):
    lock_sha=hashlib.sha256(lock_path.read_bytes()).hexdigest()
    components=[]
    for name,record in sorted(locked.items()):
        version=record.get("version","unknown")
        source=record.get("source","unknown")
        if source=="hosted":
            ref=f"pkg:pub/{quote(name,safe='')}@{quote(version,safe='')}"
        else:
            ref=f"pkg:generic/{quote(name,safe='')}@{quote(version,safe='')}?source={quote(source,safe='')}"
        component={
            "type":"library",
            "bom-ref":ref,
            "name":name,
            "version":version,
            "properties":[
                {"name":"money-calendar:dependency-class","value":record.get("dependency","unknown")},
                {"name":"money-calendar:source","value":source},
            ],
        }
        checksum=record.get("sha256")
        if checksum:
            component["hashes"]=[{"alg":"SHA-256","content":checksum.lower()}]
        if source=="hosted":
            component["purl"]=ref
        components.append(component)

    return {
        "bomFormat":"CycloneDX",
        "specVersion":"1.5",
        "version":1,
        "metadata":{
            "component":{
                "type":"application",
                "name":"money_calendar",
                "version":app_version or "unknown",
            },
            "properties":[
                {"name":"money-calendar:pubspec-lock-sha256","value":lock_sha},
                {"name":"money-calendar:generator","value":"local_app/tool/dependency_gates.py"},
            ],
        },
        "components":components,
    }


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pubspec",type=Path)
    parser.add_argument("lockfile",type=Path)
    parser.add_argument(
        "--policy",
        type=Path,
        default=Path(__file__).with_name("dependency_policy.json"),
    )
    parser.add_argument("--sbom",type=Path)
    args=parser.parse_args()
    try:
        policy=json.loads(args.policy.read_text())
        result,locked,app_version=verify(args.pubspec,args.lockfile,policy)
        if result["passed"] and args.sbom is not None:
            args.sbom.parent.mkdir(parents=True,exist_ok=True)
            args.sbom.write_text(
                json.dumps(
                    cyclonedx(args.lockfile,locked,app_version),
                    indent=2,
                    sort_keys=True,
                )+"\n"
            )
    except (OSError,ValueError,KeyError,TypeError,json.JSONDecodeError) as error:
        print(json.dumps({"gate":"dependency-policy","passed":False,"errors":[str(error)]}))
        return 1

    print(json.dumps(result,indent=2,sort_keys=True))
    return 0 if result["passed"] else 1


if __name__=="__main__":
    sys.exit(main())
