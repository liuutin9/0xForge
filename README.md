# 0xForge

An Ethereum key derivation and transaction signing engine on secp256k1, written in Verilog.

The host loads a private key once. The chip then derives the public key and the Ethereum address, and signs transactions with ECDSA. It hashes the transaction itself, so it signs the bytes it actually received. No command can read the private key back, and the cycle count does not depend on the private key or the nonce.

This is the final project of EE4292 IC Design Laboratory, National Tsing Hua University, Fall 2026.

> **Warning:** This is a course project, not a wallet. The signing nonce comes from the host, and there is no protection against power analysis or other physical attacks. Do not use it to protect real funds.

![forge_top architecture](DOC/architecture.png)

## Results

| Item | Value |
|---|---|
| Technology | Cadence GPDK 45 nm |
| Clock after APR | 5.0 ns (200 MHz) |
| Core area | 283,454 µm² at 75% utilization |
| Power | 7.015 mW (average during k × G) |
| Energy per signature | 5.09 µJ (upper bound) |

| Command | Cycles | Operations per second |
|---|---|---|
| GET_PUBKEY | 118,012 | 1,695 |
| GET_ADDR | 118,047 | 1,694 |
| SIGN | 145,042 | 1,379 |

SIGN takes a few more cycles when the transaction is empty or its length is a multiple of 136 bytes. The length is public.

A signature produced by an earlier version of this RTL, in simulation, was used to send a real transaction on the [Sepolia testnet](https://sepolia.etherscan.io/tx/0x500b56b7dc9b99933e7952eec8f5272544a878699f5c3a415b80968c04259f64).

## How it works

- **Fold-based modular reduction:** p is very close to 2²⁵⁶, so the upper half of a 512-bit product is multiplied by the small constant 2²⁵⁶ − p and added back. This replaces a divider and reuses the same 64 × 64 multiplier.
- **Projective coordinates:** points are stored as (X, Y, Z), so k × G needs only one inversion at the end. The complete formulas of Renes, Costello and Batina have no special cases.
- **Montgomery ladder:** every bit of k runs the same instructions, which keeps the execution time constant.
- **Scoreboard:** instructions issue in order and complete out of order on two multipliers and one adder. Point addition and doubling are interleaved in the microcode. Together these cut the cycles spent in the sequencer by 44%.

## Commands

Input and output are 64-bit streams with valid / ready handshakes. A 256-bit value is sent as four words, most significant word first.

| `cmd_in` | Command | Input | Output |
|---|---|---|---|
| `001` | LOAD_KEY | private key (4 words) | status |
| `010` | GET_PUBKEY | 1 dummy word | x, y (8 words) |
| `011` | GET_ADDR | 1 dummy word | address (3 words, zero padded) |
| `100` | SIGN | nonce k (4 words), then the unsigned transaction | r, s, v (9 words) |
| `111` | CLEAR_KEY | 1 dummy word | status |

See the [User Manual](DOC/User%20Manual.pdf) for signal timing and error codes.

## Repository

```
RTL/hdl/   synthesizable Verilog, top module forge_top
RTL/sim/   testbenches, file lists and VCS scripts
SW/        Python golden model, test vector generators and Sepolia demo
SW/TP/     test vectors
DOC/       documents (Chinese) and slides (English)
```

| Module | Function |
|---|---|
| `forge_top` | command interface and overall control |
| `sequencer` | issues microcode instructions, tracks pending registers |
| `ucode_rom` | 143 instructions, 18 bits each |
| `reg_file` | sixteen 256-bit registers, plus the key, nonce and hash |
| `mod_mul` | 256-bit modular multiplication, instantiated twice |
| `mod_addsub` | 256-bit modular addition and subtraction |
| `keccak256` | Keccak-256, one round per cycle |

## Simulation

Run everything from `RTL/sim`. The testbenches read their vectors from `../../SW/TP` and end with `RESULT PASS` or `RESULT FAIL`.

**Synopsys VCS**

```sh
cd RTL/sim
sh run_sim_addsub.sh
sh run_sim_mul.sh
sh run_sim_keccak.sh
sh run_sim_sequencer.sh +define+NV=4
sh run_sim_forge_top.sh +define+NV=2
```

**Icarus Verilog**

```sh
cd RTL/sim
iverilog -g2005 -DNV=2 -o sim.vvp -f sim_forge_top.f
vvp sim.vvp
```

`NV` limits the number of test keys. Without it, `tb_sequencer` runs all 100 keys and `tb_forge_top` runs all 1,018, which is much slower. With Icarus Verilog, `NV=2` already takes about two minutes.

## Verification

- The golden model is written in Python and checked against `coincurve`, `eth_account` and `pycryptodome`.
- The full-chip testbench signs with 1,018 keys and compares every public key, address and signature.
- It also checks that the cycle count is the same for every key, and that no output word equals a word of the private key.
- Gate-level simulation after synthesis and after APR passes at 5.0 ns with SDF delays, on a reduced set of tests.

Test vectors can be regenerated with Python 3 and no extra packages:

```sh
cd SW
python3 gen_keccak_vectors.py
python3 gen_seq_vectors.py 100
python3 gen_top_vectors.py --random 1000 --check 3
```

`xcheck.py` compares them with the public libraries and needs `pip install coincurve eth_account pycryptodome`:

```sh
python3 xcheck.py TP/top_vec.hex
```

## Demo

The demo signs a Sepolia transaction with the simulated chip. `--offline` skips the network, and nothing is sent unless `--broadcast` is given.

```sh
cd RTL/sim
python3 ../../SW/demo_host.py newkey
python3 ../../SW/demo_host.py prepare --offline
iverilog -g2005 -o sim.vvp -f sim_demo.f && vvp sim.vvp
python3 ../../SW/demo_host.py send
```

`newkey` writes a private key to `demo_key.txt`. Use it on a testnet only, and do not commit it.

## Documents

- [Report](DOC/Report.pdf)
- [Slides](DOC/Oral%20Presentation.pdf)
- [Specifications](DOC/Specifications.pdf)
- [Design Diagrams](DOC/Design%20Diagrams.pdf)
- [User Manual](DOC/User%20Manual.pdf)
- [Verification Plan](DOC/Verification%20Plan.pdf)

## Limitations

- The nonce k is supplied by the host. A reused or leaked nonce reveals the private key. A real product should generate it on the chip.
- Only the execution time is protected. There are no countermeasures against power or electromagnetic analysis.
- The netlists, reports and technology files are not included.

## References

- Certicom Research, *SEC 2: Recommended Elliptic Curve Domain Parameters*, Version 2.0, 2010.
- J. Renes, C. Costello, L. Batina, *Complete Addition Formulas for Prime Order Elliptic Curves*, EUROCRYPT 2016.
- G. Bertoni, J. Daemen, M. Peeters, G. Van Assche, *The Keccak Reference*, Version 3.0, 2011.
- M. Joye, S.-M. Yen, *The Montgomery Powering Ladder*, CHES 2002.

## Authors

You-Ting Liu, Ding-Ting Wang, Wei-Fan Ching

The RTL, testbenches, golden model and documents were developed together with AI tools (Anthropic Claude Opus 5.5 and 5.6).

## License

[MIT](LICENSE)
