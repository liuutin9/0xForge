# Disclosure of External Materials and AI Use
# External materials: SEC 2 v2.0 (curve parameters), Renes et al. 2016
#   (point formulas), The Keccak Reference v3.0 (hash).
# AI tools: Anthropic Claude Opus 5.5 and 5.6. This file was written by the
#   team together with the AI tools (design, coding, debugging).

"""secp256k1 curve constants and the per-operation latency model.

Every number the hardware needs as a constant lives here, so the RTL constant
ROM can be generated from the same source.
"""

P = 2**256 - 2**32 - 977
N = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141
GX = 0x79BE667EF9DCBBAC55A06295CE870B07029BFCDB2DCE28D959F2815B16F81798
GY = 0x483ADA7726A3C4655DA4FBFC0E1108A8FD17B448A68554199C47D08FFB10D4B8
B = 7
B3 = 3 * B

WORD = 64
LIMBS = 4
MASK64 = (1 << 64) - 1
MASK256 = (1 << 256) - 1

# 2^256 mod m. Both moduli are "pseudo-Mersenne": m = 2^256 - C, so
# 2^256 ≡ C (mod m) and the 512-bit product can be folded back with H * C.
C_P = (1 << 256) - P          # 0x1000003D1, 33 bits  -> 1 limb
C_N = (1 << 256) - N          # 129 bits              -> 3 limbs
HALF_N = N // 2

# Fixed fold schedule per modulus: number of 64-bit limbs of the high part H
# fed to the multiplier in each fold. Fixed so the control is data-independent.
FOLD_SCHEDULE = {
    "p": (4, 1, 1),
    "n": (4, 3, 1, 1),
}

# Latency model (cycles). These are planning numbers, not RTL facts:
# one 64x64 multiplier, one limb product per cycle, plus a few cycles of
# carry resolution / final conditional subtraction.
LAT_MUL_OVERHEAD = 3
LAT_ADD = 2
LAT_COPY = 1
LAT_LOWS = 2
LAT_FETCH = 1
LAT_KECCAK_ROUND = 1
KECCAK_ROUNDS = 24
