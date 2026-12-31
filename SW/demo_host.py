# Disclosure of External Materials and AI Use
# External materials: SEC 2 v2.0 (curve parameters), Renes et al. 2016
#   (point formulas), The Keccak Reference v3.0 (hash).
# AI tools: Anthropic Claude Opus 5.5 and 5.6. This file was written by the
#   team together with the AI tools (design, coding, debugging).

"""0xForge Sepolia demo host (pure Python 3.6+, standard library only).

  python3 demo_host.py newkey                      make a throwaway test key -> demo_key.txt
  python3 demo_host.py balance                     show the key's address and Sepolia balance
  python3 demo_host.py prepare [--to 0x..] [--value 0.001] [--offline --nonce N]
                                                   build an unsigned EIP-1559 tx -> demo_in.hex, demo_tx.json
  (run tb_demo in VCS / iverilog: reads demo_in.hex, writes demo_out.hex)
  python3 demo_host.py send [--broadcast]          check the chip's r,s,v, assemble the signed tx,
                                                   and broadcast only when --broadcast is given

The chip does the signing. This script only builds the bytes to sign, checks what
the chip returns, and talks to the RPC node.
"""
import argparse
import hashlib
import hmac
import json
import os
import secrets
import sys
import time
import urllib.request
from decimal import Decimal

RPC_URL = os.environ.get("SEPOLIA_RPC", "https://ethereum-sepolia-rpc.publicnode.com")
CHAIN_ID = 11155111
EXPLORER = "https://sepolia.etherscan.io/tx/"
KEY_FILE = "demo_key.txt"
TX_FILE = "demo_tx.json"
IN_HEX = "demo_in.hex"
OUT_HEX = "demo_out.hex"
MAX_WORDS = 40

P = 2 ** 256 - 2 ** 32 - 977
N = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141
GX = 0x79BE667EF9DCBBAC55A06295CE870B07029BFCDB2DCE28D959F2815B16F81798
GY = 0x483ADA7726A3C4655DA4FBFC0E1108A8FD17B448A68554199C47D08FFB10D4B8


