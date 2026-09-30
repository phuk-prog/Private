import re
from pathlib import Path
import unittest


REPO_ROOT = Path(__file__).resolve().parents[2]
WORKFLOW = REPO_ROOT / ".github" / "workflows" / "local-only-build.yml"
PUBSPEC = REPO_ROOT / "local_app" / "pubspec.yaml"


class ReleaseIdentityWorkflowTests(unittest.TestCase):
    def test_ci_uses_github_run_number_as_android_build_code(self):
        workflow = WORKFLOW.read_text(encoding="utf-8")

        self.assertIn(
            'run_build = int(os.environ["GITHUB_RUN_NUMBER"])',
            workflow,
        )
        self.assertIn('print(f"build_code={run_build}")', workflow)
        self.assertIn(
            "sed 's/^build_code=/BUILD_CODE=/' /tmp/release-identity.txt",
            workflow,
        )
        self.assertNotIn("SOURCE_BUILD_CODE", workflow)

        for expected in (
            '--build-number "$BUILD_CODE"',
            '--dart-define=MONEY_CALENDAR_BUILD_CODE="$BUILD_CODE"',
            'versionCode=\'$BUILD_CODE\'',
            'echo "Android build code: $BUILD_CODE"',
        ):
            with self.subTest(expected=expected):
                self.assertIn(expected, workflow)

    def test_pubspec_build_remains_a_monotonic_local_fallback(self):
        text = PUBSPEC.read_text(encoding="utf-8")
        match = re.search(
            r"^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)\s*$",
            text,
            re.MULTILINE,
        )
        self.assertIsNotNone(match)
        self.assertGreaterEqual(int(match.group(2)), 753)


if __name__ == "__main__":
    unittest.main()
