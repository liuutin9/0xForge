# Disclosure of External Materials and AI Use
# External materials: SEC 2 v2.0 (curve parameters), Renes et al. 2016
#   (point formulas), The Keccak Reference v3.0 (hash).
# AI tools: Anthropic Claude Opus 5.5 and 5.6. This file was written by the
#   team together with the AI tools (design, coding, debugging).

"""0xForge top level: datapath + microcode sequencer + control FSM + command interface.

Block mapping:
  RegisterFile / read_src     -> Register File + operand mux (incl. key / scalar / hash / constants)
  ModArith (field.py)         -> Modular Arithmetic Unit
  KeccakUnit (keccak.py)      -> Keccak-256 Unit
  Sequencer.run()             -> PC + microcode ROM + instruction issue
  Forge._scalar_mult etc.     -> control FSM (ladder bit loop, inversion exponent loop)
  Forge.command()             -> I/O controller and command decoder
"""

from params import (
    N, P, MASK64, LAT_FETCH, LAT_COPY,
)
from field import ModArith
from keccak import KeccakUnit
from microcode import OPS, REGS, SRC_SPECIAL, CONSTS, assemble, decode

CMD_LOAD_KEY = 0b001
CMD_GET_PUBKEY = 0b010
CMD_GET_ADDR = 0b011
CMD_SIGN = 0b100
CMD_CLEAR_KEY = 0b111

ST_OK = 0b00
ST_NO_KEY = 0b01
ST_RANGE = 0b10
ST_BAD_CMD = 0b11

OP_NAME = {v: k for k, v in OPS.items()}


def int_to_words(x, count=4):
    return [(x >> (64 * (count - 1 - i))) & MASK64 for i in range(count)]


def words_to_int(ws):
    v = 0
    for w in ws:
        v = (v << 64) | w
    return v


class Datapath:
    def __init__(self, arith):
        self.arith = arith
        self.rf = [0] * 16
        self.swap = 0
        self.key = 0
        self.key_valid = False
        self.scalar = 0
        self.hash = 0
        self.flag_flip = False

    def phys(self, idx):
        if self.swap and idx < 6:
            return idx + 3 if idx < 3 else idx - 3
        return idx

    def read(self, addr):
        if addr < 16:
            return self.rf[self.phys(addr)]
        name = SRC_SPECIAL[addr - 16]
        if name == "KEY":
            assert self.key_valid
            return self.key
        if name == "SCAL":
            return self.scalar
        if name == "HASH":
            return self.hash
        return CONSTS[name]

    def write(self, addr, value):
        self.rf[self.phys(addr)] = value


class Sequencer:
    def __init__(self, dp, trace=None):
        self.dp = dp
        self.rom, self.src, self.entry = assemble()
        self.trace = trace
        self.cycles = 0
        self.instructions = 0

    def run(self, prog):
        pc = self.entry[prog]
        ar = self.dp.arith
        while True:
            op, dst, a, b = decode(self.rom[pc])
            name = OP_NAME[op]
            if name == "END":
                return
            va, vb = self.dp.read(a), self.dp.read(b)
            if name in ("MULP", "MULN"):
                mod = "p" if name == "MULP" else "n"
                res = ar.mul(va, vb, mod)
                lat = ar.cycles_mul(mod)
            elif name in ("ADDP", "ADDN"):
                res = ar.add(va, vb, "p" if name == "ADDP" else "n")
                lat = ar.cycles_add()
            elif name in ("SUBP", "SUBN"):
                res = ar.sub(va, vb, "p" if name == "SUBP" else "n")
                lat = ar.cycles_add()
            elif name == "COPY":
                res = va
                lat = LAT_COPY
            elif name == "LOWS":
                res, self.dp.flag_flip = ar.low_s(va)
                lat = ar.cycles_low_s()
            else:
                raise ValueError(name)
            self.dp.write(dst, res)
            self.cycles += LAT_FETCH + lat
            self.instructions += 1
            if self.trace is not None:
                self.trace.append((pc, name, REGS[dst], self.dp.phys(dst), res, self.dp.swap))
            pc += 1