def keccak256(data):
    rc = []
    r = 1
    for _ in range(24):
        c = 0
        for j in range(7):
            if r & 1:
                c |= 1 << ((1 << j) - 1)
            r = ((r << 1) ^ 0x171) if r & 0x80 else (r << 1)
        rc.append(c)
    rot = [[0] * 5 for _ in range(5)]
    x, y = 1, 0
    for t in range(24):
        rot[x][y] = ((t + 1) * (t + 2) // 2) % 64
        x, y = y, (2 * x + 3 * y) % 5
    mask = (1 << 64) - 1

    def rol(v, n):
        return ((v << n) | (v >> (64 - n))) & mask if n else v

    rate = 136
    msg = bytearray(data) + b"\x01"
    msg += b"\x00" * (-len(msg) % rate)
    msg[-1] |= 0x80
    a = [[0] * 5 for _ in range(5)]
    for off in range(0, len(msg), rate):
        for i in range(rate // 8):
            a[i % 5][i // 5] ^= int.from_bytes(msg[off + 8 * i:off + 8 * i + 8], "little")
        for c in rc:
            cc = [a[i][0] ^ a[i][1] ^ a[i][2] ^ a[i][3] ^ a[i][4] for i in range(5)]
            d = [cc[(i - 1) % 5] ^ rol(cc[(i + 1) % 5], 1) for i in range(5)]
            a = [[a[i][j] ^ d[i] for j in range(5)] for i in range(5)]
            b = [[0] * 5 for _ in range(5)]
            for i in range(5):
                for j in range(5):
                    b[j][(2 * i + 3 * j) % 5] = rol(a[i][j], rot[i][j])
            a = [[b[i][j] ^ ((~b[(i + 1) % 5][j]) & b[(i + 2) % 5][j]) for j in range(5)] for i in range(5)]
            a[0][0] ^= c
    out = b"".join(a[i % 5][i // 5].to_bytes(8, "little") for i in range(4))
    return out


def inv(v, m):
    return pow(v, m - 2, m)


def point_add(p1, p2):
    if p1 is None:
        return p2
    if p2 is None:
        return p1
    if p1[0] == p2[0]:
        if (p1[1] + p2[1]) % P == 0:
            return None
        lam = 3 * p1[0] * p1[0] * inv(2 * p1[1], P) % P
    else:
        lam = (p2[1] - p1[1]) * inv(p2[0] - p1[0], P) % P
    x3 = (lam * lam - p1[0] - p2[0]) % P
    return (x3, (lam * (p1[0] - x3) - p1[1]) % P)


def point_mul(k, pt):
    acc = None
    for i in range(255, -1, -1):
        acc = point_add(acc, acc)
        if (k >> i) & 1:
            acc = point_add(acc, pt)
    return acc


def pubkey_of(d):
    return point_mul(d, (GX, GY))


def address_of(pub):
    return keccak256(pub[0].to_bytes(32, "big") + pub[1].to_bytes(32, "big"))[12:]


def checksum(addr):
    h = keccak256(addr.hex().encode()).hex()
    return "0x" + "".join(ch.upper() if ch.isalpha() and int(h[i], 16) >= 8 else ch for i, ch in enumerate(addr.hex()))


def rfc6979_k(d, z_bytes):
    x = d.to_bytes(32, "big")
    h = (int.from_bytes(z_bytes, "big") % N).to_bytes(32, "big")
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


def rlp(item):
    if isinstance(item, int):
        item = item.to_bytes((item.bit_length() + 7) // 8, "big") if item else b""
    if isinstance(item, (bytes, bytearray)):
        if len(item) == 1 and item[0] < 0x80:
            return bytes(item)
        return rlp_len(len(item), 0x80) + bytes(item)
    body = b"".join(rlp(x) for x in item)
    return rlp_len(len(body), 0xC0) + body


def rlp_len(n, base):
    if n < 56:
        return bytes([base + n])
    nb = n.to_bytes((n.bit_length() + 7) // 8, "big")
    return bytes([base + 55 + len(nb)]) + nb


def tx_fields(tx):
    return [tx["chainId"], tx["nonce"], tx["maxPriorityFeePerGas"], tx["maxFeePerGas"], tx["gas"],
            bytes.fromhex(tx["to"][2:]), tx["value"], bytes.fromhex(tx["data"][2:]), []]


def unsigned_bytes(tx):
    return b"\x02" + rlp(tx_fields(tx))


def signed_bytes(tx, r, s, v):
    return b"\x02" + rlp(tx_fields(tx) + [v, r, s])


def rpc(method, params):
    body = json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params}).encode()
    req = urllib.request.Request(RPC_URL, data=body, headers={"Content-Type": "application/json", "User-Agent": "0xforge-demo/1.0"})
    with urllib.request.urlopen(req, timeout=20) as resp:
        ans = json.loads(resp.read().decode())
    if "error" in ans:
        raise RuntimeError("{}: {}".format(method, ans["error"]))
    return ans["result"]


def load_key():
    if not os.path.exists(KEY_FILE):
        sys.exit("no {}; run 'python3 demo_host.py newkey' first".format(KEY_FILE))
    with open(KEY_FILE) as f:
        d = int(f.read().strip(), 16)
    if not 1 <= d < N:
        sys.exit("key out of range")
    return d


def words(v, n):
    return [(v >> (64 * (n - 1 - i))) & ((1 << 64) - 1) for i in range(n)]


def cmd_newkey(args):
    if os.path.exists(KEY_FILE) and not args.force:
        sys.exit("{} already exists (use --force to overwrite)".format(KEY_FILE))
    d = 1 + secrets.randbelow(N - 1)
    with open(KEY_FILE, "w") as f:
        f.write("{:064x}\n".format(d))
    print("test key written to", KEY_FILE, "(Sepolia only, never put mainnet funds on it)")
    print("address", checksum(address_of(pubkey_of(d))))


def cmd_balance(args):
    addr = checksum(address_of(pubkey_of(load_key())))
    bal = int(rpc("eth_getBalance", [addr, "latest"]), 16)
    print("address", addr)
    print("balance", Decimal(bal) / Decimal(10 ** 18), "SepoliaETH")


def cmd_prepare(args):
    d = load_key()
    sender = checksum(address_of(pubkey_of(d)))
    to = args.to if args.to else sender
    if len(to) != 42 or not to.startswith("0x"):
        sys.exit("bad --to address")
    data = args.data if args.data.startswith("0x") else "0x" + args.data
    value = int(Decimal(args.value) * 10 ** 18)
    if args.offline:
        nonce, prio, base = args.nonce, 10 ** 9, 10 ** 9
        gas = 21000 + 16 * (len(data) - 2) // 2
    else:
        nonce = int(rpc("eth_getTransactionCount", [sender, "pending"]), 16)
        base = int(rpc("eth_getBlockByNumber", ["latest", False])["baseFeePerGas"], 16)
        try:
            prio = int(rpc("eth_maxPriorityFeePerGas", []), 16)
        except Exception:
            prio = 10 ** 9
        prio = max(prio, 10 ** 8)
        est = int(rpc("eth_estimateGas", [{"from": sender, "to": to, "value": hex(value), "data": data}]), 16)
        gas = est * 6 // 5
        if rpc("eth_getTransactionCount", [to, "latest"]) == "0x0" and int(rpc("eth_getBalance", [to, "latest"]), 16) == 0:
            print("note: recipient does not exist yet, so this transfer creates a new account (extra state gas)")
    tx = {"chainId": CHAIN_ID, "nonce": nonce, "maxPriorityFeePerGas": prio, "maxFeePerGas": 2 * base + prio,
          "gas": gas, "to": to, "value": value, "data": data, "from": sender}
    msg = unsigned_bytes(tx)
    if len(msg) > MAX_WORDS * 8:
        sys.exit("unsigned tx is {} bytes, tb_demo takes at most {}".format(len(msg), MAX_WORDS * 8))
    z = keccak256(msg)
    k = rfc6979_k(d, z)
    padded = msg + bytes(MAX_WORDS * 8 - len(msg))
    rec = words(d, 4) + words(k, 4) + [len(msg)] + [int.from_bytes(padded[8 * i:8 * i + 8], "big") for i in range(MAX_WORDS)]
    with open(IN_HEX, "w") as f:
        for val in rec:
            f.write("{:016x}\n".format(val))
    tx["unsigned"] = "0x" + msg.hex()
    tx["hash_to_sign"] = "0x" + z.hex()
    with open(TX_FILE, "w") as f:
        json.dump(tx, f, indent=2)
    print("from   ", sender)
    print("to     ", to)
    print("value  ", Decimal(value) / Decimal(10 ** 18), "SepoliaETH")
    print("nonce  ", nonce, " gas", gas, " maxFee", tx["maxFeePerGas"], "wei  tip", prio, "wei")
    print("max cost", Decimal(gas * tx["maxFeePerGas"] + value) / Decimal(10 ** 18), "SepoliaETH")
    print("unsigned tx ({} bytes) {}".format(len(msg), tx["unsigned"]))
    print("hash to sign", tx["hash_to_sign"])
    print("wrote", IN_HEX, "and", TX_FILE, "; now run tb_demo")


def cmd_send(args):
    d = load_key()
    with open(TX_FILE) as f:
        tx = json.load(f)
    with open(OUT_HEX) as f:
        vals = [int(line.split()[0], 16) for line in f if line.strip()]
    if len(vals) != 13:
        sys.exit("{} should hold 13 words (status, addr x3, r x4, s x4, v), got {}".format(OUT_HEX, len(vals)))
    status = vals[0]
    if status != 0:
        sys.exit("chip returned status {} (1 NO_KEY, 2 RANGE, 3 BAD_CMD)".format(status))
    chip_addr = ((vals[1] << 128) | (vals[2] << 64) | vals[3]) >> 32
    r = int("".join("{:016x}".format(w) for w in vals[4:8]), 16)
    s = int("".join("{:016x}".format(w) for w in vals[8:12]), 16)
    v = vals[12]
    pub = pubkey_of(d)
    sw_addr = address_of(pub)
    print("chip address", checksum(chip_addr.to_bytes(20, "big")))
    if chip_addr.to_bytes(20, "big") != sw_addr:
        sys.exit("chip address does not match the key's address")
    msg = unsigned_bytes(tx)
    if "0x" + msg.hex() != tx["unsigned"]:
        sys.exit("{} was edited after prepare".format(TX_FILE))
    z = int.from_bytes(keccak256(msg), "big")
    print("r", hex(r))
    print("s", hex(s))
    print("v", v)
    if not (1 <= r < N and 1 <= s <= N // 2 and v in (0, 1)):
        sys.exit("r/s/v out of range (s must be low-s)")
    w = inv(s, N)
    big_r = point_add(point_mul(z * w % N, (GX, GY)), point_mul(r * w % N, pub))
    if big_r is None or big_r[0] % N != r:
        sys.exit("signature does NOT verify against the public key")
    if (big_r[1] & 1) != v:
        sys.exit("signature verifies but v (recovery parity) is wrong")
    print("signature verifies against the public key, v matches R.y parity")
    raw = signed_bytes(tx, r, s, v)
    txid = "0x" + keccak256(raw).hex()
    print("signed tx ({} bytes) 0x{}".format(len(raw), raw.hex()))
    print("tx hash", txid)
    with open("demo_signed.txt", "w") as f:
        f.write("0x" + raw.hex() + "\n")
    if not args.broadcast:
        print("not broadcast (add --broadcast to send it to Sepolia)")
        return
    sent = rpc("eth_sendRawTransaction", ["0x" + raw.hex()])
    print("accepted by node:", sent)
    print(EXPLORER + sent)
    for _ in range(40):
        time.sleep(3)
        rcpt = rpc("eth_getTransactionReceipt", [sent])
        if rcpt:
            print("mined in block", int(rcpt["blockNumber"], 16), "status", "success" if rcpt["status"] == "0x1" else "reverted")
            return
    print("not mined after 2 min, check the explorer link")


def main():
    global RPC_URL
    ap = argparse.ArgumentParser(description="0xForge Sepolia demo host")
    ap.add_argument("--rpc", default=None)
    sub = ap.add_subparsers(dest="cmd")
    p = sub.add_parser("newkey")
    p.add_argument("--force", action="store_true")
    sub.add_parser("balance")
    p = sub.add_parser("prepare")
    p.add_argument("--to", default="")
    p.add_argument("--value", default="0")
    p.add_argument("--data", default="0x")
    p.add_argument("--offline", action="store_true")
    p.add_argument("--nonce", type=int, default=0)
    p = sub.add_parser("send")
    p.add_argument("--broadcast", action="store_true")
    args = ap.parse_args()
    if args.rpc:
        RPC_URL = args.rpc
    fn = {"newkey": cmd_newkey, "balance": cmd_balance, "prepare": cmd_prepare, "send": cmd_send}.get(args.cmd)
    if fn is None:
        ap.print_help()
        return
    fn(args)


if __name__ == "__main__":
    main()
