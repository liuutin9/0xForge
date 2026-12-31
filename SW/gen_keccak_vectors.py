# Disclosure of External Materials and AI Use
# External materials: SEC 2 v2.0 (curve parameters), Renes et al. 2016
#   (point formulas), The Keccak Reference v3.0 (hash).
# AI tools: Anthropic Claude Opus 5.5 and 5.6. This file was written by the
#   team together with the AI tools (design, coding, debugging).

"""Vectors for tb_keccak.

Each record is 1 + MAX_WORDS + 4 lines of 64-bit hex:
  line 0             message length in bytes
  lines 1..MAX_WORDS message packed into words, first byte in [63:56], zero padded
  last 4 lines       expected Keccak-256 digest, most significant word first

Also writes keccak_vec_cfg.vh with NV for the testbench.

Usage: python3 gen_keccak_vectors.py
"""
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from keccak import keccak256

MAX_WORDS = 40
rnd = random.Random(4292)

msgs = [b"", b"abc"]
for n in [1, 7, 8, 9, 64, 127, 128, 129, 135, 136, 137, 143, 144, 271, 272, 273, 280, 300, 320]:
    msgs.append(bytes(rnd.getrandbits(8) for _ in range(n)))
for bit in range(512):
    msgs.append((1 << bit).to_bytes(64, "big"))
msgs.append(b"\xff" * 136)
msgs.append(b"\xff" * 135)
for _ in range(20):
    n = rnd.randrange(0, MAX_WORDS * 8 + 1)
    msgs.append(bytes(rnd.getrandbits(8) for _ in range(n)))

KAT = {b"": "c5d2460186f7233c927e7db2dcc703c0e500b653ca82273b7bfad8045d85a470",
       b"abc": "4e03657aea45a94fc7d47ba826c8d667c0d1e6e33a64a036ec44f58fa12d6c45"}
for m, hexd in KAT.items():
    assert keccak256(m).hex() == hexd, "model fails the Keccak-256 known-answer test"

try:
    from Crypto.Hash import keccak as ref
except ImportError:
    ref = None

with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "TP", "keccak_vec.hex"), "w") as f:
    for m in msgs:
        d = keccak256(m)
        if ref is not None:
            h = ref.new(digest_bits=256)
            h.update(m)
            assert h.digest() == d
        f.write(f"{len(m):016x}\n")
        padded = m + bytes(MAX_WORDS * 8 - len(m))
        for i in range(MAX_WORDS):
            f.write(padded[8 * i:8 * i + 8].hex() + "\n")
        for i in range(4):
            f.write(d[8 * i:8 * i + 8].hex() + "\n")
with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "TP", "keccak_vec_cfg.vh"), "w") as f:
    f.write("localparam NV = %d;\n" % len(msgs))
print(len(msgs), "vectors (512 walking-one), known-answer test passed", "(cross-checked with pycryptodome)" if ref else "")
