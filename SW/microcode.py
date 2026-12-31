# Disclosure of External Materials and AI Use
# External materials: SEC 2 v2.0 (curve parameters), Renes et al. 2016
#   (point formulas), The Keccak Reference v3.0 (hash).
# AI tools: Anthropic Claude Opus 5.5 and 5.6. This file was written by the
#   team together with the AI tools (design, coding, debugging).

"""Microcode ISA, programs and assembler.

Instruction word (18 bits):  {op[3:0], dst[3:0], src_a[4:0], src_b[4:0]}

Operand space (5 bits):
  0..15  register file (16 x 256 bit)
  16..   read-only sources: private key, scalar (nonce), Keccak digest, constants

The microcode is written once here. The same list is
  * executed by engine.py (golden model, with per-instruction trace), and
  * emitted as a Verilog case table by `emit_verilog()`.

Programs only contain straight-line code. Loops (ladder over scalar bits,
square-and-multiply over the inversion exponent) are done by the small
control FSM in engine.py, which calls these programs by entry address.
"""

from params import B3, GX, GY

OPS = {
    "END": 0,
    "MULP": 1, "ADDP": 2, "SUBP": 3,
    "MULN": 4, "ADDN": 5, "SUBN": 6,
    "COPY": 7,
    "LOWS": 8,
}

REGS = ["X0", "Y0", "Z0", "X1", "Y1", "Z1",
        "T0", "T1", "T2", "T3", "T4",
        "X3", "Y3", "Z3", "A", "B"]

SRC_SPECIAL = ["KEY", "SCAL", "HASH", "C_B3", "C_GX", "C_GY", "C_ONE", "C_ZERO"]

CONSTS = {"C_B3": B3, "C_GX": GX, "C_GY": GY, "C_ONE": 1, "C_ZERO": 0}

REG_ADDR = {name: i for i, name in enumerate(REGS)}
SRC_ADDR = dict(REG_ADDR)
SRC_ADDR.update({name: 16 + i for i, name in enumerate(SRC_SPECIAL)})


def I(op, dst=None, a=None, b=None):
    return (op, dst, a, b)


# ---------------------------------------------------------------------------
# Point arithmetic: complete formulas for a = 0 in homogeneous projective
# coordinates (Renes-Costello-Batina 2016, Algorithms 7 and 9).
# Complete = no special cases for P == Q, P == -Q or the point at infinity,
# so the Montgomery ladder can start from R0 = O with no branches.
# (X : Y : Z) represents affine (X/Z, Y/Z); infinity is (0 : 1 : 0).
# ---------------------------------------------------------------------------

PADD = [
    # R1 <- R0 + R1     (X0,Y0,Z0) + (X1,Y1,Z1) -> (X3,Y3,Z3) -> copied into R1
    I("MULP", "T0", "X0", "X1"),
    I("MULP", "T1", "Y0", "Y1"),
    I("MULP", "T2", "Z0", "Z1"),
    I("ADDP", "T3", "X0", "Y0"),
    I("ADDP", "T4", "X1", "Y1"),
    I("MULP", "T3", "T3", "T4"),
    I("ADDP", "T4", "T0", "T1"),
    I("SUBP", "T3", "T3", "T4"),
    I("ADDP", "T4", "Y0", "Z0"),
    I("ADDP", "X3", "Y1", "Z1"),
    I("MULP", "T4", "T4", "X3"),
    I("ADDP", "X3", "T1", "T2"),
    I("SUBP", "T4", "T4", "X3"),
    I("ADDP", "X3", "X0", "Z0"),
    I("ADDP", "Y3", "X1", "Z1"),
    I("MULP", "X3", "X3", "Y3"),
    I("ADDP", "Y3", "T0", "T2"),
    I("SUBP", "Y3", "X3", "Y3"),
    I("ADDP", "X3", "T0", "T0"),
    I("ADDP", "T0", "X3", "T0"),
    I("MULP", "T2", "C_B3", "T2"),
    I("ADDP", "Z3", "T1", "T2"),
    I("SUBP", "T1", "T1", "T2"),
    I("MULP", "Y3", "C_B3", "Y3"),
    I("MULP", "X3", "T4", "Y3"),
    I("MULP", "T2", "T3", "T1"),
    I("SUBP", "X3", "T2", "X3"),
    I("MULP", "Y3", "Y3", "T0"),
    I("MULP", "T1", "T1", "Z3"),
    I("ADDP", "Y3", "T1", "Y3"),
    I("MULP", "T0", "T0", "T3"),
    I("MULP", "Z3", "Z3", "T4"),
    I("ADDP", "Z3", "Z3", "T0"),
    I("COPY", "X1", "X3"),
    I("COPY", "Y1", "Y3"),
    I("COPY", "Z1", "Z3"),
    I("END"),
]

