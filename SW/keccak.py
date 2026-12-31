# Disclosure of External Materials and AI Use
# External materials: SEC 2 v2.0 (curve parameters), Renes et al. 2016
#   (point formulas), The Keccak Reference v3.0 (hash).
# AI tools: Anthropic Claude Opus 5.5 and 5.6. This file was written by the
#   team together with the AI tools (design, coding, debugging).

"""Keccak-256 Unit (original Keccak padding 0x01 ... 0x80, NOT SHA3-256's 0x06).

State: 25 lanes of 64 bits, A[x][y]. One call to `round()` is one hardware
cycle; a permutation is 24 rounds.

Byte order at the interface:
  * data_in carries a byte stream, first byte in data_in[63:56] (big-endian
    word packing, same as the rest of the chip interface).
  * Keccak lanes are little-endian: byte 0 of the lane is lane[7:0].
  So every incoming word is byte-swapped before it is XORed into a lane.
  This is the single most likely place for an RTL bug.
"""

from params import MASK64, KECCAK_ROUNDS

RATE_BYTES = 136
RATE_LANES = RATE_BYTES // 8

RC = [
    0x0000000000000001, 0x0000000000008082, 0x800000000000808A, 0x8000000080008000,
    0x000000000000808B, 0x0000000080000001, 0x8000000080008081, 0x8000000000008009,
    0x000000000000008A, 0x0000000000000088, 0x0000000080008009, 0x000000008000000A,
    0x000000008000808B, 0x800000000000008B, 0x8000000000008089, 0x8000000000008003,
    0x8000000000008002, 0x8000000000000080, 0x000000000000800A, 0x800000008000000A,
    0x8000000080008081, 0x8000000000008080, 0x0000000080000001, 0x8000000080008008,
]

# ROT[x][y]
ROT = [
    [0, 36, 3, 41, 18],
    [1, 44, 10, 45, 2],
    [62, 6, 43, 15, 61],
    [28, 55, 25, 21, 56],
    [27, 20, 39, 8, 14],
]


def rotl(v, n):
    n %= 64
    return ((v << n) | (v >> (64 - n))) & MASK64 if n else v


def bswap64(w):
    return int.from_bytes(w.to_bytes(8, "big"), "little")


def keccak_round(a, rc):
    """One round on state a[x][y] (list of 5 lists). Returns a new state."""
    c = [a[x][0] ^ a[x][1] ^ a[x][2] ^ a[x][3] ^ a[x][4] for x in range(5)]
    d = [c[(x - 1) % 5] ^ rotl(c[(x + 1) % 5], 1) for x in range(5)]
    theta = [[a[x][y] ^ d[x] for y in range(5)] for x in range(5)]
    b = [[0] * 5 for _ in range(5)]
    for x in range(5):
        for y in range(5):
            b[y][(2 * x + 3 * y) % 5] = rotl(theta[x][y], ROT[x][y])
    out = [[b[x][y] ^ ((~b[(x + 1) % 5][y]) & MASK64 & b[(x + 2) % 5][y]) for y in range(5)] for x in range(5)]
    out[0][0] ^= rc
    return out


class KeccakUnit:
    """Streaming sponge: absorb 64-bit words, finalize, read the 256-bit digest."""

    def __init__(self):
        self.permutations = 0
        self.cycles = 0
        self.reset()

    def reset(self):
        self.state = [[0] * 5 for _ in range(5)]
        self.lane = 0

    def _xor_lane(self, idx, value):
        x, y = idx % 5, idx // 5
        self.state[x][y] ^= value

    def permute(self):
        for r in range(KECCAK_ROUNDS):
            self.state = keccak_round(self.state, RC[r])
        self.permutations += 1
        self.cycles += KECCAK_ROUNDS

    def absorb_word(self, word, nbytes=8):
        """Absorb one interface word. Only the last word of a message may be
        partial (nbytes < 8); the caller must call finalize() right after it."""
        assert 1 <= nbytes <= 8
        lane_bytes = word.to_bytes(8, "big")[:nbytes] + bytes(8 - nbytes)
        self._xor_lane(self.lane, int.from_bytes(lane_bytes, "little"))
        self.cycles += 1
        if nbytes < 8:
            self._pad_at(self.lane * 8 + nbytes)
            return
        self.lane += 1
        if self.lane == RATE_LANES:
            self.permute()
            self.lane = 0

    def _pad_at(self, byte_pos):
        self._xor_lane(byte_pos // 8, 0x01 << (8 * (byte_pos % 8)))
        self._xor_lane(RATE_LANES - 1, 0x80 << 56)
        self.permute()
        self.lane = 0

    def finalize(self, partial_done=False):
        if not partial_done:
            self._pad_at(self.lane * 8)

    def digest_int(self):
        """256-bit digest as a big-endian integer (lanes 0..3, little-endian bytes)."""
        raw = b"".join(self.state[i][0].to_bytes(8, "little") for i in range(4))
        return int.from_bytes(raw, "big")


def bytes_to_words(data):
    """Pack a byte string into interface words; returns [(word, nbytes)]."""
    out = []
    for i in range(0, len(data), 8):
        chunk = data[i:i + 8]
        out.append((int.from_bytes(chunk + bytes(8 - len(chunk)), "big"), len(chunk)))
    return out


def keccak256(data):
    """Convenience wrapper with the same streaming path the hardware uses."""
    k = KeccakUnit()
    words = bytes_to_words(data)
    partial = False
    for w, nb in words:
        k.absorb_word(w, nb)
        partial = nb < 8
    k.finalize(partial_done=partial)
    return k.digest_int().to_bytes(32, "big")
