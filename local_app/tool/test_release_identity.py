import re
from pathlib import Path
import unittest


REPO_ROOT = Path(__file__).resolve().parents[2]
WORKFLOW = REPO_ROOT / ".github" / "workflows" / "local-only-build.yml"
PUBSPEC = REPO_ROOT / "local_app" / "pubspec.yaml"


class ReleaseIdentityWorkflowTests(unittest.TestCase):
    def test_ci_uses_github_run_number_for_visible_version_and_build_code(self):
        workflow = WORKFLOW.read_text(encoding="utf-8")

        self.assertIn(
            'run_build = int(os.environ["GITHUB_RUN_NUMBER"])',
            workflow,
        )
        self.assertIn('app_version = f"0.0.{run_build}"', workflow)
        self.assertIn('f"version: {app_version}+{run_build}"', workflow)
        self.assertIn('print(f"app_version={app_version}")', workflow)
        self.assertIn(
            "sed 's/^app_version=/APP_VERSION=/' /tmp/release-identity.txt",
            workflow,
        )
        self.assertIn('print(f"build_code={run_build}")', workflow)
        self.assertIn(
            "sed 's/^build_code=/BUILD_CODE=/' /tmp/release-identity.txt",
            workflow,
        )
        self.assertNotIn("SOURCE_BUILD_CODE", workflow)

        for expected in (
            '--build-name "$APP_VERSION"',
            '--build-number "$BUILD_CODE"',
            '--dart-define=MONEY_CALENDAR_VERSION_NAME="$APP_VERSION"',
            '--dart-define=MONEY_CALENDAR_BUILD_CODE="$BUILD_CODE"',
            "versionName='$APP_VERSION'",
            "versionCode='$BUILD_CODE'",
            'echo "Money Calendar $APP_VERSION"',
            'echo "Android build code: $BUILD_CODE"',
            "money-calendar-android-${{ needs.android-ci.outputs.app_version }}-build${{ needs.android-ci.outputs.build_code }}-release",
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
