# Disclosure of External Materials and AI Use
# External materials: SEC 2 v2.0 (curve parameters), Renes et al. 2016
#   (point formulas), The Keccak Reference v3.0 (hash).
# AI tools: Anthropic Claude Opus 5.5 and 5.6. This file was written by the
#   team together with the AI tools (design, coding, debugging).

import sys
from coincurve import PrivateKey, PublicKey
from eth_account import Account
from Crypto.Hash import keccak
REC=71; v=[int(l,16) for l in open(sys.argv[1])]
def kec(b): h=keccak.new(digest_bits=256); h.update(b); return h.digest()
J=lambda ws: b"".join(w.to_bytes(8,"big") for w in ws)
n=0
N=0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141
for i in range(0,len(v),REC):
    r=v[i:i+REC]; d=J(r[0:4]); tx=J(r[9:49])[:r[8]]; pub=J(r[49:57]); addr=J(r[57:60])[:20]
    assert PrivateKey(d).public_key.format(False)[1:]==pub
    assert bytes.fromhex(Account.from_key(d).address[2:])==addr
    sig=J(r[60:68]); assert int.from_bytes(sig[32:],"big")<=N//2
    z=kec(tx)
    rec=PublicKey.from_signature_and_message(sig+bytes([r[68]]),z,hasher=None).format(False)[1:]
    assert rec==pub and kec(rec)[12:]==addr
    n+=1
print(n,"vectors: pubkey=coincurve, address=eth_account, ecrecover=address, s<=n/2")
