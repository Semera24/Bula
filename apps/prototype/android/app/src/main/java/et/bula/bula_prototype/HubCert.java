package et.bula.bula_prototype;

import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.SecureRandom;
import java.security.Signature;
import java.security.spec.ECGenParameterSpec;
import java.text.SimpleDateFormat;
import java.util.Base64;
import java.util.Date;
import java.util.Locale;
import java.util.TimeZone;

/**
 * The hub phone's own TLS certificate (stage 3, D-44): a new P-256 key and
 * a self-signed X.509 v3 certificate, made once when the café is created.
 * Other phones pin its SHA-256 at pairing, so no certificate authority is
 * involved. Key generation and signing use the platform's own crypto; only
 * the certificate's DER layout is written here.
 *
 * Plain Java with no Android imports, so the same file is tested on a
 * desktop JDK (apps/prototype/test/hub_cert_test.dart runs main()).
 */
public final class HubCert {
    private HubCert() {}

    private static final long YEAR_MS = 365L * 24 * 60 * 60 * 1000;

    /** Returns {certificate PEM, PKCS#8 private key PEM}. */
    public static String[] make(String commonName) throws Exception {
        KeyPairGenerator g = KeyPairGenerator.getInstance("EC");
        g.initialize(new ECGenParameterSpec("secp256r1"), new SecureRandom());
        KeyPair kp = g.generateKeyPair();

        byte[] serial = new byte[16];
        new SecureRandom().nextBytes(serial);
        serial[0] = (byte) ((serial[0] & 0x3F) | 0x40); // positive, no zero lead

        long now = System.currentTimeMillis();
        byte[] name = name(commonName);
        byte[] alg = seq(OID_ECDSA_SHA256);
        byte[] tbs = seq(
                tlv(0xA0, tlv(0x02, new byte[] {2})), // version 3
                tlv(0x02, serial),
                alg,
                name,
                seq(utcTime(new Date(now - 24L * 60 * 60 * 1000)),
                        utcTime(new Date(now + 20 * YEAR_MS))),
                name,
                kp.getPublic().getEncoded()); // SubjectPublicKeyInfo

        Signature s = Signature.getInstance("SHA256withECDSA");
        s.initSign(kp.getPrivate());
        s.update(tbs);
        byte[] sig = s.sign();
        byte[] bits = new byte[sig.length + 1]; // no unused bits
        System.arraycopy(sig, 0, bits, 1, sig.length);
        byte[] cert = seq(tbs, alg, tlv(0x03, bits));

        return new String[] {
            pem("CERTIFICATE", cert),
            pem("PRIVATE KEY", kp.getPrivate().getEncoded()),
        };
    }

    // ecdsa-with-SHA256, 1.2.840.10045.4.3.2
    private static final byte[] OID_ECDSA_SHA256 = {
        0x06, 0x08, 0x2A, (byte) 0x86, 0x48, (byte) 0xCE, 0x3D, 0x04, 0x03, 0x02
    };
    // commonName, 2.5.4.3
    private static final byte[] OID_CN = {0x06, 0x03, 0x55, 0x04, 0x03};

    private static byte[] name(String cn) {
        byte[] value = tlv(0x0C, cn.getBytes(StandardCharsets.UTF_8));
        // Name ::= SEQUENCE { SET { SEQUENCE { commonName, UTF8String } } }
        return seq(tlv(0x31, seq(OID_CN, value)));
    }

    private static byte[] utcTime(Date d) {
        SimpleDateFormat f = new SimpleDateFormat("yyMMddHHmmss'Z'", Locale.ROOT);
        f.setTimeZone(TimeZone.getTimeZone("UTC"));
        return tlv(0x17, f.format(d).getBytes(StandardCharsets.US_ASCII));
    }

    private static byte[] seq(byte[]... parts) {
        return tlv(0x30, cat(parts));
    }

    private static byte[] cat(byte[]... parts) {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        for (byte[] p : parts) out.write(p, 0, p.length);
        return out.toByteArray();
    }

    /** DER tag, definite length, value. */
    private static byte[] tlv(int tag, byte[] value) {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        out.write(tag);
        int n = value.length;
        if (n < 0x80) {
            out.write(n);
        } else if (n <= 0xFF) {
            out.write(0x81);
            out.write(n);
        } else if (n <= 0xFFFF) {
            out.write(0x82);
            out.write(n >> 8);
            out.write(n & 0xFF);
        } else {
            throw new IllegalArgumentException("too long");
        }
        out.write(value, 0, n);
        return out.toByteArray();
    }

    private static String pem(String type, byte[] der) {
        String b64 = Base64.getMimeEncoder(64, new byte[] {'\n'}).encodeToString(der);
        return "-----BEGIN " + type + "-----\n" + b64 + "\n-----END " + type + "-----\n";
    }

    /** Desktop test: prints the certificate PEM, then the key PEM. */
    public static void main(String[] args) throws Exception {
        String[] pems = make(args.length > 0 ? args[0] : "bula-hub");
        System.out.print(pems[0]);
        System.out.print(pems[1]);
    }
}
