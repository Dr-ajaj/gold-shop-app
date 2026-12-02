#!/usr/bin/env python3
"""Derive the Android release signing key from one secret seed.

Android only installs an update over an existing app when both APKs are signed
with the SAME certificate. CI runners have no persistent key, so this script
rebuilds the very same RSA key + self-signed certificate from the secret
ANDROID_KEY_SEED on every run (deterministic prime search + fixed certificate
fields), writes a PKCS#12 keystore and android/key.properties.

Usage (CI): ANDROID_KEY_SEED=... python3 tool/derive_android_key.py OUT_DIR
Never print or log the seed.
"""
import datetime
import hashlib
import hmac
import os
import sys

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.hazmat.primitives.serialization import pkcs12
from cryptography.x509.oid import NameOID


class Drbg:
    """HMAC-SHA256 counter stream (deterministic for a given seed)."""

    def __init__(self, seed: bytes, label: bytes):
        self.key = hmac.new(seed, b"gold-shop-android-key:" + label, hashlib.sha256).digest()
        self.n = 0

    def bytes(self, k: int) -> bytes:
        out = b""
        while len(out) < k:
            out += hmac.new(self.key, self.n.to_bytes(8, "big"), hashlib.sha256).digest()
            self.n += 1
        return out[:k]

    def below(self, top: int) -> int:
        k = (top.bit_length() + 7) // 8 + 8
        return int.from_bytes(self.bytes(k), "big") % top


SMALL = [p for p in range(3, 2000) if all(p % d for d in range(2, int(p ** 0.5) + 1))]


def is_probable_prime(n: int, rng: Drbg, rounds: int = 48) -> bool:
    if n < 2:
        return False
    for p in SMALL:
        if n % p == 0:
            return n == p
    d, s = n - 1, 0
    while d % 2 == 0:
        d //= 2
        s += 1
    for _ in range(rounds):
        a = 2 + rng.below(n - 3)
        x = pow(a, d, n)
        if x in (1, n - 1):
            continue
        for _ in range(s - 1):
            x = pow(x, 2, n)
            if x == n - 1:
                break
        else:
            return False
    return True


def prime(rng: Drbg, bits: int, e: int) -> int:
    while True:
        c = int.from_bytes(rng.bytes(bits // 8), "big")
        c |= (3 << (bits - 2)) | 1  # top two bits set -> full-size modulus
        if c % e != 1 and is_probable_prime(c, rng):
            return c


def derive(seed: bytes):
    e = 65537
    p = prime(Drbg(seed, b"p"), 1536, e)
    q = prime(Drbg(seed, b"q"), 1536, e)
    if p < q:
        p, q = q, p
    n = p * q
    d = pow(e, -1, (p - 1) * (q - 1))
    priv = rsa.RSAPrivateNumbers(
        p=p, q=q, d=d,
        dmp1=d % (p - 1), dmq1=d % (q - 1), iqmp=pow(q, -1, p),
        public_numbers=rsa.RSAPublicNumbers(e, n),
    ).private_key()
    name = x509.Name([
        x509.NameAttribute(NameOID.COMMON_NAME, "Dr-ajaj"),
        x509.NameAttribute(NameOID.ORGANIZATION_NAME, "Dr-ajaj"),
    ])
    serial = int.from_bytes(hashlib.sha256(seed + b"serial").digest()[:16], "big") | 1
    cert = (
        x509.CertificateBuilder()
        .subject_name(name).issuer_name(name)
        .public_key(priv.public_key())
        .serial_number(serial)
        .not_valid_before(datetime.datetime(2026, 1, 1, tzinfo=datetime.timezone.utc))
        .not_valid_after(datetime.datetime(2126, 1, 1, tzinfo=datetime.timezone.utc))
        .sign(priv, hashes.SHA256())  # RSA PKCS#1 v1.5 is deterministic
    )
    return priv, cert


def main():
    seed = os.environ.get("ANDROID_KEY_SEED", "").encode()
    if len(seed) < 12:
        sys.exit("ANDROID_KEY_SEED missing or too short (>= 12 characters)")
    out = sys.argv[1] if len(sys.argv) > 1 else "."
    priv, cert = derive(seed)
    pw = hashlib.sha256(seed + b"store").hexdigest()[:32]
    p12 = pkcs12.serialize_key_and_certificates(
        b"goldshop", priv, cert, None, serialization.BestAvailableEncryption(pw.encode()))
    ks = os.path.join(out, "release.p12")
    with open(ks, "wb") as f:
        f.write(p12)
    with open(os.path.join("android", "key.properties"), "w") as f:
        f.write(f"storeFile={os.path.abspath(ks)}\nstorePassword={pw}\nkeyAlias=goldshop\nkeyPassword={pw}\n")
    fp = cert.fingerprint(hashes.SHA256()).hex()
    print("Android release key ready, certificate SHA-256", ":".join(fp[i:i + 2] for i in range(0, 8, 2)) + "...")


if __name__ == "__main__":
    main()
