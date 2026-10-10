import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
import zipfile


SCRIPT = Path(__file__).with_name("quality_gates.py")


class QualityGateTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.policy = self.root / "policy.json"
        self.policy.write_text(json.dumps({
            "coverage": {"lib/engine.dart": 80},
            "size": {"test": {"archive_bytes": 2048, "native_bytes_per_abi": 100}},
        }))

    def tearDown(self):
        self.temp.cleanup()

    def run_gate(self, *args):
        return subprocess.run(
            [sys.executable, str(SCRIPT), "--policy", str(self.policy), *args],
            capture_output=True, text=True,
        )

    def coverage(self, text):
        path = self.root / "lcov.info"
        path.write_text(text)
        return self.run_gate("coverage", str(path))

    def archive(self, entries):
        path = self.root / "app.apk"
        with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as archive:
            for name, content in entries.items():
                archive.writestr(name, content)
        return self.run_gate("size", "test", str(path))

    def test_coverage_threshold_boundary(self):
        result = self.coverage(
            "SF:lib/engine.dart\nDA:1,1\nDA:2,1\nDA:3,1\nDA:4,1\nDA:5,0\nend_of_record\n"
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout)["files"][0]["covered"], 4)
        result = self.coverage(
            "SF:lib/engine.dart\nDA:1,1\nDA:2,1\nDA:3,1\nDA:4,0\nDA:5,0\nend_of_record\n"
        )
        self.assertNotEqual(result.returncode, 0)

    def test_missing_or_empty_required_coverage_fails(self):
        for text in ("", "SF:lib/other.dart\nDA:1,1\nend_of_record\n",
                     "SF:lib/engine.dart\nend_of_record\n"):
            with self.subTest(text=text):
                self.assertNotEqual(self.coverage(text).returncode, 0)

    def test_absolute_paths_and_duplicate_records_do_not_inflate_coverage(self):
        result = self.coverage(
            "SF:/runner/local_app/lib/engine.dart\nDA:1,1\nDA:2,0\nend_of_record\n"
            "SF:lib/engine.dart\nDA:1,1\nend_of_record\n"
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(json.loads(result.stdout)["files"][0]["total"], 2)

    def test_glob_key_aggregates_library_part_files(self):
        self.policy.write_text(json.dumps({"coverage": {"lib/database*.dart": 75}}))
        record = "SF:lib/{}\n{}end_of_record\n"
        passing = (
            record.format("database.dart", "DA:1,1\nDA:2,1\n")
            + record.format("database_sync.dart", "DA:1,1\nDA:2,0\n")
            + record.format("other.dart", "DA:1,0\nDA:2,0\n")
        )
        result = self.coverage(passing)
        self.assertEqual(result.returncode, 0, result.stderr)
        summary = json.loads(result.stdout)["files"][0]
        self.assertEqual((summary["covered"], summary["total"]), (3, 4))
        self.assertEqual(summary["sources"], ["lib/database.dart", "lib/database_sync.dart"])
        failing = passing.replace("database_sync.dart\nDA:1,1", "database_sync.dart\nDA:1,0")
        self.assertNotEqual(self.coverage(failing).returncode, 0)
        self.assertNotEqual(self.coverage(record.format("other.dart", "DA:1,1\n")).returncode, 0)

    def test_malformed_coverage_fails_closed(self):
        for data in ("DA:1,-1", "DA:0,1", "DA:x,1", "DA:1,x"):
            with self.subTest(data=data):
                result = self.coverage("SF:lib/engine.dart\n" + data + "\nend_of_record\n")
                self.assertNotEqual(result.returncode, 0)

    def test_native_growth_is_measured_uncompressed_per_abi(self):
        result = self.archive({
            "lib/arm64-v8a/libone.so": b"x" * 60,
            "lib/arm64-v8a/libtwo.so": b"x" * 41,
        })
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(json.loads(result.stdout)["native_bytes"]["arm64-v8a"], 101)

    def test_bundle_layout_and_independent_abis(self):
        result = self.archive({
            "base/lib/arm64-v8a/libapp.so": b"x" * 100,
            "base/lib/armeabi-v7a/libapp.so": b"x" * 100,
        })
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_archive_size_and_missing_native_payload_fail(self):
        self.policy.write_text(json.dumps({
            "size": {"test": {"archive_bytes": 1, "native_bytes_per_abi": 100}},
        }))
        self.assertNotEqual(self.archive({"lib/arm64-v8a/libapp.so": b"x"}).returncode, 0)
        self.assertNotEqual(self.archive({"assets/info": b"x"}).returncode, 0)


if __name__ == "__main__":
    unittest.main()
