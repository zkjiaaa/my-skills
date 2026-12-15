"""Read-only certificate material and strict TLS fingerprint auditing."""

import argparse
import datetime as dt
import json
from pathlib import Path
import re
import socket
import ssl
import sys

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec, rsa

BJT = dt.timezone(dt.timedelta(hours=8))
UTC = dt.timezone.utc
LABEL = re.compile(r'[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\Z')


class AuditInputError(Exception):
    """Contains only a safe fixed error code, never raw material."""


def dns_name(value, allow_wildcard=False):
    value = value.rstrip('.').lower()
    wildcard = allow_wildcard and value.startswith('*.')
    suffix = value[2:] if wildcard else value
    try:
        suffix = suffix.encode('idna').decode('ascii')
    except UnicodeError:
        raise AuditInputError('invalid_dns_name') from None
    if not suffix or len(suffix) > 253 or not all(LABEL.fullmatch(part) for part in suffix.split('.')):
        raise AuditInputError('invalid_dns_name')
    return '*.' + suffix if wildcard else suffix


def covers(pattern, hostname):
    try:
        pattern = dns_name(pattern, allow_wildcard=True)
        hostname = dns_name(hostname, allow_wildcard=True)
    except AuditInputError:
        return False
    if pattern == hostname:
        return True
    return (pattern.startswith('*.') and not hostname.startswith('*.')
            and hostname.endswith(pattern[1:]) and hostname.count('.') == pattern.count('.'))


def fingerprint(value, length):
    if value is None:
        return None
    normalized = re.sub(r'[:\s]', '', value).upper()
    if not re.fullmatch(r'[A-F0-9]{' + str(length) + '}', normalized):
        raise AuditInputError('invalid_expected_fingerprint_format')
    return normalized


def is_ca(certificate):
    try:
        return certificate.extensions.get_extension_for_class(x509.BasicConstraints).value.ca
    except x509.ExtensionNotFound:
        return False


def metadata(certificate, now=None):
    now = now or dt.datetime.now(UTC)
    before = certificate.not_valid_before.replace(tzinfo=UTC)
    after = certificate.not_valid_after.replace(tzinfo=UTC)
    try:
        domains = sorted(certificate.extensions.get_extension_for_class(x509.SubjectAlternativeName)
                         .value.get_values_for_type(x509.DNSName))
    except x509.ExtensionNotFound:
        domains = []
    public_key = certificate.public_key()
    algorithm = ('RSA' if isinstance(public_key, rsa.RSAPublicKey)
                 else 'ECDSA' if isinstance(public_key, ec.EllipticCurvePublicKey)
                 else type(public_key).__name__)
    return {'domains': domains, 'serialNumberHex': format(certificate.serial_number, 'X'),
            'publicKeyAlgorithm': algorithm, 'publicKeySize': getattr(public_key, 'key_size', None),
            'publicKeyCurve': public_key.curve.name if isinstance(public_key, ec.EllipticCurvePublicKey) else None,
            'fingerprintSHA256': certificate.fingerprint(hashes.SHA256()).hex().upper(),
            'fingerprintSHA1': certificate.fingerprint(hashes.SHA1()).hex().upper(),
            'notBeforeUTC': before.isoformat(), 'expiresAtUTC': after.isoformat(),
            'notBeforeBeijing': before.astimezone(BJT).isoformat(),
            'expiresAtBeijing': after.astimezone(BJT).isoformat(),
            'validNow': before <= now < after}


def expected_match(data, expected_sha256=None, expected_sha1=None):
    expected_sha256 = fingerprint(expected_sha256, 64)
    expected_sha1 = fingerprint(expected_sha1, 40)
    if expected_sha256 is None and expected_sha1 is None:
        return None
    return ((expected_sha256 is None or data['fingerprintSHA256'] == expected_sha256)
            and (expected_sha1 is None or data['fingerprintSHA1'] == expected_sha1))


def public_bytes(public_key):
    return public_key.public_bytes(serialization.Encoding.DER, serialization.PublicFormat.SubjectPublicKeyInfo)


