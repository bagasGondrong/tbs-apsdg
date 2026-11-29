#!/usr/bin/env python3
"""
===============================================================================
PRESENT-80 Golden Model & Secure UART Protocol Test Vector Generator
Standard: ISO/IEC 29192-2 Lightweight Cryptography
Course: Aplikasi Sistem Digital (ACK3DAB3)
Author: Aldi (Verification & FPGA Integration Lead)
===============================================================================
"""

import sys
import os

# PRESENT 4-bit S-Box (ISO/IEC 29192-2 Table 1)
S_BOX = [0xC, 0x5, 0x6, 0xB, 0x9, 0x0, 0xA, 0xD, 0x3, 0xE, 0xF, 0x8, 0x4, 0x7, 0x1, 0x2]

# PRESENT 4-bit Inverse S-Box
INV_S_BOX = [0x5, 0xE, 0xF, 0x8, 0xC, 0x1, 0x2, 0xD, 0xB, 0x4, 0x6, 0x3, 0x0, 0x7, 0x9, 0xA]

# PRESENT Bit Permutation Table (ISO/IEC 29192-2 Table 2)
# P(i) = (i // 4) + 16 * (i % 4) for i in [0..63]
P_BOX = [(i // 4) + 16 * (i % 4) for i in range(64)]

# Default 80-bit Key specified for Tubes
DEFAULT_KEY_80 = 0x0123456789ABCDEF0123

# Protocol Constants
CMD_ENCRYPT = 0xA1
CMD_DECRYPT = 0xA2

STATUS_ACK        = 0x00
STATUS_ERR_AUTH   = 0xE1
STATUS_ERR_REPLAY = 0xE2


def present80_encrypt(plaintext: int, key: int) -> int:
    """
    Encrypt a 64-bit plaintext using PRESENT-80 (31 rounds + post-whitening).
    
    Args:
        plaintext (int): 64-bit plaintext integer
        key (int): 80-bit key integer
        
    Returns:
        int: 64-bit ciphertext integer
    """
    state = plaintext & 0xFFFFFFFFFFFFFFFF
    k = key & ((1 << 80) - 1)
    
    for round_num in range(1, 32):
        # 1. addRoundKey: XOR round key (64 MSBs of key register) into state
        round_key = (k >> 16) & 0xFFFFFFFFFFFFFFFF
        state ^= round_key
        
        # 2. sBoxLayer: 16 parallel 4-bit S-boxes
        new_state = 0
        for nibble in range(16):
            nibble_val = (state >> (nibble * 4)) & 0xF
            new_state |= (S_BOX[nibble_val] << (nibble * 4))
        state = new_state
        
        # 3. pLayer: Bit permutation
        permuted_state = 0
        for bit in range(64):
            if (state >> bit) & 1:
                permuted_state |= (1 << P_BOX[bit])
        state = permuted_state
        
        # 4. Key Schedule update:
        # 4a. Rotate key left by 61 bits
        k = ((k << 61) & ((1 << 80) - 1)) | (k >> 19)
        # 4b. S-box on 4 most significant bits [79:76]
        top4 = (k >> 76) & 0xF
        k = (k & ~(0xF << 76)) | (S_BOX[top4] << 76)
        # 4c. XOR round counter with bits [19:15]
        k ^= (round_num << 15)
        
    # Post-whitening: addRoundKey with K_32
    round_key = (k >> 16) & 0xFFFFFFFFFFFFFFFF
    state ^= round_key
    
    return state & 0xFFFFFFFFFFFFFFFF


def self_check_iso_vectors() -> bool:
    """
    Verify PRESENT-80 against official ISO/IEC 29192-2 / Appendix I test vectors.
    """
    test_cases = [
        # (Plaintext, Key, Expected Ciphertext)
        (0x0000000000000000, 0x00000000000000000000, 0x5579C1387B228445),
        (0xFFFFFFFFFFFFFFFF, 0x00000000000000000000, 0xA112FFC72F68417B),
        (0x0000000000000000, 0xFFFFFFFFFFFFFFFFFFFF, 0xE72C46C0F5945049),
        (0xFFFFFFFFFFFFFFFF, 0xFFFFFFFFFFFFFFFFFFFF, 0x3333DCD3213210D2)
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


def ctr_encrypt_decrypt(nonce32: int, data64: int, key: int = DEFAULT_KEY_80) -> int:
    """
    CTR mode encryption/decryption.
    Counter block = {nonce32, 32'h00000001}
    Keystream = PRESENT-80(counter_block, key)
    Result = data64 ^ Keystream
    """
    counter_block = ((nonce32 & 0xFFFFFFFF) << 32) | 0x00000001
    keystream = present80_encrypt(counter_block, key)
    return (data64 ^ keystream) & 0xFFFFFFFFFFFFFFFF


def compute_cbc_mac(header: int, nonce32: int, ciphertext64: int, key: int = DEFAULT_KEY_80) -> int:
    """
    Compute CBC-MAC Tag according to Tubes specification:
    Block 1: (header << 56) | (nonce32 << 24)
    Encrypt PRESENT-80 over Block 1 -> S1
    Block 2: S1 ^ ciphertext64
    Encrypt PRESENT-80 over Block 2 -> S2
    Tag: 32-bit MSB of S2 -> (S2 >> 32) & 0xFFFFFFFF
    """
    block1 = ((header & 0xFF) << 56) | ((nonce32 & 0xFFFFFFFF) << 24)
    s1 = present80_encrypt(block1, key)
    block2 = s1 ^ ciphertext64
    s2 = present80_encrypt(block2, key)
    tag32 = (s2 >> 32) & 0xFFFFFFFF
    return tag32


class SecureUARTDeviceModel:
    """
    Stateful Golden Model of secure_uart_top hardware.
    Tracks replay protection state (last_nonce).
    """
    def __init__(self, key: int = DEFAULT_KEY_80):
        self.key = key
        self.last_nonce = 0
        
    def process_frame(self, frame_bytes: list) -> tuple:
        """
        Process a 17-byte input frame:
        [Header (1B)] + [Nonce (4B)] + [Payload (8B)] + [Tag (4B)]
        
        Returns:
            (status_byte, data_64bit, tag_32bit)
        """
        if len(frame_bytes) != 17:
            raise ValueError(f"Input frame must be 17 bytes, got {len(frame_bytes)}")
            
        header = frame_bytes[0]
        nonce = int.from_bytes(frame_bytes[1:5], byteorder='big')
        payload = int.from_bytes(frame_bytes[5:13], byteorder='big')
        received_tag = int.from_bytes(frame_bytes[13:17], byteorder='big')
        
        # Step 1: Replay Protection Check (Nonce must be strictly increasing)
        if nonce <= self.last_nonce:
            return (STATUS_ERR_REPLAY, 0x0000000000000000, 0x00000000)
            
        if header == CMD_ENCRYPT:
            # Encrypt + Generate MAC
            ciphertext = ctr_encrypt_decrypt(nonce, payload, self.key)
            computed_tag = compute_cbc_mac(header, nonce, ciphertext, self.key)
            self.last_nonce = nonce
            return (STATUS_ACK, ciphertext, computed_tag)
            
        elif header == CMD_DECRYPT:
            # Decrypt + Verify MAC
            # For decrypt, payload in input frame is ciphertext
            expected_tag = compute_cbc_mac(header, nonce, payload, self.key)
            if received_tag != expected_tag:
                # Authentication failed! Do NOT update nonce.
                return (STATUS_ERR_AUTH, 0x0000000000000000, 0x00000000)
                
            # Authentication succeeded
            self.last_nonce = nonce
            plaintext = ctr_encrypt_decrypt(nonce, payload, self.key)
            return (STATUS_ACK, plaintext, expected_tag)
            
        else:
            # Unknown header treated as auth error
            return (STATUS_ERR_AUTH, 0x0000000000000000, 0x00000000)


def generate_scenarios():
    """
    Generates the 4 required test scenarios:
      1) Normal Encrypt + Generate MAC (valid -> ACK)
      2) Normal Decrypt + Verify MAC (valid -> ACK)
      3) Tampering Attack (1 bit ciphertext modified -> ERR_AUTH / 0xE1)
      4) Replay Attack (valid packet resent with old nonce -> ERR_REPLAY / 0xE2)
    """
    model = SecureUARTDeviceModel(DEFAULT_KEY_80)
    scenarios = []
    
    # ----------------------------------------------------
    # Scenario 1: Normal Encrypt + Generate MAC
    # ----------------------------------------------------
    s1_header = CMD_ENCRYPT
    s1_nonce = 0x00000001
    s1_plaintext = 0x0123456789ABCDEF
    s1_dummy_tag = 0x00000000
    
    s1_in = [s1_header] + \
            list(s1_nonce.to_bytes(4, 'big')) + \
            list(s1_plaintext.to_bytes(8, 'big')) + \
            list(s1_dummy_tag.to_bytes(4, 'big'))
            
    s1_status, s1_data, s1_tag = model.process_frame(s1_in)
    s1_out = [s1_status] + \
             list(s1_data.to_bytes(8, 'big')) + \
             list(s1_tag.to_bytes(4, 'big'))
             
    scenarios.append({
        "name": "Scenario 1: Normal Encrypt + Generate MAC",
        "description": "Valid encrypt command with fresh Nonce=1. Expects ACK, ciphertext, and valid CBC-MAC.",
        "input_bytes": s1_in,
        "output_bytes": s1_out,
        "status_code": s1_status,
        "data": s1_data,
        "tag": s1_tag
    })
    
    # ----------------------------------------------------
    # Scenario 2: Normal Decrypt + Verify MAC
    # ----------------------------------------------------
    s2_header = CMD_DECRYPT
    s2_nonce = 0x00000002
    s2_plaintext = 0xFEDCBA9876543210
    # Prepare ciphertext and valid MAC tag using model's helper
    s2_ciphertext = ctr_encrypt_decrypt(s2_nonce, s2_plaintext, DEFAULT_KEY_80)
    s2_valid_tag = compute_cbc_mac(s2_header, s2_nonce, s2_ciphertext, DEFAULT_KEY_80)
    
    s2_in = [s2_header] + \
            list(s2_nonce.to_bytes(4, 'big')) + \
            list(s2_ciphertext.to_bytes(8, 'big')) + \
            list(s2_valid_tag.to_bytes(4, 'big'))
            
    s2_status, s2_data, s2_tag = model.process_frame(s2_in)
    s2_out = [s2_status] + \
             list(s2_data.to_bytes(8, 'big')) + \
             list(s2_tag.to_bytes(4, 'big'))
             
    scenarios.append({
        "name": "Scenario 2: Normal Decrypt + Verify MAC",
        "description": "Valid decrypt command with fresh Nonce=2 and authentic MAC. Expects ACK, recovered plaintext, and tag.",
        "input_bytes": s2_in,
        "output_bytes": s2_out,
        "status_code": s2_status,
        "data": s2_data,
        "tag": s2_tag
    })
    
    # ----------------------------------------------------
    # Scenario 3: Tampering Attack (1 bit ciphertext modified)
    # ----------------------------------------------------
    s3_header = CMD_DECRYPT
    s3_nonce = 0x00000003
    s3_plaintext = 0xAABBCCDDEEFF0011
    s3_ciphertext_clean = ctr_encrypt_decrypt(s3_nonce, s3_plaintext, DEFAULT_KEY_80)
    s3_valid_tag = compute_cbc_mac(s3_header, s3_nonce, s3_ciphertext_clean, DEFAULT_KEY_80)
    # Tamper with 1 bit of ciphertext (flip LSB)
    s3_ciphertext_tampered = s3_ciphertext_clean ^ 0x0000000000000001
    
    s3_in = [s3_header] + \
            list(s3_nonce.to_bytes(4, 'big')) + \
            list(s3_ciphertext_tampered.to_bytes(8, 'big')) + \
            list(s3_valid_tag.to_bytes(4, 'big'))
            
    s3_status, s3_data, s3_tag = model.process_frame(s3_in)
    s3_out = [s3_status] + \
             list(s3_data.to_bytes(8, 'big')) + \
             list(s3_tag.to_bytes(4, 'big'))
             
    scenarios.append({
        "name": "Scenario 3: Tampering Attack (Bit Flip)",
        "description": "Decrypt command with 1-bit tampered ciphertext. MAC verification fails. Expects ERR_AUTH (0xE1).",
        "input_bytes": s3_in,
        "output_bytes": s3_out,
        "status_code": s3_status,
        "data": s3_data,
        "tag": s3_tag
    })
    
    # ----------------------------------------------------
    # Scenario 4: Replay Attack (Resending old nonce)
    # ----------------------------------------------------
    # Resend Scenario 1 packet with old Nonce=1 (last valid nonce is currently 2)
    s4_in = list(s1_in)
    s4_status, s4_data, s4_tag = model.process_frame(s4_in)
    s4_out = [s4_status] + \
             list(s4_data.to_bytes(8, 'big')) + \
             list(s4_tag.to_bytes(4, 'big'))
             
    scenarios.append({
        "name": "Scenario 4: Replay Attack (Stale Nonce)",
        "description": "Replay of previously accepted packet with Nonce=1 (current state=2). Expects ERR_REPLAY (0xE2).",
        "input_bytes": s4_in,
        "output_bytes": s4_out,
        "status_code": s4_status,
        "data": s4_data,
        "tag": s4_tag
    })
    
    return scenarios


def write_test_vectors_hex(scenarios: list, filepath: str):
    """
    Write scenarios into hex file readable by SystemVerilog $readmemh.
    Each scenario consists of 30 bytes:
      Bytes [0..16]  : 17-byte input frame
      Bytes [17..29] : 13-byte expected output frame
    Total 4 scenarios = 120 bytes.
    """
    os.makedirs(os.path.dirname(os.path.abspath(filepath)), exist_ok=True)
    with open(filepath, "w") as f:
        f.write("// =============================================================================\n")
        f.write("// PRESENT-80 SECURE UART TEST VECTORS ($readmemh format)\n")
        f.write("// Auto-generated by golden_model.py\n")
        f.write("// Each test scenario occupies exactly 30 bytes:\n")
        f.write("//   - Offset [0..16]  : 17-Byte Input Frame\n")
        f.write("//   - Offset [17..29] : 13-Byte Expected Output Frame\n")
        f.write("// Total: 4 Scenarios * 30 Bytes = 120 Bytes\n")
        f.write("// =============================================================================\n\n")
        
        for idx, sc in enumerate(scenarios, 1):
            f.write(f"// -----------------------------------------------------------------------------\n")
            f.write(f"// {sc['name']}\n")
            f.write(f"// Description: {sc['description']}\n")
            f.write(f"// -----------------------------------------------------------------------------\n")
            f.write("// Input Frame (17 Bytes): Header(1B) Nonce(4B) Payload(8B) Tag(4B)\n")
            f.write(" ".join(f"{b:02X}" for b in sc["input_bytes"]) + "\n")
            f.write("// Expected Output Frame (13 Bytes): Status(1B) Data(8B) Tag(4B)\n")
            f.write(" ".join(f"{b:02X}" for b in sc["output_bytes"]) + "\n\n")


def main():
    print("\n" + "#" * 70)
    print("# PRESENT-80 GOLDEN MODEL & SECURE UART VERIFICATION ENVIRONMENT")
    print("#" * 70)
    
    # 1. Run official ISO test vector self-check
    if not self_check_iso_vectors():
        sys.exit(1)
        
    # 2. Generate the 4 protocol test scenarios
    print("\n" + "=" * 70)
    print("2. GENERATING 4 SECURE UART PROTOCOL SCENARIOS:")
    print("=" * 70)
    scenarios = generate_scenarios()
    
    for idx, sc in enumerate(scenarios, 1):
        print(f"\n[{idx}] {sc['name']}")
        print(f"    Info       : {sc['description']}")
        print(f"    Input (17B): {' '.join(f'{b:02X}' for b in sc['input_bytes'])}")
        print(f"    Expected Output (13B): {' '.join(f'{b:02X}' for b in sc['output_bytes'])}")
        status_name = {STATUS_ACK: "ACK (0x00)", STATUS_ERR_AUTH: "ERR_AUTH (0xE1)", STATUS_ERR_REPLAY: "ERR_REPLAY (0xE2)"}.get(sc['status_code'], f"0x{sc['status_code']:02X}")
        print(f"    Parsed Resp: Status={status_name}, Data=0x{sc['data']:016X}, Tag=0x{sc['tag']:08X}")
        
    # 3. Write out tb/test_vectors.hex
    out_path = os.path.join(os.path.dirname(__file__), "test_vectors.hex")
    write_test_vectors_hex(scenarios, out_path)
    print("\n" + "=" * 70)
    print(f"3. TEST VECTORS SUCCESSFULLY WRITTEN TO: {out_path}")
    print("=" * 70 + "\n")


if __name__ == "__main__":
    main()
