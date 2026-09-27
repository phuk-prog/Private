# Dependency security gate and SBOM

Money Calendar keeps its dependency gate local and deterministic so pull-request
verification does not send finance data anywhere or add a new runtime
dependency.

The policy file `local_app/tool/dependency_policy.json` is an explicit review
boundary. CI fails if the direct runtime/dev dependency names change without a
reviewed policy update, if a direct hosted dependency is not exactly pinned, if
the pin disagrees with `pubspec.lock`, if a package uses an unapproved source,
or if a hosted lock entry lacks its SHA-256 content hash. Native-sensitive
direct dependencies are called out separately in the generated summary.

CI also creates `money-calendar.cdx.json`, a deterministic CycloneDX 1.5
inventory from the committed lockfile. Hosted components include their pub
package URL and lockfile SHA-256. Official release input carries the same SBOM,
and the signing-only job copies it alongside the signed APK/AAB without running
project code.

This gate deliberately does **not** claim to identify known vulnerabilities,
withdrawn packages, or license incompatibilities: those require current advisory
and license data that are not present in the Dart lockfile. Dependabot remains a
signal, but S14-02/S15-07 stay open until a trusted current vulnerability/license
source can fail or require review in private-repository CI. Do not weaken the
local gate to make an update pass; review the dependency, its source/native
surface, permissions, tests and lockfile change, then update the policy in the
same reviewed change.

Local deterministic commands:

```sh
cd local_app
python3 tool/dependency_gates.py pubspec.yaml pubspec.lock \
  --policy tool/dependency_policy.json \
  --sbom build/diagnostics/money-calendar.cdx.json
python3 -m unittest tool/test_dependency_gates.py
```
