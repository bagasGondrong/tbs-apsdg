#!/usr/bin/env python3
"""
===============================================================================
PRESENT-80 Golden Model & Secure UART Protocol Test Vector Generator
Standard: ISO/IEC 29192-2 Lightweight Cryptography
Synchronized with: src/secure_uart_top.sv (17-byte Input / 17-byte Output)
Course: Aplikasi Sistem Digital (ACK3DAB3)
Author: Aldi (Verification & FPGA Integration Lead)
===============================================================================
"""

import os
import sys

# PRESENT 4-bit S-Box (ISO/IEC 29192-2 Table 1)
S_BOX = [0xC, 0x5, 0x6, 0xB, 0x9, 0x0, 0xA, 0xD, 0x3, 0xE, 0xF, 0x8, 0x4, 0x7, 0x1, 0x2]

# PRESENT Bit Permutation Table (ISO/IEC 29192-2 Table 2)
# Equivalent to (i * 16) % 63 for i in 0..62, and 63 for i == 63
P_BOX = [(i // 4) + 16 * (i % 4) for i in range(64)]

# Default 80-bit Key matching src/secure_uart_top.sv
DEFAULT_KEY_80 = 0x0123456789ABCDEF0123

# Protocol Header & Response Codes matching src/secure_uart_top.sv
HDR_ENC        = 0xA1
HDR_DEC        = 0xA2
MAC_HDR        = 0xA2
RSP_ENC_OK     = 0xA2
RSP_ACK        = 0xC1
RSP_ERR_AUTH   = 0xE1
RSP_ERR_REPLAY = 0xE2
RSP_ERR_HDR    = 0xE3


def present80_encrypt(plaintext: int, key: int) -> int:
    """
    Encrypt a 64-bit block using PRESENT-80 (31 rounds + post-whitening).
    """
    state = plaintext & 0xFFFFFFFFFFFFFFFF
    k = key & ((1 << 80) - 1)

    for round_num in range(1, 32):
        # 1. addRoundKey (top 64 bits of 80-bit key register)
        round_key = (k >> 16) & 0xFFFFFFFFFFFFFFFF
        state ^= round_key

        # 2. sBoxLayer (16 parallel 4-bit S-boxes)
        new_state = 0
        for nibble in range(16):
            nibble_val = (state >> (nibble * 4)) & 0xF
            new_state |= (S_BOX[nibble_val] << (nibble * 4))
        state = new_state

        # 3. pLayer (bit permutation)
        permuted_state = 0
        for bit in range(64):
            if (state >> bit) & 1:
                permuted_state |= (1 << P_BOX[bit])
        state = permuted_state

        # 4. Key Schedule update
        k = ((k << 61) & ((1 << 80) - 1)) | (k >> 19)
        top4 = (k >> 76) & 0xF
        k = (k & ~(0xF << 76)) | (S_BOX[top4] << 76)
        k ^= (round_num << 15)

    # Post-whitening with K_32
    round_key = (k >> 16) & 0xFFFFFFFFFFFFFFFF
    state ^= round_key
    return state & 0xFFFFFFFFFFFFFFFF


def self_check_iso_vectors() -> bool:
    """
    Verify PRESENT-80 against official ISO/IEC 29192-2 Appendix I test vectors.
    """
    test_cases = [
        (0x0000000000000000, 0x00000000000000000000, 0x5579C1387B228445),
        (0xFFFFFFFFFFFFFFFF, 0x00000000000000000000, 0xA112FFC72F68417B),
        (0x0000000000000000, 0xFFFFFFFFFFFFFFFFFFFF, 0xE72C46C0F5945049),
        (0xFFFFFFFFFFFFFFFF, 0xFFFFFFFFFFFFFFFFFFFF, 0x3333DCD3213210D2),
    ]

    print("=" * 70)
    print("1. RUNNING PRESENT-80 ISO/IEC 29192-2 OFFICIAL TEST VECTORS:")
    print("=" * 70)
    all_pass = True
    for idx, (pt, k, expected_ct) in enumerate(test_cases, 1):
        ct = present80_encrypt(pt, k)
        status = "PASS" if ct == expected_ct else "FAIL"
        if status != "PASS":
            all_pass = False
        print(f"  Test {idx}: PT=0x{pt:016X} Key=0x{k:020X}")
        print(f"          Expected CT=0x{expected_ct:016X}")
        print(f"          Computed CT=0x{ct:016X} -> [{status}]")
    print("-" * 70)
    if all_pass:
        print("  >> ALL ISO/IEC 29192-2 OFFICIAL TEST VECTORS PASSED!")
    else:
        print("  >> CRITICAL ERROR: PRESENT-80 FAILED OFFICIAL VECTORS!")
    print("=" * 70)
    return all_pass


def ctr_crypt(nonce32: int, data64: int, key: int = DEFAULT_KEY_80) -> int:
    """
    CTR mode encryption/decryption: CTR block = {nonce32, 32'h00000001}.
    """
    counter_block = ((nonce32 & 0xFFFFFFFF) << 32) | 0x00000001
    keystream = present80_encrypt(counter_block, key)
    return (data64 ^ keystream) & 0xFFFFFFFFFFFFFFFF


def compute_cbc_mac(nonce32: int, ciphertext64: int, key: int = DEFAULT_KEY_80) -> int:
    """
    CBC-MAC Tag matching src/secure_uart_top.sv:
      Block 1 = {8'hA2, nonce32, 24'h0}
      Block 2 = E_K(Block 1) ^ ciphertext64
      Tag     = E_K(Block 2)[63:32]
    """
    block1 = (MAC_HDR << 56) | ((nonce32 & 0xFFFFFFFF) << 24)
    s1 = present80_encrypt(block1, key)
    s2 = present80_encrypt(s1 ^ (ciphertext64 & 0xFFFFFFFFFFFFFFFF), key)
    return (s2 >> 32) & 0xFFFFFFFF


def pack_frame(hdr: int, nonce: int, payload: int, tag: int) -> list:
    """Pack a 17-byte Secure UART frame (big-endian)."""
    return (
        [hdr & 0xFF]
        + list((nonce & 0xFFFFFFFF).to_bytes(4, "big"))
        + list((payload & 0xFFFFFFFFFFFFFFFF).to_bytes(8, "big"))
        + list((tag & 0xFFFFFFFF).to_bytes(4, "big"))
    )


class SecureUARTDeviceModel:
    """
    Cycle-behavior-accurate Golden Model of src/secure_uart_top.sv.
    - Input frame : 17 bytes -> HDR(1) | NONCE(4) | PAYLOAD(8) | TAG(4)
    - Output frame: 17 bytes -> RSP(1) | NONCE(4) | DATA(8)    | TAG(4)
    - Replay protection applies to A2 (Decrypt+Verify): nonce > last_nonce,
      checked after CBC-MAC authentication check.
    """

    def __init__(self, key: int = DEFAULT_KEY_80):
        self.key = key
        self.last_nonce = 0

    def process_frame(self, frame_bytes: list) -> list:
        if len(frame_bytes) != 17:
            raise ValueError(f"Input frame must be 17 bytes, got {len(frame_bytes)}")

        hdr = frame_bytes[0]
        nonce = int.from_bytes(frame_bytes[1:5], "big")
        payload = int.from_bytes(frame_bytes[5:13], "big")
        tag_rx = int.from_bytes(frame_bytes[13:17], "big")

        if hdr == HDR_ENC:
            ct = ctr_crypt(nonce, payload, self.key)
            tag = compute_cbc_mac(nonce, ct, self.key)
            return pack_frame(RSP_ENC_OK, nonce, ct, tag)

        if hdr == HDR_DEC:
            expected_tag = compute_cbc_mac(nonce, payload, self.key)
            if expected_tag != tag_rx:
                return [RSP_ERR_AUTH] + [0x00] * 16
            if nonce <= self.last_nonce:
                return [RSP_ERR_REPLAY] + [0x00] * 16
            pt = ctr_crypt(nonce, payload, self.key)
            self.last_nonce = nonce
            return pack_frame(RSP_ACK, nonce, pt, 0)

        return [RSP_ERR_HDR] + [0x00] * 16


def generate_scenarios(key: int = DEFAULT_KEY_80) -> list:
    """
    Generate the 4 standard verification scenarios synchronized with RTL & gen_vectors.py:
      1) Normal Encrypt + Generate MAC (0xA1, Nonce=1 -> 0xA2 wire packet)
      2) Normal Decrypt + Verify MAC   (0xA2, Nonce=2 -> 0xC1 ACK)
      3) Tampering Attack              (0xA2, Nonce=3, 1-bit CT flip -> 0xE1 ERR_AUTH)
      4) Replay Attack                 (0xA2, Nonce=1 stale -> 0xE2 ERR_REPLAY)
    """
    model = SecureUARTDeviceModel(key)
    pt = 0x0123456789ABCDEF

    # Precompute valid encrypted packets for Nonce 1, 2, 3
    ct1 = ctr_crypt(1, pt, key)
    tag1 = compute_cbc_mac(1, ct1, key)

    ct2 = ctr_crypt(2, pt, key)
    tag2 = compute_cbc_mac(2, ct2, key)

    ct3 = ctr_crypt(3, pt, key)
    tag3 = compute_cbc_mac(3, ct3, key)

    raw_defs = [
        (
            "Scenario 1: Normal Encrypt + Generate MAC",
            "Encrypt command (0xA1) with Nonce=1. Expects 0xA2 packet with CT and CBC-MAC.",
            pack_frame(HDR_ENC, 1, pt, 0),
        ),
        (
            "Scenario 2: Normal Decrypt + Verify MAC",
            "Decrypt command (0xA2) with fresh Nonce=2 & valid MAC. Expects ACK (0xC1) & PT.",
            pack_frame(HDR_DEC, 2, ct2, tag2),
        ),
        (
            "Scenario 3: Tampering Attack (1-Bit Ciphertext Flip)",
            "Decrypt command (0xA2) with Nonce=3 & 1-bit flipped CT. Expects ERR_AUTH (0xE1).",
            pack_frame(HDR_DEC, 3, ct3 ^ 0x1, tag3),
        ),
        (
            "Scenario 4: Replay Attack (Stale Nonce)",
            "Valid packet with old Nonce=1 resent when last_nonce=2. Expects ERR_REPLAY (0xE2).",
            pack_frame(HDR_DEC, 1, ct1, tag1),
        ),
    ]

    scenarios = []
    for name, desc, in_bytes in raw_defs:
        out_bytes = model.process_frame(in_bytes)
        scenarios.append({
            "name": name,
            "description": desc,
            "input_bytes": in_bytes,
            "output_bytes": out_bytes,
            "rsp_code": out_bytes[0],
            "rsp_nonce": int.from_bytes(out_bytes[1:5], "big"),
            "rsp_data": int.from_bytes(out_bytes[5:13], "big"),
            "rsp_tag": int.from_bytes(out_bytes[13:17], "big"),
        })
    return scenarios


def write_test_vectors_hex(scenarios: list, filepath: str) -> None:
    """
    Write 136 bytes (4 scenarios * 34 bytes, one byte per line) to tb/test_vectors.hex,
    matching tb/gen_vectors.py and tb/tb_secure_uart.sv ($readmemh).
    """
    os.makedirs(os.path.dirname(os.path.abspath(filepath)), exist_ok=True)
    flat_bytes = []
    for sc in scenarios:
        flat_bytes.extend(sc["input_bytes"])
        flat_bytes.extend(sc["output_bytes"])
    assert len(flat_bytes) == 136, f"Expected 136 bytes, got {len(flat_bytes)}"
    with open(filepath, "w", encoding="utf-8") as f:
        for byte_val in flat_bytes:
            f.write(f"{byte_val:02X}\n")


def main() -> None:
    print("\n" + "#" * 70)
    print("# PRESENT-80 GOLDEN MODEL & SECURE UART VERIFICATION ENVIRONMENT")
    print("#" * 70)

    if not self_check_iso_vectors():
        sys.exit(1)

    print("\n" + "=" * 70)
    print("2. GENERATING 4 SECURE UART PROTOCOL SCENARIOS (17B IN / 17B OUT):")
    print("=" * 70)
    scenarios = generate_scenarios()

    rsp_names = {
        RSP_ENC_OK: "ENC_OK (0xA2)",
        RSP_ACK: "ACK (0xC1)",
        RSP_ERR_AUTH: "ERR_AUTH (0xE1)",
        RSP_ERR_REPLAY: "ERR_REPLAY (0xE2)",
        RSP_ERR_HDR: "ERR_HDR (0xE3)",
    }

    for idx, sc in enumerate(scenarios, 1):
        print(f"\n[{idx}] {sc['name']}")
        print(f"    Info        : {sc['description']}")
        print(f"    Input  (17B): {' '.join(f'{b:02X}' for b in sc['input_bytes'])}")
        print(f"    Output (17B): {' '.join(f'{b:02X}' for b in sc['output_bytes'])}")
        rname = rsp_names.get(sc["rsp_code"], f"0x{sc['rsp_code']:02X}")
        print(
            f"    Parsed Resp : Rsp={rname}, Nonce=0x{sc['rsp_nonce']:08X}, "
            f"Data=0x{sc['rsp_data']:016X}, Tag=0x{sc['rsp_tag']:08X}"
        )

    out_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "test_vectors.hex")
    write_test_vectors_hex(scenarios, out_path)
    print("\n" + "=" * 70)
    print(f"3. TEST VECTORS (136 BYTES) WRITTEN TO: {out_path}")
    print("=" * 70 + "\n")


if __name__ == "__main__":
    main()
