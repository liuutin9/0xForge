# Disclosure of External Materials and AI Use
# External materials: SEC 2 v2.0 (curve parameters), Renes et al. 2016
#   (point formulas), The Keccak Reference v3.0 (hash).
# AI tools: Anthropic Claude Opus 5.5 and 5.6. This file was written by the
#   team together with the AI tools (design, coding, debugging).

"""Modular Arithmetic Unit.

Only operations that map directly onto hardware are used:
  * 64x64 -> 128-bit limb multiply (the single shared multiplier)
  * wide add / subtract with carry-out or borrow
  * shifts / bit slicing

Python big ints are used only as a convenient container for the wide
accumulators; every multiply goes through `limb_mul`, which is counted.

Each call records coverage events (internal conditions that random testing
rarely hits) in `ModArith.cov`, mirroring the functional-coverage points in
the verification plan.
"""

from collections import Counter

from params import (
    P, N, C_P, C_N, MASK64, MASK256, LIMBS, FOLD_SCHEDULE, HALF_N,
    LAT_MUL_OVERHEAD, LAT_ADD, LAT_LOWS,
)

MODULI = {"p": (P, C_P), "n": (N, C_N)}


def to_limbs(x, count):
    return [(x >> (64 * i)) & MASK64 for i in range(count)]


def limb_count(x):
    return max(1, (x.bit_length() + 63) // 64)


class ModArith:
    def __init__(self):
        self.cov = Counter()
        self.limb_products = 0

    def limb_mul(self, a, b):
        assert 0 <= a <= MASK64 and 0 <= b <= MASK64
        self.limb_products += 1
        return a * b

    def mul_wide(self, a, a_limbs, b, b_limbs):
        """Schoolbook product of an a_limbs x b_limbs operand pair."""
        acc = 0
        al = to_limbs(a, a_limbs)
        bl = to_limbs(b, b_limbs)
        assert a >> (64 * a_limbs) == 0 and b >> (64 * b_limbs) == 0
        for i in range(a_limbs):
            for j in range(b_limbs):
                acc += self.limb_mul(al[i], bl[j]) << (64 * (i + j))
        return acc

    def reduce(self, x, mod):
        """Fold a value < 2^512 back into [0, m) for m = 2^256 - C."""
        m, c = MODULI[mod]
        c_limbs = limb_count(c)
        for step, h_limbs in enumerate(FOLD_SCHEDULE[mod]):
            high = x >> 256
            low = x & MASK256
            assert high >> (64 * h_limbs) == 0, f"fold {step}: high part exceeds {h_limbs} limbs"
            if high:
                self.cov[f"{mod}_fold{step}_nonzero"] += 1
            x = low + self.mul_wide(high, h_limbs, c, c_limbs)
        assert x >> 256 == 0
        if x >= m:
            self.cov[f"{mod}_final_sub"] += 1
            x -= m
        return x

    def cycles_mul(self, mod):
        c_limbs = limb_count(MODULI[mod][1])
        return LIMBS * LIMBS + sum(h * c_limbs for h in FOLD_SCHEDULE[mod]) + LAT_MUL_OVERHEAD

    def mul(self, a, b, mod):
        m = MODULI[mod][0]
        assert 0 <= a < m and 0 <= b < m, "multiplier inputs must already be reduced"
        return self.reduce(self.mul_wide(a, LIMBS, b, LIMBS), mod)

    def add(self, a, b, mod):
        """a + b mod m. Valid whenever a + b < 2m, which also lets ADD x, 0
        reduce any x < 2^256 into [0, m) for both moduli."""
        m = MODULI[mod][0]
        assert 0 <= a <= MASK256 and 0 <= b <= MASK256
        s = a + b
        assert s < 2 * m
        if s >> 256:
            self.cov[f"{mod}_add_carry"] += 1
        t = s - m
        if t >= 0:
            self.cov[f"{mod}_add_sub"] += 1
            return t
        return s

    def sub(self, a, b, mod):
        m = MODULI[mod][0]
        assert 0 <= a < m and 0 <= b < m
        d = a - b
        if d < 0:
            self.cov[f"{mod}_sub_borrow"] += 1
            d += m
        return d

    def low_s(self, s):
        """Return (min(s, n - s), flipped). Comparator against constant n/2."""
        assert 0 <= s < N
        if s > HALF_N:
            self.cov["low_s_flip"] += 1
            return N - s, True
        return s, False

    @staticmethod
    def cycles_add():
        return LAT_ADD

    @staticmethod
    def cycles_low_s():
        return LAT_LOWS
