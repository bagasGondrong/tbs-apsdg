#!/usr/bin/env python3
"""Generate tb/test_vectors.hex matching secure_uart_top.sv (Alwi's RTL).
Per scenario: 17 input bytes + 17 expected output bytes = 34 bytes.
Run from repo root:  python tb/gen_vectors.py
"""
import os

SBOX = [0xC,0x5,0x6,0xB,0x9,0x0,0xA,0xD,0x3,0xE,0xF,0x8,0x4,0x7,0x1,0x2]
MASK80 = (1 << 80) - 1
KEY = 0x0123456789ABCDEF0123

def present80_encrypt(block, key):
    state = block
    for rnd in range(1, 32):
        state ^= key >> 16
        s = 0
        for i in range(16):
            s |= SBOX[(state >> (4 * i)) & 0xF] << (4 * i)
        p = 0
        for i in range(63):
            p |= ((s >> i) & 1) << ((i * 16) % 63)
        p |= (s >> 63) << 63
        state = p
        key = ((key << 61) | (key >> 19)) & MASK80
        key = (key & ~(0xF << 76)) | (SBOX[key >> 76] << 76)
        key ^= rnd << 15
    return state ^ (key >> 16)

def self_test():
    vec = [(0, 0, 0x5579C1387B228445),
           (0, (1 << 80) - 1, 0xE72C46C0F5945049),
           ((1 << 64) - 1, 0, 0xA112FFC72F68417B),
           ((1 << 64) - 1, (1 << 80) - 1, 0x3333DCD3213210D2)]
    for pt, k, ct in vec:
        assert present80_encrypt(pt, k) == ct, "PRESENT-80 vector mismatch"
    print("PRESENT-80 ISO/IEC 29192-2 vectors: OK")

def b(v, n): return list(v.to_bytes(n, "big"))

def mac_tag(nonce, ct):
    m1 = present80_encrypt((0xA2 << 56) | (nonce << 24), KEY)
    return present80_encrypt(m1 ^ ct, KEY) >> 32

def encrypt(nonce, pt):
    ks = present80_encrypt((nonce << 32) | 1, KEY)
    ct = pt ^ ks
    return ct, mac_tag(nonce, ct)

def main():
    self_test()
    pt = 0x0123456789ABCDEF
    ct1, tag1 = encrypt(1, pt)
    ct2, tag2 = encrypt(2, pt)
    ct3, tag3 = encrypt(3, pt)
    zeros = [0] * 16
    sc = [
        b(0xA1,1)+b(1,4)+b(pt,8)+b(0,4)        + b(0xA2,1)+b(1,4)+b(ct1,8)+b(tag1,4),
        b(0xA2,1)+b(2,4)+b(ct2,8)+b(tag2,4)    + b(0xC1,1)+b(2,4)+b(pt,8)+b(0,4),
        b(0xA2,1)+b(3,4)+b(ct3 ^ 1,8)+b(tag3,4)+ [0xE1]+zeros,
        b(0xA2,1)+b(1,4)+b(ct1,8)+b(tag1,4)    + [0xE2]+zeros,
    ]
    out = [x for s in sc for x in s]
    assert len(out) == 136
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "test_vectors.hex")
    with open(path, "w") as f:
        for x in out: f.write(f"{x:02X}\n")
    print("wrote", path, len(out), "bytes")

if __name__ == "__main__":
    main()
