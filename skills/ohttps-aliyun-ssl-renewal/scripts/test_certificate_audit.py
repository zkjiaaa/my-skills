"""Offline tests using synthetic certificates and loopback TLS only."""

from contextlib import contextmanager, redirect_stdout
import datetime as dt
import io
from pathlib import Path
import socket
import ssl
import tempfile
import threading
import unittest
from unittest.mock import patch

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec, rsa
from cryptography.x509.oid import ExtendedKeyUsageOID, NameOID

import certificate_audit as audit


def private_bytes(key):
    return key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8,
                             serialization.NoEncryption())


@contextmanager
def loopback_server(cert_path, key_path):
    server_context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    server_context.load_cert_chain(cert_path, key_path)
    listener = socket.socket()
    listener.bind(('127.0.0.1', 0))
    listener.listen(1)
    listener.settimeout(3)
    port = listener.getsockname()[1]

    def serve():
        try:
            client, _ = listener.accept()
            with client:
                client.settimeout(3)
                with server_context.wrap_socket(client, server_side=True) as tls:
                    tls.recv(1)
        except (ssl.SSLError, OSError):
            pass
        finally:
            listener.close()

    thread = threading.Thread(target=serve, daemon=True)
    thread.start()
    try:
        yield port
    finally:
        thread.join(timeout=4)
        listener.close()
        if thread.is_alive():
            raise AssertionError('Synthetic loopback TLS server did not finish')


class CertificateAuditTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temporary = tempfile.TemporaryDirectory(prefix='ssl-skill-audit-')
        cls.base = Path(cls.temporary.name).resolve()
        if cls.base.parent != Path(tempfile.gettempdir()).resolve() or not cls.base.name.startswith('ssl-skill-audit-'):
            raise RuntimeError('Synthetic test directory is outside its intended temporary root')
        cls.now = dt.datetime.now(dt.timezone.utc)
        cls.ca_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
        cls.ca_name = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, 'Offline SSL skill test CA')])
        cls.ca = (x509.CertificateBuilder().subject_name(cls.ca_name).issuer_name(cls.ca_name)
                  .public_key(cls.ca_key.public_key()).serial_number(x509.random_serial_number())
                  .not_valid_before(cls.now - dt.timedelta(days=1)).not_valid_after(cls.now + dt.timedelta(days=30))
                  .add_extension(x509.BasicConstraints(ca=True, path_length=None), critical=True)
                  .add_extension(x509.KeyUsage(digital_signature=True, content_commitment=False, key_encipherment=False,
                                              data_encipherment=False, key_agreement=False, key_cert_sign=True,
                                              crl_sign=True, encipher_only=None, decipher_only=None), critical=True)
                  .sign(cls.ca_key, hashes.SHA256()))
        cls.ca_path = cls.base / 'test-ca.pem'
        cls.ca_path.write_bytes(cls.ca.public_bytes(serialization.Encoding.PEM))
        cls.key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
        cls.key_path = cls.base / 'leaf.key.pem'
        cls.key_path.write_bytes(private_bytes(cls.key))
        cls.leaf = cls.issue(['*.example.com', 'example.com'])
        cls.cert_path = cls.base / 'fullchain.pem'
        cls.cert_path.write_bytes(cls.leaf.public_bytes(serialization.Encoding.PEM)
                                  + cls.ca.public_bytes(serialization.Encoding.PEM))
        cls.sha256 = cls.leaf.fingerprint(hashes.SHA256()).hex().upper()

    @classmethod
    def tearDownClass(cls):
        cls.temporary.cleanup()

    @classmethod
    def issue(cls, domains, start=None, end=None, key=None):
        return (x509.CertificateBuilder()
                .subject_name(x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, domains[-1])]))
                .issuer_name(cls.ca_name).public_key((key or cls.key).public_key()).serial_number(x509.random_serial_number())
                .not_valid_before(start or cls.now - dt.timedelta(hours=1))
                .not_valid_after(end or cls.now + dt.timedelta(days=10))
                .add_extension(x509.BasicConstraints(ca=False, path_length=None), critical=True)
                .add_extension(x509.SubjectAlternativeName([x509.DNSName(domain) for domain in domains]), critical=False)
                .add_extension(x509.ExtendedKeyUsage([ExtendedKeyUsageOID.SERVER_AUTH]), critical=False)
                .sign(cls.ca_key, hashes.SHA256()))

    def test_matching_material_and_beijing_time(self):
        row = audit.audit_material(self.cert_path, self.key_path, ['example.com', 'www.example.com'], self.sha256)
        self.assertTrue(row['passed'])
        self.assertTrue(row['privateKeyMatched'])
        self.assertEqual(row['certificateCountInPEM'], 2)
        self.assertTrue(row['certificate']['expiresAtBeijing'].endswith('+08:00'))
        self.assertFalse(row['certificateChainTrustVerified'])
        self.assertEqual(row['certificate']['publicKeyAlgorithm'], 'RSA')
        self.assertEqual(row['certificate']['publicKeySize'], 2048)

    def test_ecdsa_material_reports_algorithm_and_curve(self):
        key = ec.generate_private_key(ec.SECP256R1())
        cert_path = self.base / 'ecdsa.pem'
        key_path = self.base / 'ecdsa.key.pem'
        cert_path.write_bytes(self.issue(['example.com'], key=key).public_bytes(serialization.Encoding.PEM))
        key_path.write_bytes(private_bytes(key))
        row = audit.audit_material(cert_path, key_path, ['example.com'])
        self.assertTrue(row['passed'])
        self.assertEqual(row['certificate']['publicKeyAlgorithm'], 'ECDSA')
        self.assertEqual(row['certificate']['publicKeyCurve'], 'secp256r1')

    def test_leaf_identification_is_independent_of_chain_order(self):
        path = self.base / 'root-first.pem'
        path.write_bytes(self.ca.public_bytes(serialization.Encoding.PEM) + self.leaf.public_bytes(serialization.Encoding.PEM))
        row = audit.audit_material(path, self.key_path, expected_sha256=self.sha256)
        self.assertTrue(row['passed'])
        self.assertEqual(row['certificate']['fingerprintSHA256'], self.sha256)

    def test_mismatched_private_key_fails_without_secret_output(self):
        other_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
        path = self.base / 'other.key.pem'
        path.write_bytes(private_bytes(other_key))
        row = audit.audit_material(self.cert_path, path)
        self.assertFalse(row['passed'])
        self.assertFalse(row['privateKeyMatched'])
        self.assertNotIn('PRIVATE KEY', str(row))

    def test_wildcard_coverage_rejects_apex_depth_and_underscore(self):
        self.assertTrue(audit.covers('*.example.com', 'www.example.com'))
        self.assertFalse(audit.covers('*.example.com', 'example.com'))
        self.assertFalse(audit.covers('*.example.com', 'x.y.example.com'))
        self.assertFalse(audit.covers('*.example.com', 'video_test.example.com'))
        self.assertTrue(audit.covers('example.com', 'EXAMPLE.COM.'))

    def test_uncovered_requested_domain_fails(self):
        row = audit.audit_material(self.cert_path, domains=['x.y.example.com'])
        self.assertFalse(row['passed'])
        self.assertFalse(row['requestedDomainCoverage'][0]['covered'])

    def test_expired_and_not_yet_valid_material_fail(self):
        for suffix, start, end in [('expired', self.now-dt.timedelta(days=5), self.now-dt.timedelta(days=1)),
                                   ('future', self.now+dt.timedelta(days=1), self.now+dt.timedelta(days=5))]:
            path = self.base / (suffix+'.pem')
            path.write_bytes(self.issue(['example.com'], start, end).public_bytes(serialization.Encoding.PEM))
            self.assertFalse(audit.audit_material(path, now=self.now)['passed'])

    def test_two_leaf_certificates_are_ambiguous(self):
        path = self.base / 'ambiguous.pem'
        path.write_bytes(self.leaf.public_bytes(serialization.Encoding.PEM)
                         + self.issue(['other.example.com']).public_bytes(serialization.Encoding.PEM))
        with self.assertRaisesRegex(audit.AuditInputError, 'exactly_one_leaf_certificate_required'):
            audit.audit_material(path, self.key_path)

    def test_expected_fingerprint_mismatch_fails(self):
        row = audit.audit_material(self.cert_path, expected_sha256='0'*64)
        self.assertFalse(row['passed'])
        self.assertFalse(row['expectedFingerprintMatched'])

    def test_invalid_material_error_is_sanitized(self):
        path = self.base / 'invalid.pem'
        path.write_text('SYNTHETIC_SECRET_MARKER', encoding='utf-8')
        output = io.StringIO()
        with redirect_stdout(output):
            status = audit.main(['inspect', '--cert', str(path)])
        self.assertEqual(status, 1)
        self.assertNotIn('SYNTHETIC_SECRET_MARKER', output.getvalue())
        self.assertNotIn('Traceback', output.getvalue())

    def test_output_never_overwrites_an_existing_private_key(self):
        original = self.key_path.read_bytes()
        output = io.StringIO()
        with redirect_stdout(output):
            status = audit.main(['inspect', '--cert', str(self.cert_path), '--output', str(self.key_path)])
        self.assertEqual(status, 1)
        self.assertEqual(self.key_path.read_bytes(), original)
        self.assertIn('output_file_already_exists', output.getvalue())

    def test_probe_requires_a_valid_expected_fingerprint_before_connection(self):
        with patch.object(audit.socket, 'create_connection') as connection:
            with self.assertRaises(audit.AuditInputError):
                audit.probe_tls('www.example.com')
            with self.assertRaises(audit.AuditInputError):
                audit.probe_tls('www.example.com', expected_sha256='invalid')
            connection.assert_not_called()

    def test_loopback_probe_validates_sni_chain_and_fingerprint(self):
        trusted = ssl.create_default_context(cafile=str(self.ca_path))
        with loopback_server(self.cert_path, self.key_path) as port:
            with patch.object(audit.ssl, 'create_default_context', return_value=trusted):
                row = audit.probe_tls('www.example.com', '127.0.0.1', port, self.sha256)
        self.assertTrue(row['passed'])
        self.assertTrue(row['validatedTLS'])
        self.assertEqual(row['peerAddress'], '127.0.0.1')

    def test_invalid_dns_probe_preserves_target_without_fabricating_tls_error(self):
        with patch.object(audit.socket, 'create_connection') as connection:
            row = audit.probe_tls('video_test.example.com', '127.0.0.1', expected_sha256=self.sha256)
            connection.assert_not_called()
        self.assertFalse(row['passed'])
        self.assertEqual(row['serverName'], 'video_test.example.com')
        self.assertEqual(row['errorStage'], 'input_validation')
        self.assertEqual(row['errorCode'], 'invalid_dns_name')
        self.assertIsNone(row['verifyCode'])

    def test_trusted_old_fingerprint_does_not_count_as_new(self):
        trusted = ssl.create_default_context(cafile=str(self.ca_path))
        with loopback_server(self.cert_path, self.key_path) as port:
            with patch.object(audit.ssl, 'create_default_context', return_value=trusted):
                row = audit.probe_tls('www.example.com', '127.0.0.1', port, '0'*64)
        self.assertTrue(row['validatedTLS'])
        self.assertFalse(row['passed'])
        self.assertFalse(row['expectedFingerprintMatched'])

    def test_hostname_mismatch_is_rejected(self):
        trusted = ssl.create_default_context(cafile=str(self.ca_path))
        with loopback_server(self.cert_path, self.key_path) as port:
            with patch.object(audit.ssl, 'create_default_context', return_value=trusted):
                row = audit.probe_tls('different.invalid', '127.0.0.1', port, self.sha256)
        self.assertFalse(row['passed'])
        self.assertFalse(row['validatedTLS'])
        self.assertEqual(row['errorType'], 'SSLCertVerificationError')

    def test_untrusted_chain_is_rejected(self):
        with loopback_server(self.cert_path, self.key_path) as port:
            row = audit.probe_tls('www.example.com', '127.0.0.1', port, self.sha256)
        self.assertFalse(row['passed'])
        self.assertFalse(row['validatedTLS'])
        self.assertEqual(row['errorType'], 'SSLCertVerificationError')


if __name__ == '__main__':
    unittest.main(verbosity=2)
