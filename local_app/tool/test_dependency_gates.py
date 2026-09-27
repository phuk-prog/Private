import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


SCRIPT=Path(__file__).with_name("dependency_gates.py")


class DependencyGateTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.root=Path(self.temp.name)
        self.pubspec=self.root/"pubspec.yaml"
        self.lock=self.root/"pubspec.lock"
        self.policy=self.root/"policy.json"
        self.policy.write_text(json.dumps({
            "direct_main":["alpha","flutter"],
            "direct_dev":["flutter_test"],
            "sdk_packages":["flutter","flutter_test"],
            "allowed_sources":["hosted","sdk"],
            "native_sensitive":["alpha"],
        }))
        self.pubspec.write_text("""name: synthetic
version: 1.2.3+4
dependencies:
  flutter:
    sdk: flutter
  alpha: 1.2.3
dev_dependencies:
  flutter_test:
    sdk: flutter
""")
        self.lock.write_text(self.valid_lock())

    def tearDown(self):
        self.temp.cleanup()

    @staticmethod
    def valid_lock():
        return """packages:
  alpha:
    dependency: "direct main"
    description:
      name: alpha
      sha256: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
      url: "https://pub.dev"
    source: hosted
    version: "1.2.3"
  flutter:
    dependency: "direct main"
    description: flutter
    source: sdk
    version: "0.0.0"
  flutter_test:
    dependency: "direct dev"
    description: flutter
    source: sdk
    version: "0.0.0"
"""

    def run_gate(self):
        sbom=self.root/"money-calendar.cdx.json"
        result=subprocess.run(
            [
                sys.executable,str(SCRIPT),str(self.pubspec),str(self.lock),
                "--policy",str(self.policy),"--sbom",str(sbom),
            ],
            capture_output=True,
            text=True,
        )
        return result,sbom

    def test_valid_exact_dependencies_generate_deterministic_cyclonedx(self):
        result,sbom=self.run_gate()
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)
        summary=json.loads(result.stdout)
        self.assertTrue(summary["passed"])
        document=json.loads(sbom.read_text())
        self.assertEqual(document["bomFormat"],"CycloneDX")
        self.assertEqual(document["specVersion"],"1.5")
        alpha=next(x for x in document["components"] if x["name"]=="alpha")
        self.assertEqual(alpha["purl"],"pkg:pub/alpha@1.2.3")
        self.assertEqual(alpha["hashes"][0]["content"],"a"*64)

    def test_unexpected_direct_dependency_fails_closed(self):
        self.pubspec.write_text(self.pubspec.read_text().replace(
            "  alpha: 1.2.3\n",
            "  alpha: 1.2.3\n  surprise: 9.9.9\n",
        ))
        result,_=self.run_gate()
        self.assertNotEqual(result.returncode,0)
        self.assertIn("Direct runtime dependencies differ",result.stdout)

    def test_unpinned_or_lock_mismatched_direct_dependency_fails(self):
        self.pubspec.write_text(self.pubspec.read_text().replace(
            "alpha: 1.2.3","alpha: ^1.2.3"
        ))
        result,_=self.run_gate()
        self.assertNotEqual(result.returncode,0)
        self.assertIn("exact version pin",result.stdout)

    def test_hosted_dependency_without_sha256_fails(self):
        self.lock.write_text(self.lock.read_text().replace(
            '      sha256: "'+"a"*64+'"\n',""
        ))
        result,_=self.run_gate()
        self.assertNotEqual(result.returncode,0)
        self.assertIn("valid SHA-256",result.stdout)

    def test_unapproved_dependency_source_fails(self):
        self.lock.write_text(self.lock.read_text().replace(
            "    source: hosted\n    version: \"1.2.3\"",
            "    source: git\n    version: \"1.2.3\"",
            1,
        ))
        result,_=self.run_gate()
        self.assertNotEqual(result.returncode,0)
        self.assertIn("not approved",result.stdout)


if __name__=="__main__":
    unittest.main()