def audit_material(cert_path, key_path=None, domains=(), expected_sha256=None, expected_sha1=None, now=None):
    try:
        certificates = x509.load_pem_x509_certificates(Path(cert_path).read_bytes())
        leaves = [certificate for certificate in certificates if not is_ca(certificate)]
        if len(leaves) != 1:
            raise AuditInputError('exactly_one_leaf_certificate_required')
        leaf = leaves[0]
        key_matched = None
        if key_path is not None:
            key = serialization.load_pem_private_key(Path(key_path).read_bytes(), password=None)
            key_matched = public_bytes(leaf.public_key()) == public_bytes(key.public_key())
            del key
    except AuditInputError:
        raise
    except Exception:
        raise AuditInputError('certificate_or_key_material_unreadable') from None
    data = metadata(leaf, now=now)
    coverage = [{'domain': name, 'covered': any(covers(pattern, name) for pattern in data['domains'])}
                for name in domains]
    matched = expected_match(data, expected_sha256, expected_sha1)
    passed = (data['validNow'] and bool(data['domains']) and key_matched is not False
              and matched is not False and all(row['covered'] for row in coverage))
    return {'operation': 'inspect', 'passed': passed, 'certificate': data,
            'certificateCountInPEM': len(certificates), 'privateKeyMatched': key_matched,
            'expectedFingerprintMatched': matched, 'requestedDomainCoverage': coverage,
            'certificateChainTrustVerified': False}


def probe_tls(server_name, connect_host=None, port=443, expected_sha256=None, expected_sha1=None, timeout=8):
    expected_sha256 = fingerprint(expected_sha256, 64)
    expected_sha1 = fingerprint(expected_sha1, 40)
    if expected_sha256 is None and expected_sha1 is None:
        raise AuditInputError('expected_fingerprint_required_for_probe')
    if not 1 <= port <= 65535 or timeout <= 0:
        raise AuditInputError('invalid_port_or_timeout')
    row = {'operation': 'probe', 'serverName': server_name, 'connectHost': connect_host or server_name,
           'port': port, 'passed': False, 'validatedTLS': False, 'expectedFingerprintMatched': False}
    try:
        server_name = dns_name(server_name)
    except AuditInputError:
        row.update(errorStage='input_validation', errorCode='invalid_dns_name', verifyCode=None)
        return row
    row['serverName'] = server_name
    try:
        context = ssl.create_default_context()
        if context.verify_mode != ssl.CERT_REQUIRED or not context.check_hostname:
            raise AuditInputError('strict_tls_context_required')
        with socket.create_connection((row['connectHost'], port), timeout=timeout) as tcp:
            with context.wrap_socket(tcp, server_hostname=server_name) as tls:
                data = metadata(x509.load_der_x509_certificate(tls.getpeercert(binary_form=True)))
                matched = expected_match(data, expected_sha256, expected_sha1)
                row.update(validatedTLS=True, passed=bool(matched), expectedFingerprintMatched=matched,
                           certificate=data, tlsVersion=tls.version(), peerAddress=tls.getpeername()[0])
    except AuditInputError:
        raise
    except Exception as error:
        row.update(errorStage='connection_or_tls', errorType=type(error).__name__, verifyCode=getattr(error, 'verify_code', None),
                   verifyMessage=getattr(error, 'verify_message', None))
    return row


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    subcommands = parser.add_subparsers(dest='operation', required=True)
    inspect = subcommands.add_parser('inspect', help='Inspect certificate material without printing secrets')
    inspect.add_argument('--cert', required=True)
    inspect.add_argument('--key')
    inspect.add_argument('--domain', action='append', default=[])
    probe = subcommands.add_parser('probe', help='Verify chain, hostname and expected leaf fingerprint')
    probe.add_argument('--server-name', required=True)
    probe.add_argument('--connect-host')
    probe.add_argument('--port', type=int, default=443)
    probe.add_argument('--timeout', type=float, default=8)
    for command in [inspect, probe]:
        command.add_argument('--expected-sha256')
        command.add_argument('--expected-sha1')
        command.add_argument('--output', help='Create a new public JSON report; existing files are never overwritten')
    args = parser.parse_args(argv)
    try:
        if args.operation == 'inspect':
            row = audit_material(args.cert, args.key, args.domain, args.expected_sha256, args.expected_sha1)
        else:
            row = probe_tls(args.server_name, args.connect_host, args.port,
                            args.expected_sha256, args.expected_sha1, args.timeout)
        row['checkedAtBeijing'] = dt.datetime.now(BJT).isoformat()
        rendered = json.dumps(row, ensure_ascii=False, indent=2) + '\n'
        if args.output:
            try:
                with Path(args.output).open('x', encoding='utf-8') as report:
                    report.write(rendered)
            except FileExistsError:
                raise AuditInputError('output_file_already_exists') from None
            except OSError:
                raise AuditInputError('output_file_unwritable') from None
        print(rendered, end='')
        return 0 if row['passed'] else 2
    except AuditInputError as error:
        print(json.dumps({'operation': args.operation, 'passed': False, 'errorCode': str(error)}))
        return 1


if __name__ == '__main__':
    if hasattr(sys.stdout, 'reconfigure'):
        sys.stdout.reconfigure(encoding='utf-8')
    raise SystemExit(main())
