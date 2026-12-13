import hashlib
import os
from pathlib import Path
import re
import ssl
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
WORKFLOW = ROOT / '.github/workflows/local-only-build.yml'


class SigningGuardTests(unittest.TestCase):
    def test_cleanup_runs_on_success_failure_and_signals(self):
        source = WORKFLOW.read_text()
        start = source.index('          umask 077', source.index('  sign-release:'))
        end = source.index('          verify_bundle_identity()', start)
        prologue = '\n'.join(line[10:] for line in source[start:end].splitlines())
        self.assertLess(source.index("trap 'rm -f", start), source.index('base64 -d', start))
        for ending in ['exit 0', 'false', 'kill -TERM $$', 'kill -INT $$']:
            with self.subTest(ending=ending), tempfile.TemporaryDirectory() as directory:
                key = Path(directory) / 'synthetic-key'
                certificate = Path(directory) / 'synthetic-public-certificate'
                script = prologue.replace('/tmp/money-calendar-release.jks', str(key)).replace(
                    '/tmp/money-calendar-release-certificate.pem', str(certificate))
                sentinel = Path(directory) / 'materialized'
                script += f'\nprintf synthetic > "{key}"\nprintf synthetic > "{certificate}"\nprintf reached > "{sentinel}"\n{ending}\n'
                result = subprocess.run(['bash', '-euo', 'pipefail', '-c', script], capture_output=True, timeout=10)
                expected = {'exit 0': 0, 'false': 1, 'kill -TERM $$': 143, 'kill -INT $$': 130}[ending]
                self.assertEqual(result.returncode, expected, result.stderr)
                self.assertEqual(sentinel.read_text(), 'reached')
                self.assertFalse(key.exists())
                self.assertFalse(certificate.exists())

    def test_expected_pin_matches_independent_repository_certificate(self):
        source = WORKFLOW.read_text()
        pin = re.findall(r'EXPECTED_SIGNER_SHA256="([0-9a-f]{64})"', source)
        self.assertEqual(len(pin), 1)
        pem = (ROOT / 'docs/security/money-calendar-app-signing-certificate.pem').read_text()
        expected = hashlib.sha256(ssl.PEM_cert_to_DER_cert(pem)).hexdigest()
        self.assertEqual(pin[0], expected)
        self.assertIn('test "$ALIAS_SIGNER_SHA256" = "$EXPECTED_SIGNER_SHA256"', source)
        self.assertIn('java local_app/tool/VerifyAab.java signed/app-release.aab "$EXPECTED_SIGNER_SHA256"', source)
        self.assertIn("grep -Fxq 'Number of signers: 1'", source)

    def test_apk_identity_gates_reject_regex_lookalikes_and_wrong_builds(self):
        source = WORKFLOW.read_text()
        for name in ['release-apk-badging.txt', 'signed-apk-badging.txt']:
            guards = [line.strip() for line in source.splitlines()
                      if 'grep -' in line and '/tmp/' + name in line]
            self.assertGreaterEqual(len(guards), 3)
            valid = ("package: name='uk.local.moneycalendar.money_calendar' "
                     "versionCode='835' versionName='0.08'\n"
                     "application-label:'Money Calendar'\n")
            for content, accepted in [
                (valid, True),
                (valid.replace("versionName='0.08'", "versionName='0x08'"), False),
                (valid.replace('uk.local.moneycalendar.money_calendar',
                               'ukXlocalXmoneycalendarXmoney_calendar'), False),
                (valid.replace("versionCode='835'", "versionCode='834'"), False),
            ]:
                with self.subTest(gate=name, accepted=accepted), tempfile.TemporaryDirectory() as directory:
                    fixture = Path(directory) / name
                    fixture.write_text(content)
                    script = '\n'.join(guards).replace('/tmp/' + name, str(fixture))
                    result = subprocess.run(
                        ['bash', '-euo', 'pipefail', '-c', script], capture_output=True, timeout=10,
                        env=dict(os.environ, APP_VERSION='0.08', BUILD_CODE='835',
                                 EXPECTED_APP_VERSION='0.08', EXPECTED_BUILD_CODE='835'),
                    )
                    self.assertEqual(result.returncode == 0, accepted)

    def test_visible_release_is_stable_across_retry_build_numbers(self):
        source = WORKFLOW.read_text()
        match = re.search(r"python3 - <<'PY' \| tee /tmp/release-identity.txt\n(.*?)\n          PY", source, re.S)
        self.assertIsNotNone(match)
        program = '\n'.join(line[10:] for line in match.group(1).splitlines())
        with tempfile.TemporaryDirectory() as directory:
            app = Path(directory) / 'local_app'
            app.mkdir()
            pubspec = app / 'pubspec.yaml'
            content = 'name: synthetic\nversion: 0.0.8+833\n'
            pubspec.write_text(content)
            for build in [835, 836]:
                result = subprocess.run(
                    ['python3', '-c', program], cwd=directory,
                    env=dict(os.environ, GITHUB_RUN_NUMBER=str(build)),
                    capture_output=True, text=True, timeout=10,
                )
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn('app_version=0.08\n', result.stdout)
                self.assertIn(f'build_code={build}\n', result.stdout)
                self.assertEqual(pubspec.read_text(), content)


if __name__ == '__main__':
    unittest.main()