class Forge:
    def __init__(self, trace=False):
        self.arith = ModArith()
        self.dp = Datapath(self.arith)
        self.keccak = KeccakUnit()
        self.trace = [] if trace else None
        self.seq = Sequencer(self.dp, self.trace)
        self.last_cycles = 0

    # ---------------- control FSM ----------------
    def _inv(self, mod):
        pre = "INVP" if mod == "p" else "INVN"
        e = (P if mod == "p" else N) - 2
        self.seq.run(f"{pre}_INIT")
        for i in range(e.bit_length() - 2, -1, -1):
            self.seq.run(f"{pre}_SQR")
            if (e >> i) & 1:
                self.seq.run(f"{pre}_MUL")

    def _scalar_mult(self, scalar_bits):
        """Montgomery ladder, always 256 iterations, R0 = k*G at the end.
        The conditional swap is a register-address remap selected by the
        scalar bit, so every iteration issues the same instructions."""
        self.seq.run("LADDER_INIT")
        for i in range(255, -1, -1):
            self.dp.swap = (scalar_bits >> i) & 1
            self.seq.run("LADDER_STEP")
            self.dp.swap = 0
        assert self.dp.read(2) != 0, "result is the point at infinity"
        self._inv("p")
        self.seq.run("TO_AFFINE")

    def _pubkey(self):
        self._scalar_mult(self.dp.key)
        return self.dp.read(0), self.dp.read(1)

    # ---------------- command interface ----------------
    def command(self, cmd, words, last_nbytes=8):
        """One complete command transaction.

        words: list of 64-bit input words (the beats with in_valid & in_ready),
               last_nbytes: in_byte_cnt of the final word (1..8, only used by SIGN).
        Returns (status, output_words). Mirrors cmd_in / data_in / data_out.
        """
        c0 = self.seq.cycles
        k0 = self.keccak.cycles
        status, out = self._dispatch(cmd, words, last_nbytes)
        self.last_cycles = (self.seq.cycles - c0) + (self.keccak.cycles - k0) + len(words) + len(out)
        return status, out

    def _dispatch(self, cmd, words, last_nbytes):
        if cmd == CMD_LOAD_KEY:
            d = words_to_int(words[:4])
            if not 1 <= d < N:
                return ST_RANGE, [0]
            self.dp.key, self.dp.key_valid = d, True
            return ST_OK, [0]
        if cmd == CMD_CLEAR_KEY:
            self.dp.key, self.dp.key_valid = 0, False
            return ST_OK, [0]
        if cmd not in (CMD_GET_PUBKEY, CMD_GET_ADDR, CMD_SIGN):
            return ST_BAD_CMD, [0]
        if not self.dp.key_valid:
            return ST_NO_KEY, [0]

        if cmd == CMD_GET_PUBKEY:
            x, y = self._pubkey()
            return ST_OK, int_to_words(x) + int_to_words(y)

        if cmd == CMD_GET_ADDR:
            x, y = self._pubkey()
            self.keccak.reset()
            for w in int_to_words(x) + int_to_words(y):
                self.keccak.absorb_word(w)
            self.keccak.finalize()
            addr = self.keccak.digest_int() & ((1 << 160) - 1)
            return ST_OK, int_to_words(addr << 32, 3)

        k = words_to_int(words[:4])
        if not 1 <= k < N:
            return ST_RANGE, [0]
        self.dp.scalar = k
        tx = words[4:]
        self.keccak.reset()
        partial = False
        for i, w in enumerate(tx):
            nb = last_nbytes if i == len(tx) - 1 else 8
            self.keccak.absorb_word(w, nb)
            partial = nb < 8
        self.keccak.finalize(partial_done=partial)
        self.dp.hash = self.keccak.digest_int()

        self._scalar_mult(k)
        x_r, y_r = self.dp.read(0), self.dp.read(1)
        parity = y_r & 1
        if x_r >= N:
            self.arith.cov["r_overflow"] += 1
            return ST_RANGE, [0]
        self.seq.run("ECDSA_PRE")
        self._inv("n")
        self.seq.run("ECDSA_POST")
        r, s = self.dp.read(6), self.dp.read(9)
        if r == 0 or s == 0:
            return ST_RANGE, [0]
        v = parity ^ int(self.dp.flag_flip)
        return ST_OK, int_to_words(r) + int_to_words(s) + [v]

    def dump_trace(self, path):
        with open(path, "w") as f:
            f.write("# pc op logical_dst phys_dst swap value\n")
            for pc, op, dst, phys, val, swap in self.trace:
                f.write(f"{pc:3d} {op:4s} {dst:3s} {phys:2d} {swap} {val:064x}\n")
