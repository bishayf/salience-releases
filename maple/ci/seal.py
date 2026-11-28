#!/usr/bin/env python3
"""Seal and open files for one Maple build on a GitHub Mac (28 Nov 2026).

    seal.py keygen <private key file> <public key file>
    seal.py seal <public key, base64> <in> <out>
    seal.py open <private key file> <in> <out>

WHY. This repo is public, so everything in it and in its run logs can be read by anyone. The app code must stay private. So the
runner makes a new key pair for each run and keeps the private half in memory and its temporary folder only. The cloud session
seals the app code to the public half, and the runner seals its log to a public key the cloud session gave it. A sealed file in
this repo is unreadable without a private key that never leaves the machine that made it.

The scheme: X25519, HKDF-SHA256 (info names the scheme and both public keys), AES-256-GCM with a random 12-byte nonce.
A sealed file is b"MB1" + the sender's one-time public key (32 bytes) + the nonce + the ciphertext with its tag."""
import base64, os, sys
from cryptography.hazmat.primitives.asymmetric.x25519 import X25519PrivateKey, X25519PublicKey
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.hashes import SHA256
from cryptography.hazmat.primitives.kdf.hkdf import HKDF
from cryptography.hazmat.primitives import serialization as ser

MAGIC = b"MB1"
RAW = dict(encoding=ser.Encoding.Raw, format=ser.PublicFormat.Raw)


def _key(shared, eph_pub, rcpt_pub):
    return HKDF(algorithm=SHA256(), length=32, salt=None, info=b"maple-build-v1" + eph_pub + rcpt_pub).derive(shared)


def keygen(priv_path, pub_path):
    k = X25519PrivateKey.generate()
    fd = os.open(priv_path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "wb") as f:
        f.write(k.private_bytes(ser.Encoding.Raw, ser.PrivateFormat.Raw, ser.NoEncryption()))
    with open(pub_path, "w") as f:
        f.write(base64.b64encode(k.public_key().public_bytes(**RAW)).decode() + "\n")


def seal(pub_b64, src, dst):
    rcpt = base64.b64decode(pub_b64.strip(), validate=True)
    if len(rcpt) != 32: sys.exit("seal.py: a public key is 32 bytes")
    eph = X25519PrivateKey.generate()
    eph_pub = eph.public_key().public_bytes(**RAW)
    nonce = os.urandom(12)
    data = open(src, "rb").read()
    ct = AESGCM(_key(eph.exchange(X25519PublicKey.from_public_bytes(rcpt)), eph_pub, rcpt)).encrypt(nonce, data, MAGIC)
    with open(dst, "wb") as f:
        f.write(MAGIC + eph_pub + nonce + ct)


def open_(priv_path, src, dst):
    k = X25519PrivateKey.from_private_bytes(open(priv_path, "rb").read())
    blob = open(src, "rb").read()
    if blob[:3] != MAGIC or len(blob) < 3 + 32 + 12 + 16: sys.exit("seal.py: not a sealed file")
    eph_pub, nonce, ct = blob[3:35], blob[35:47], blob[47:]
    rcpt = k.public_key().public_bytes(**RAW)
    data = AESGCM(_key(k.exchange(X25519PublicKey.from_public_bytes(eph_pub)), eph_pub, rcpt)).decrypt(nonce, ct, MAGIC)
    with open(dst, "wb") as f:
        f.write(data)


if __name__ == "__main__":
    a = sys.argv[1:]
    if a[:1] == ["keygen"] and len(a) == 3: keygen(a[1], a[2])
    elif a[:1] == ["seal"] and len(a) == 4: seal(a[1], a[2], a[3])
    elif a[:1] == ["open"] and len(a) == 4: open_(a[1], a[2], a[3])
    else: sys.exit(__doc__.split("\n\n")[0])
