# Disclosure of External Materials and AI Use
# External materials: SEC 2 v2.0 (curve parameters), Renes et al. 2016
#   (point formulas), The Keccak Reference v3.0 (hash).
# AI tools: Anthropic Claude Opus 5.5 and 5.6. This file was written by the
#   team together with the AI tools (design, coding, debugging).

"""Vectors for tb_forge_top.

Record = 71 lines of 64-bit hex:
  [0..3]   private key d          [4..7]   nonce k
  [8]      tx length in bytes     [9..48]  tx bytes packed into 40 words (first byte in [63:56])
  [49..56] expected pubkey x, y   [57..59] expected address words (as data_out)
  [60..67] expected r, s          [68]     expected v
  [69]     flags: bit0 low-s flip, bit1 R.y parity, bit2 v
  [70]     sign latency class: 0 empty tx, 1 normal, 2 length is a multiple of 136

Also writes top_vec_cfg.vh with NV_FILE and REC for the testbench.

Usage:
  python3 gen_top_vectors.py                       directed set only
  python3 gen_top_vectors.py --random 1000         directed set + 1000 random keys
  python3 gen_top_vectors.py --check 4
      --check N re-computes the first N vectors with the microcode golden model (slow)
"""
import argparse
import os
import random
import sys

P = 2 ** 256 - 2 ** 32 - 977
N = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141
GX = 0x79BE667EF9DCBBAC55A06295CE870B07029BFCDB2DCE28D959F2815B16F81798
GY = 0x483ADA7726A3C4655DA4FBFC0E1108A8FD17B448A68554199C47D08FFB10D4B8
MAX_WORDS = 40
REC = 71


def point_add(p1, p2):
    if p1 is None:
        return p2
    if p2 is None:
        return p1
    if p1[0] == p2[0]:
        if (p1[1] + p2[1]) % P == 0:
            return None
        lam = 3 * p1[0] * p1[0] * pow(2 * p1[1], P - 2, P) % P
    else:
        lam = (p2[1] - p1[1]) * pow(p2[0] - p1[0], P - 2, P) % P
    x3 = (lam * lam - p1[0] - p2[0]) % P
    return (x3, (lam * (p1[0] - x3) - p1[1]) % P)


def point_mul(k, pt):
    acc = None
    for i in range(255, -1, -1):
        acc = point_add(acc, acc)
        if (k >> i) & 1:
            acc = point_add(acc, pt)
    return acc


def words(v, n):
    return [(v >> (64 * (n - 1 - i))) & ((1 << 64) - 1) for i in range(n)]


def expected(d, k, tx, keccak256):
    x, y = point_mul(d, (GX, GY))
    addr = int.from_bytes(keccak256(x.to_bytes(32, "big") + y.to_bytes(32, "big"))[12:], "big")
    z = int.from_bytes(keccak256(tx), "big") % N
    rx, ry = point_mul(k, (GX, GY))
    r = rx % N
    s = pow(k, N - 2, N) * (z + r * d) % N
    flip = 1 if s > (N - 1) // 2 else 0
    if flip:
        s = N - s
    parity = ry & 1
    v = parity ^ flip
    assert rx < N and r != 0 and s != 0
    return x, y, addr, r, s, v, flip, parity


def record(d, k, tx, keccak256):
    x, y, addr, r, s, v, flip, parity = expected(d, k, tx, keccak256)
    padded = tx + bytes(MAX_WORDS * 8 - len(tx))
    rec = words(d, 4) + words(k, 4) + [len(tx)]
    rec += [int.from_bytes(padded[8 * i:8 * i + 8], "big") for i in range(MAX_WORDS)]
    rec += words(x, 4) + words(y, 4) + words(addr << 32, 3) + words(r, 4) + words(s, 4) + [v]
    rec += [flip | (parity << 1) | (v << 2)]
    rec += [0 if len(tx) == 0 else (2 if len(tx) % 136 == 0 else 1)]
    assert len(rec) == REC
    return rec, (flip, v)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--random", type=int, default=0)
    ap.add_argument("--seed", type=int, default=6470)
    ap.add_argument("--model", default=os.path.dirname(os.path.abspath(__file__)))
    ap.add_argument("--check", type=int, default=0)
    ap.add_argument("--out", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "TP", "top_vec.hex"))
    args = ap.parse_args()
    sys.path.insert(0, args.model)
    from keccak import keccak256
    from host import rfc6979_k
    rnd = random.Random(args.seed)

    keys = [1, 2, 3, 6, N - 1, N - 2, (N - 1) // 2, 1 << 255, (1 << 255) - 1, 1 << 128, (1 << 64) + 1,
            0x5555555555555555555555555555555555555555555555555555555555555555,
            0xAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA]
    lengths = [0, 1, 7, 8, 9, 52, 64, 120, 135, 136, 137, 271, 272, 273, 300, 320]
    cases = []
    for i, d in enumerate(keys):
        cases.append((d, lengths[i % len(lengths)], None))
    for i in range(len(keys), len(lengths)):
        cases.append((rnd.randrange(1, N), lengths[i], None))
    cases.append((rnd.randrange(1, N), 64, 1))
    cases.append((rnd.randrange(1, N), 64, N - 1))

    recs = []
    seen = set()
    for d, length, k in cases:
        tx = bytes(rnd.getrandbits(8) for _ in range(length))
        kk = k if k is not None else rfc6979_k(d, keccak256(tx))
        rec, fv = record(d, kk, tx, keccak256)
        recs.append(rec)
        seen.add(fv)
    tries = 0
    while len(seen) < 4 and tries < 200:
        d = rnd.randrange(1, N)
        tx = bytes(rnd.getrandbits(8) for _ in range(rnd.randrange(0, MAX_WORDS * 8 + 1)))
        rec, fv = record(d, rfc6979_k(d, keccak256(tx)), tx, keccak256)
        if fv not in seen:
            recs.append(rec)
            seen.add(fv)
        tries += 1
    n_directed = len(recs)
    for _ in range(args.random):
        d = rnd.randrange(1, N)
        tx = bytes(rnd.getrandbits(8) for _ in range(rnd.randrange(0, MAX_WORDS * 8 + 1)))
        rec, _ = record(d, rfc6979_k(d, keccak256(tx)), tx, keccak256)
        recs.append(rec)

    if args.check:
        from host import Wallet
        for rec in recs[:args.check]:
            d = int("".join("%016x" % w for w in rec[0:4]), 16)
            k = int("".join("%016x" % w for w in rec[4:8]), 16)
            length = rec[8]
            tx = b"".join(w.to_bytes(8, "big") for w in rec[9:9 + MAX_WORDS])[:length]
            w = Wallet(d)
            x, y = w.pubkey()
            st, (r, s, v) = w.sign_bytes(tx, k)
            assert words(x, 4) + words(y, 4) == rec[49:57], "pubkey differs from microcode model"
            assert words(r, 4) + words(s, 4) + [v] == rec[60:69], "signature differs from microcode model"
        print("checked", args.check, "vectors against the microcode model")

    with open(args.out, "w") as f:
        for rec in recs:
            for val in rec:
                f.write("%016x\n" % val)
    with open(os.path.join(os.path.dirname(os.path.abspath(args.out)), "top_vec_cfg.vh"), "w") as f:
        f.write("localparam NV_FILE = %d;\nlocalparam REC = %d;\n" % (len(recs), REC))
    print("%d vectors (%d directed, %d random), flip/v combos covered: %s" % (len(recs), n_directed, args.random, sorted(seen)))


if __name__ == "__main__":
    main()
