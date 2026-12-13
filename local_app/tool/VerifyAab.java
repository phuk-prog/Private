import java.io.InputStream;
import java.nio.file.Path;
import java.security.CodeSigner;
import java.security.MessageDigest;
import java.security.cert.X509Certificate;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashSet;
import java.util.HexFormat;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.jar.JarEntry;
import java.util.jar.JarFile;

/** Verifies archive bytes; never loads or executes code from an AAB. Java 17+. */
public final class VerifyAab {
    private record Der(int tag, byte[] data, int start, int end) {
        List<Der> children() {
            List<Der> result = new ArrayList<>();
            int cursor = start;
            while (cursor < end) {
                int tag = data[cursor++] & 255;
                require(cursor < end, "Truncated DER length");
                int length = data[cursor++] & 255;
                if ((length & 128) != 0) {
                    int count = length & 127;
                    require(count > 0 && count <= 4 && cursor + count <= end,
                            "Invalid DER length");
                    long wide = 0;
                    for (int i = 0; i < count; i++) wide = (wide << 8) | (data[cursor++] & 255);
                    require(wide <= Integer.MAX_VALUE, "Oversized DER value");
                    length = (int) wide;
                }
                require(length <= end - cursor, "Truncated DER value");
                result.add(new Der(tag, data, cursor, cursor + length));
                cursor += length;
            }
            return result;
        }
    }

    private static void require(boolean condition, String message) {
        if (!condition) throw new SecurityException(message);
    }

    private static Der only(List<Der> values, int tag) {
        require(values.size() == 1 && values.get(0).tag == tag, "Invalid CMS envelope");
        return values.get(0);
    }

    private static void verifySingleSignerInfo(byte[] block) {
        Der outer = only(new Der(0, block, 0, block.length).children(), 0x30);
        List<Der> content = outer.children();
        require(content.size() == 2 && content.get(0).tag == 0x06 && content.get(1).tag == 0xa0,
                "Invalid CMS ContentInfo");
        byte[] signedDataOid = HexFormat.of().parseHex("2a864886f70d010702");
        Der oid = content.get(0);
        require(Arrays.equals(signedDataOid, Arrays.copyOfRange(block, oid.start, oid.end)),
                "Expected CMS SignedData");
        Der signed = only(content.get(1).children(), 0x30);
        List<Der> fields = signed.children();
        require(fields.size() >= 4 && fields.get(0).tag == 0x02 && fields.get(1).tag == 0x31
                && fields.get(2).tag == 0x30, "Invalid CMS SignedData");
        for (int i = 3; i < fields.size() - 1; i++) {
            require(fields.get(i).tag == 0xa0 || fields.get(i).tag == 0xa1,
                    "Unexpected CMS field");
        }
        Der infos = fields.get(fields.size() - 1);
        require(infos.tag == 0x31, "Missing CMS SignerInfos");
        only(infos.children(), 0x30);
    }

    public static void main(String[] args) throws Exception {
        require(args.length == 2, "Usage: VerifyAab.java <bundle.aab> <expected signer SHA-256>");
        String expected = args[1].replace(":", "").toLowerCase(Locale.ROOT);
        require(expected.matches("[0-9a-f]{64}"), "Invalid expected signer pin");
        Path bundle = Path.of(args[0]);
        String blockName = null;
        String sfName = null;
        Set<String> names = new HashSet<>();
        Set<String> metadataNames = new HashSet<>();
        int payloads = 0;
        try (JarFile jar = new JarFile(bundle.toFile(), true)) {
            var entries = jar.entries();
            while (entries.hasMoreElements()) {
                JarEntry entry = entries.nextElement();
                String name = entry.getName();
                require(names.add(name), "Duplicate ZIP entry");
                String upper = name.toUpperCase(Locale.ROOT);
                if (upper.startsWith("META-INF/")) {
                    require(metadataNames.add(upper), "Ambiguous signature metadata");
                }
                if (upper.matches("META-INF/[^/]+\\.(RSA|DSA|EC)")) {
                    require(blockName == null, "Multiple AAB signature blocks");
                    blockName = name;
                } else if (upper.matches("META-INF/[^/]+\\.SF")) {
                    require(sfName == null, "Multiple AAB signature files");
                    sfName = name;
                } else {
                    require(!upper.startsWith("META-INF/SIG-"), "Unsupported signature metadata");
                }
            }
            require(blockName != null && sfName != null, "Missing AAB signature pair");
            String blockStem = blockName.substring(0, blockName.lastIndexOf('.'));
            String sfStem = sfName.substring(0, sfName.lastIndexOf('.'));
            require(blockStem.equalsIgnoreCase(sfStem), "Orphan AAB signature metadata");
            try (InputStream input = jar.getInputStream(jar.getJarEntry(blockName))) {
                byte[] block = input.readNBytes(4 * 1024 * 1024 + 1);
                require(block.length <= 4 * 1024 * 1024, "Oversized signature block");
                verifySingleSignerInfo(block);
            }
            entries = jar.entries();
            byte[] buffer = new byte[65536];
            while (entries.hasMoreElements()) {
                JarEntry entry = entries.nextElement();
                if (entry.isDirectory()) continue;
                try (InputStream input = jar.getInputStream(entry)) {
                    while (input.read(buffer) != -1) { /* Fully verify entry digest. */ }
                }
                String name = entry.getName();
                if (name.equalsIgnoreCase("META-INF/MANIFEST.MF")
                        || name.equals(blockName) || name.equals(sfName)) continue;
                CodeSigner[] signers = entry.getCodeSigners();
                require(signers != null && signers.length == 1, "Unsigned or multiply-signed AAB payload");
                var certificates = signers[0].getSignerCertPath().getCertificates();
                require(!certificates.isEmpty() && certificates.get(0) instanceof X509Certificate,
                        "Missing AAB signer certificate");
                X509Certificate certificate = (X509Certificate) certificates.get(0);
                certificate.checkValidity();
                String actual = HexFormat.of().formatHex(
                        MessageDigest.getInstance("SHA-256").digest(certificate.getEncoded()));
                require(expected.equals(actual), "AAB signer pin mismatch");
                payloads++;
            }
        }
        require(payloads > 0, "AAB contains no signed payload");
        System.out.println("AAB cryptographic payload verification passed: " + payloads
                + " entries; exactly one pinned signer and one SignerInfo.");
    }
}