PDBL = [
    # R0 <- 2 * R0
    I("MULP", "T0", "Y0", "Y0"),
    I("ADDP", "Z3", "T0", "T0"),
    I("ADDP", "Z3", "Z3", "Z3"),
    I("ADDP", "Z3", "Z3", "Z3"),
    I("MULP", "T1", "Y0", "Z0"),
    I("MULP", "T2", "Z0", "Z0"),
    I("MULP", "T2", "C_B3", "T2"),
    I("MULP", "X3", "T2", "Z3"),
    I("ADDP", "Y3", "T0", "T2"),
    I("MULP", "Z3", "T1", "Z3"),
    I("ADDP", "T1", "T2", "T2"),
    I("ADDP", "T2", "T1", "T2"),
    I("SUBP", "T0", "T0", "T2"),
    I("MULP", "Y3", "T0", "Y3"),
    I("ADDP", "Y3", "X3", "Y3"),
    I("MULP", "T1", "X0", "Y0"),
    I("MULP", "X3", "T0", "T1"),
    I("ADDP", "X3", "X3", "X3"),
    I("COPY", "X0", "X3"),
    I("COPY", "Y0", "Y3"),
    I("COPY", "Z0", "Z3"),
    I("END"),
]

# One ladder iteration: R1 <- R0 + R1 and R0 <- 2 * R0, interleaved so that the
# two modular multipliers stay busy. Same formulas as PADD and PDBL. The chip
# runs this program; PADD and PDBL stay in the ROM as the readable reference.
LADDER_STEP = [
    I("MULP", "T0", "Z0", "Z0"),
    I("MULP", "T1", "X0", "X1"),
    I("ADDP", "T2", "X0", "Z0"),
    I("ADDP", "T3", "X1", "Z1"),
    I("ADDP", "T4", "X0", "Y0"),
    I("ADDP", "X3", "X1", "Y1"),
    I("ADDP", "Y3", "Y0", "Z0"),
    I("ADDP", "Z3", "Y1", "Z1"),
    I("MULP", "A", "Z0", "Z1"),
    I("MULP", "T2", "T2", "T3"),
    I("ADDP", "T3", "T1", "T1"),
    I("ADDP", "T3", "T3", "T1"),
    I("MULP", "B", "Y0", "Y0"),
    I("MULP", "T0", "C_B3", "T0"),
    I("ADDP", "X1", "T1", "A"),
    I("SUBP", "T2", "T2", "X1"),
    I("MULP", "X1", "Y0", "Y1"),
    I("MULP", "T4", "T4", "X3"),
    I("ADDP", "X3", "B", "B"),
    I("ADDP", "Y1", "T0", "T0"),
    I("ADDP", "X3", "X3", "X3"),
    I("ADDP", "Y1", "Y1", "T0"),
    I("ADDP", "X3", "X3", "X3"),
    I("ADDP", "Z1", "B", "T0"),
    I("SUBP", "B", "B", "Y1"),
    I("MULP", "Y3", "Y3", "Z3"),
    I("MULP", "Z3", "C_B3", "A"),
    I("ADDP", "T1", "T1", "X1"),
    I("ADDP", "A", "X1", "A"),
    I("SUBP", "T1", "T4", "T1"),
    I("MULP", "T2", "C_B3", "T2"),
    I("MULP", "T4", "X0", "Y0"),
    I("SUBP", "Y3", "Y3", "A"),
    I("ADDP", "A", "X1", "Z3"),
    I("SUBP", "Z3", "X1", "Z3"),
    I("MULP", "X0", "Y0", "Z0"),
    I("MULP", "Y0", "Y3", "T2"),
    I("MULP", "Z0", "T1", "Z3"),
    I("MULP", "T2", "T2", "T3"),
    I("MULP", "Z3", "Z3", "A"),
    I("MULP", "T1", "T3", "T1"),
    I("SUBP", "X1", "Z0", "Y0"),
    I("MULP", "T3", "A", "Y3"),
    I("MULP", "T0", "T0", "X3"),
    I("ADDP", "Y1", "Z3", "T2"),
    I("MULP", "T2", "B", "Z1"),
    I("MULP", "T4", "B", "T4"),
    I("ADDP", "Z1", "T3", "T1"),
    I("MULP", "Z0", "X0", "X3"),
    I("ADDP", "Y0", "T0", "T2"),
    I("ADDP", "X0", "T4", "T4"),
    I("END"),
]

