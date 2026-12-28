import re
from pathlib import Path
import unittest


REPO_ROOT = Path(__file__).resolve().parents[2]
WORKFLOW = REPO_ROOT / ".github" / "workflows" / "local-only-build.yml"
PUBSPEC = REPO_ROOT / "local_app" / "pubspec.yaml"


class ReleaseIdentityWorkflowTests(unittest.TestCase):
    def test_ci_uses_committed_release_for_visible_version_and_run_number_for_build_code(self):
        workflow = WORKFLOW.read_text(encoding="utf-8")

        self.assertIn(
            'run_build = int(os.environ["GITHUB_RUN_NUMBER"])',
            workflow,
        )
        self.assertIn("source_version, source_build = match.groups()", workflow)
        self.assertIn(
            'app_version = f"0.{release_number:02d}"',
            workflow,
        )
        self.assertNotIn('app_version = f"0.0.{run_build}"', workflow)
        self.assertNotIn("pubspec_path.write_text(", workflow)
        self.assertIn('print(f"app_version={app_version}")', workflow)
        self.assertIn('print(f"build_code={run_build}")', workflow)
        self.assertIn('print(f"source_version={source_version}")', workflow)
        self.assertIn(
            "sed 's/^app_version=/APP_VERSION=/' /tmp/release-identity.txt",
            workflow,
        )
        self.assertIn(
            "sed 's/^build_code=/BUILD_CODE=/' /tmp/release-identity.txt",
            workflow,
        )
        self.assertIn(
            "ref: ${{ github.event_name == 'pull_request' && github.event.pull_request.head.sha || github.sha }}",
            workflow,
        )
        self.assertIn(
            'echo "source_sha=$EXPECTED_SOURCE_SHA" >> "$GITHUB_OUTPUT"',
            workflow,
        )
        self.assertIn('echo "Commit: $SOURCE_SHA"', workflow)
        self.assertNotIn('echo "Commit: $GITHUB_SHA"', workflow)
        self.assertIn(
            'grep -Fxq "Commit: $EXPECTED_SOURCE_SHA" unsigned/build-info.txt',
            workflow,
        )

        for expected in (
            '--build-name "$APP_VERSION"',
            '--build-number "$BUILD_CODE"',
            '--dart-define=MONEY_CALENDAR_VERSION_NAME="$APP_VERSION"',
            '--dart-define=MONEY_CALENDAR_BUILD_CODE="$BUILD_CODE"',
            "versionName='$APP_VERSION'",
            "versionCode='$BUILD_CODE'",
            'echo "Money Calendar $APP_VERSION"',
            'echo "Android build code: $BUILD_CODE"',
            "money-calendar-android-${{ needs.android-ci.outputs.app_version }}-build${{ needs.android-ci.outputs.build_code }}-${{ needs.android-ci.outputs.source_sha }}-release",
        ):
            with self.subTest(expected=expected):
                self.assertIn(expected, workflow)

    def test_pubspec_selects_next_visible_release_and_monotonic_build_fallback(self):
        text = PUBSPEC.read_text(encoding="utf-8")
        match = re.search(
            r"^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)\s*$",
            text,
            re.MULTILINE,
        )
        self.assertIsNotNone(match)
        self.assertEqual(match.group(1), "0.0.11")
        self.assertGreaterEqual(int(match.group(2)), 753)


if __name__ == "__main__":
    unittest.main()
