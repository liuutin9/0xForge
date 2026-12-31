# Disclosure of External Materials and AI Use
# External materials: SEC 2 v2.0 (curve parameters), Renes et al. 2016
#   (point formulas), The Keccak Reference v3.0 (hash).
# AI tools: Anthropic Claude Opus 5.5 and 5.6. This file was written by the
#   team together with the AI tools (design, coding, debugging).

"""Vectors for tb_sequencer: d, k, z, pub_x, pub_y, r, s, v (one 256-bit value per line, hex).

Usage: python3 gen_seq_vectors.py [number of keys, default 4]
Compile tb_sequencer with +define+NV=<number of keys> when it is not 4.
"""
import os
import random
import sys

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
from gen_top_vectors import N, expected
from keccak import keccak256

count = int(sys.argv[1]) if len(sys.argv) > 1 else 4
rnd = random.Random(4292)
flips = 0
with open(os.path.join(here, "TP", "seq_vec.hex"), "w") as f:
    for d in [1, 6, N - 1] + [rnd.randrange(1, N) for _ in range(count - 3)]:
        tx = bytes(rnd.getrandbits(8) for _ in range(64))
        k = rnd.randrange(1, N)
        z = int.from_bytes(keccak256(tx), "big")
        x, y, addr, r, s, v, flip, parity = expected(d, k, tx, keccak256)
        flips += flip
        for val in (d, k, z, x, y, r, s, v):
            f.write("%064x\n" % val)
print(count, "vectors,", flips, "with low-s flip")
