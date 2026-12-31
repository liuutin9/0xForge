# Disclosure of External Materials and AI Use
# External materials: SEC 2 v2.0 (curve parameters), Renes et al. 2016
#   (point formulas), The Keccak Reference v3.0 (hash).
# AI tools: Anthropic Claude Opus 5.5 and 5.6. This file was written by the
#   team together with the AI tools (design, coding, debugging).

"""Host-side (online computer) helpers. None of this is hardware.

  * RLP encoding and EIP-1559 transaction assembly
  * RFC 6979 nonce generation (so results can be compared bit-exactly with
    eth_account, which uses deterministic nonces). In the chip the nonce is
    an input; RFC 6979 in hardware is an optional stretch goal.
  * thin wrappers that drive Forge through its command interface
"""

import hashlib
import hmac

from params import N
from engine import (
    Forge, CMD_LOAD_KEY, CMD_GET_PUBKEY, CMD_GET_ADDR, CMD_SIGN,
    int_to_words, words_to_int, ST_OK,
)
from keccak import bytes_to_words


def rlp_encode(item):
    if isinstance(item, int):
        item = item.to_bytes((item.bit_length() + 7) // 8, "big") if item else b""
    if isinstance(item, (bytes, bytearray)):
        if len(item) == 1 and item[0] < 0x80:
            return bytes(item)
        return _rlp_len(len(item), 0x80) + bytes(item)
    payload = b"".join(rlp_encode(x) for x in item)
    return _rlp_len(len(payload), 0xC0) + payload


def _rlp_len(n, offset):
    if n < 56:
        return bytes([offset + n])
    b = n.to_bytes((n.bit_length() + 7) // 8, "big")
    return bytes([offset + 55 + len(b)]) + b


def eip1559_fields(tx):
    return [
        tx["chainId"], tx["nonce"], tx["maxPriorityFeePerGas"], tx["maxFeePerGas"],
        tx["gas"], bytes.fromhex(tx["to"][2:]), tx["value"], tx.get("data", b""), [],
    ]


def eip1559_unsigned(tx):
    return b"\x02" + rlp_encode(eip1559_fields(tx))


def eip1559_signed(tx, v, r, s):
    return b"\x02" + rlp_encode(eip1559_fields(tx) + [v, r, s])


def rfc6979_k(priv, msg_hash):
    """RFC 6979 with HMAC-SHA256, qlen = 256 (as used by libsecp256k1 / eth_keys)."""
    x = priv.to_bytes(32, "big")
    h = (int.from_bytes(msg_hash, "big") % N).to_bytes(32, "big")
    v = b"\x01" * 32
    k = b"\x00" * 32
    k = hmac.new(k, v + b"\x00" + x + h, hashlib.sha256).digest()
    v = hmac.new(k, v, hashlib.sha256).digest()
    k = hmac.new(k, v + b"\x01" + x + h, hashlib.sha256).digest()
    v = hmac.new(k, v, hashlib.sha256).digest()
    while True:
        v = hmac.new(k, v, hashlib.sha256).digest()
        cand = int.from_bytes(v, "big")
        if 1 <= cand < N:
            return cand
        k = hmac.new(k, v + b"\x00", hashlib.sha256).digest()
        v = hmac.new(k, v, hashlib.sha256).digest()


class Wallet:
    """What a host program talking to the chip would look like."""

    def __init__(self, priv, trace=False):
        self.hw = Forge(trace=trace)
        st, _ = self.hw.command(CMD_LOAD_KEY, int_to_words(priv))
        assert st == ST_OK

    def pubkey(self):
        st, out = self.hw.command(CMD_GET_PUBKEY, [0])
        assert st == ST_OK
        return words_to_int(out[:4]), words_to_int(out[4:])

    def address(self):
        st, out = self.hw.command(CMD_GET_ADDR, [0])
        assert st == ST_OK
        return (words_to_int(out) >> 32).to_bytes(20, "big")

    def sign_bytes(self, payload, k):
        words = bytes_to_words(payload)
        last = words[-1][1] if words else 8
        st, out = self.hw.command(CMD_SIGN, int_to_words(k) + [w for w, _ in words], last)
        if st != ST_OK:
            return st, None
        return st, (words_to_int(out[:4]), words_to_int(out[4:8]), out[8] & 1)


def checksum_address(addr20):
    from keccak import keccak256
    h = addr20.hex()
    d = keccak256(h.encode()).hex()
    return "0x" + "".join(c.upper() if int(d[i], 16) >= 8 else c for i, c in enumerate(h))