LADDER_INIT = [
    I("COPY", "X0", "C_ZERO"),
    I("COPY", "Y0", "C_ONE"),
    I("COPY", "Z0", "C_ZERO"),
    I("COPY", "X1", "C_GX"),
    I("COPY", "Y1", "C_GY"),
    I("COPY", "Z1", "C_ONE"),
    I("END"),
]

# Inversion by Fermat: A <- B^(m-2). The FSM runs INV_*_INIT, then for each
# remaining exponent bit: SQR, and MUL if the bit is 1. The exponent is a
# public constant, so the instruction sequence is fixed.
INVP_INIT = [I("COPY", "A", "Z0"), I("COPY", "B", "Z0"), I("END")]
INVP_SQR = [I("MULP", "A", "A", "A"), I("END")]
INVP_MUL = [I("MULP", "A", "A", "B"), I("END")]

TO_AFFINE = [
    # A holds Z0^-1
    I("MULP", "X0", "X0", "A"),
    I("MULP", "Y0", "Y0", "A"),
    I("END"),
]

INVN_INIT = [I("COPY", "A", "SCAL"), I("COPY", "B", "SCAL"), I("END")]
INVN_SQR = [I("MULN", "A", "A", "A"), I("END")]
INVN_MUL = [I("MULN", "A", "A", "B"), I("END")]

ECDSA_PRE = [
    # after k*G is in affine (X0, Y0):  r = x mod n, z = hash mod n
    I("ADDN", "T0", "X0", "C_ZERO"),
    I("ADDN", "T1", "HASH", "C_ZERO"),
    I("END"),
]

ECDSA_POST = [
    # A holds k^-1:  s = k^-1 (z + r d) mod n, then low-s
    I("MULN", "T2", "T0", "KEY"),
    I("ADDN", "T2", "T2", "T1"),
    I("MULN", "T3", "A", "T2"),
    I("LOWS", "T3", "T3"),
    I("END"),
]

PROGRAMS = [
    ("LADDER_INIT", LADDER_INIT),
    ("PADD", PADD),
    ("PDBL", PDBL),
    ("INVP_INIT", INVP_INIT),
    ("INVP_SQR", INVP_SQR),
    ("INVP_MUL", INVP_MUL),
    ("TO_AFFINE", TO_AFFINE),
    ("INVN_INIT", INVN_INIT),
    ("INVN_SQR", INVN_SQR),
    ("INVN_MUL", INVN_MUL),
    ("ECDSA_PRE", ECDSA_PRE),
    ("ECDSA_POST", ECDSA_POST),
    ("LADDER_STEP", LADDER_STEP),
]


def encode(ins):
    op, dst, a, b = ins
    word = OPS[op] << 14
    if dst is not None:
        word |= REG_ADDR[dst] << 10
    if a is not None:
        word |= SRC_ADDR[a] << 5
    if b is not None:
        word |= SRC_ADDR[b]
    return word


def decode(word):
    return (word >> 14) & 0xF, (word >> 10) & 0xF, (word >> 5) & 0x1F, word & 0x1F


def assemble():
    """Return (rom_words, rom_source, entry_table)."""
    rom, src, entry = [], [], {}
    for name, prog in PROGRAMS:
        entry[name] = len(rom)
        for ins in prog:
            rom.append(encode(ins))
            src.append((name, ins))
    assert len(rom) <= 256
    return rom, src, entry


def emit_verilog(module_name="ucode_rom"):
    rom, _, _ = assemble()
    lines = [
        f"module {module_name}(addr, instr);",
        "input [7:0] addr;",
        "output reg [17:0] instr;",
        "always @(*) begin",
        "case (addr)",
    ]
    for i, w in enumerate(rom):
        op, dst, a, b = decode(w)
        lines.append(f"8'd{i}: instr = {{4'd{op}, 4'd{dst}, 5'd{a}, 5'd{b}}};")
    lines += ["default: instr = 18'd0;", "endcase", "end", "endmodule", ""]
    return "\n".join(lines)


def emit_entry_table():
    _, _, entry = assemble()
    return "\n".join(f"localparam ENTRY_{k} = 8'd{v};" for k, v in entry.items()) + "\n"


if __name__ == "__main__":
    import sys
    rom, src, entry = assemble()
    if len(sys.argv) > 1 and sys.argv[1] == "--emit":
        open("ucode_rom.v", "w").write(emit_verilog())
        open("ucode_entry.vh", "w").write(emit_entry_table())
        print(f"wrote ucode_rom.v ({len(rom)} words) and ucode_entry.vh")
    else:
        for i, (w, (prog, ins)) in enumerate(zip(rom, src)):
            print(f"{i:3d}  {w:05x}  {prog:12s} {ins[0]:5s} {ins[1] or '':4s} {ins[2] or '':6s} {ins[3] or ''}")
