"""Adversarial JAR-signature fixtures; production signing material is never used."""
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
import warnings
import zipfile


SOURCE = Path(__file__).with_name("VerifyAab.java")


def der_children(data):
    result = []
    cursor = 0
    while cursor < len(data):
        tag = data[cursor]
        cursor += 1
        length = data[cursor]
        cursor += 1
        if length & 128:
            count = length & 127
            length = int.from_bytes(data[cursor:cursor + count], "big")
            cursor += count
        result.append((tag, data[cursor:cursor + length]))
        cursor += length
    return result


def der(tag, value):
    size = len(value)
    if size < 128:
        length = bytes([size])
    else:
        encoded = size.to_bytes((size.bit_length() + 7) // 8, "big")
        length = bytes([128 | len(encoded)]) + encoded
    return bytes([tag]) + length + value


class AabVerifierTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory(prefix="synthetic_aab_signatures_")
        cls.root = Path(cls.temp.name)
        cls.java = shutil.which("java")
        cls.keytool = shutil.which("keytool")
        if not cls.java or not cls.keytool:
            raise RuntimeError("Java 17+ and keytool are required for AAB verification tests")
        executable = shutil.which("jarsigner")
        cls.jarsigner = [executable] if executable else [
            cls.java, "-m", "jdk.jartool/sun.security.tools.jarsigner.Main",
        ]
        cls.env = dict(os.environ, MONEY_CALENDAR_TEST_PASSWORD="synthetic-tests-only")
        cls.keystore = cls.root / "synthetic.p12"
        cls.run_tool([
            cls.keytool, "-genkeypair", "-alias", "synthetic", "-dname", "CN=Synthetic AAB Test",
            "-keyalg", "RSA", "-keysize", "2048", "-validity", "2", "-storetype", "PKCS12",
            "-keystore", str(cls.keystore), "-storepass:env", "MONEY_CALENDAR_TEST_PASSWORD",
        ])
        certificate = cls.run_tool([
            cls.keytool, "-exportcert", "-alias", "synthetic", "-keystore", str(cls.keystore),
            "-storepass:env", "MONEY_CALENDAR_TEST_PASSWORD",
        ]).stdout
        cls.pin = hashlib.sha256(certificate).hexdigest()
        cls.signed = cls.root / "signed.aab"
        with zipfile.ZipFile(cls.signed, "w") as archive:
            archive.writestr("base/manifest/AndroidManifest.xml", b"synthetic manifest")
            archive.writestr("base/assets/synthetic.txt", b"synthetic payload")
        cls.run_tool(cls.jarsigner + [
            "-keystore", str(cls.keystore), "-storepass:env", "MONEY_CALENDAR_TEST_PASSWORD",
            str(cls.signed), "synthetic",
        ])

    @classmethod
    def run_tool(cls, command):
        return subprocess.run(command, env=cls.env, capture_output=True, check=True, timeout=60)

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def verify(self, bundle, pin=None):
        return subprocess.run(
            [self.java, str(SOURCE), str(bundle), pin or self.pin],
            capture_output=True, text=True, timeout=60,
        )

    def rewrite(self, label, transform):
        path = self.root / (label + ".aab")
        with zipfile.ZipFile(self.signed) as original, zipfile.ZipFile(path, "w") as target:
            for entry in original.infolist():
                content = original.read(entry)
                target.writestr(entry, transform(entry.filename, content))
        return path

    def test_pinned_self_signed_archive_passes(self):
        result = self.verify(self.signed)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("exactly one pinned signer and one SignerInfo", result.stdout)

    def test_wrong_pin_fails(self):
        self.assertNotEqual(self.verify(self.signed, "0" * 64).returncode, 0)

    def test_unsigned_archive_fails(self):
        path = self.root / "unsigned.aab"
        with zipfile.ZipFile(path, "w") as archive:
            archive.writestr("base/assets/synthetic.txt", b"synthetic")
        self.assertNotEqual(self.verify(path).returncode, 0)

    def test_tampered_signed_payload_fails(self):
        path = self.rewrite("tampered", lambda name, data: (
            b"changed" if name == "base/assets/synthetic.txt" else data
        ))
        self.assertNotEqual(self.verify(path).returncode, 0)

    def test_added_unsigned_payload_fails(self):
        path = self.rewrite("partial", lambda name, data: data)
        with zipfile.ZipFile(path, "a") as archive:
            archive.writestr("base/assets/unsigned.txt", b"synthetic extra payload")
        self.assertNotEqual(self.verify(path).returncode, 0)

    def test_duplicate_zip_entry_fails(self):
        path = self.rewrite("duplicate", lambda name, data: data)
        with warnings.catch_warnings():
            warnings.simplefilter("ignore", UserWarning)
            with zipfile.ZipFile(path, "a") as archive:
                archive.writestr("base/assets/synthetic.txt", b"synthetic payload")
        self.assertNotEqual(self.verify(path).returncode, 0)

    def test_extra_signature_block_fails(self):
        path = self.rewrite("extra_block", lambda name, data: data)
        with zipfile.ZipFile(self.signed) as original:
            block = next(name for name in original.namelist() if name.endswith(".RSA"))
            content = original.read(block)
        with zipfile.ZipFile(path, "a") as archive:
            archive.writestr("META-INF/EXTRA.RSA", content)
        self.assertNotEqual(self.verify(path).returncode, 0)

    def test_orphan_signature_file_fails(self):
        path = self.root / "orphan.aab"
        with zipfile.ZipFile(self.signed) as original, zipfile.ZipFile(path, "w") as target:
            for entry in original.infolist():
                name = "META-INF/ORPHAN.SF" if entry.filename.endswith(".SF") else entry.filename
                target.writestr(name, original.read(entry))
        self.assertNotEqual(self.verify(path).returncode, 0)

    def test_multiple_signerinfos_in_one_block_fail(self):
        def mutate(name, data):
            if not name.endswith(".RSA"):
                return data
            outer = der_children(data)[0]
            content = der_children(outer[1])
            signed = der_children(content[1][1])[0]
            fields = der_children(signed[1])
            infos_tag, infos = fields[-1]
            fields[-1] = (infos_tag, infos + infos)
            content[1] = (content[1][0], der(signed[0], b"".join(der(*field) for field in fields)))
            return der(outer[0], b"".join(der(*field) for field in content))
        path = self.rewrite("multiple_signerinfos", mutate)
        self.assertNotEqual(self.verify(path).returncode, 0)


if __name__ == "__main__":
    unittest.main()
