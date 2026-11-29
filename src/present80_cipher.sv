// =============================================================================
// Module: present80_cipher
// Standard: ISO/IEC 29192-2 Lightweight Cryptography
// Description: Iterative PRESENT-80 Block Cipher Core
//              - 64-bit Plaintext block
//              - 80-bit Key
//              - 31 rounds + 1 post-whitening round
//              - Latency: 31 clock cycles per 64-bit block encryption
// Course: Aplikasi Sistem Digital (ACK3DAB3)
// Author: Aldi (Verification & FPGA Integration Lead)
// =============================================================================

`timescale 1ns / 1ps

module present80_cipher (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        start,
    input  logic [63:0] plaintext,
    input  logic [79:0] key,
    output logic [63:0] ciphertext,
    output logic        done,
    output logic        busy
);

    // 4-bit S-Box Function (ISO/IEC 29192-2 Table 1)
    function automatic [3:0] sbox(input [3:0] in);
        case (in)
            4'h0: sbox = 4'hC;
            4'h1: sbox = 4'h5;
            4'h2: sbox = 4'h6;
            4'h3: sbox = 4'hB;
            4'h4: sbox = 4'h9;
            4'h5: sbox = 4'h0;
            4'h6: sbox = 4'hA;
            4'h7: sbox = 4'hD;
            4'h8: sbox = 4'h3;
            4'h9: sbox = 4'hE;
            4'hA: sbox = 4'hF;
            4'hB: sbox = 4'h8;
            4'hC: sbox = 4'h4;
            4'hD: sbox = 4'h7;
            4'hE: sbox = 4'h1;
            4'hF: sbox = 4'h2;
        endcase
    endfunction

    // Bit Permutation (pLayer) Function (ISO/IEC 29192-2 Table 2)
    function automatic [63:0] player(input [63:0] in);
        int i, p;
        begin
            player = 64'd0;
            for (i = 0; i < 64; i = i + 1) begin
                p = (i / 4) + 16 * (i % 4);
                player[p] = in[i];
            end
        end
    endfunction

    // Key Schedule Update Function
    function automatic [79:0] update_key(input [79:0] k, input [4:0] round_ctr);
        logic [79:0] k_rot;
        logic [3:0]  top_sbox;
        begin
            // 1. Rotate left 61 bits (equivalent to rotate right 19 bits)
            k_rot = {k[18:0], k[79:19]};
            // 2. S-box on 4 most significant bits
            top_sbox = sbox(k_rot[79:76]);
            // 3. XOR round counter with bits [19:15]
            update_key = {top_sbox, k_rot[75:20], (k_rot[19:15] ^ round_ctr), k_rot[14:0]};
        end
    endfunction

    // Registers
    logic [63:0] state_reg;
    logic [79:0] key_reg;
    logic [4:0]  round_reg;
    logic        active_reg;

    // Combinational Round Signals
    logic [63:0] round_key;
    logic [63:0] state_after_xor;
    logic [63:0] state_after_sbox;
    logic [63:0] state_after_player;
    logic [79:0] key_next;
    logic [63:0] k32_post_whitening;

    assign round_key = key_reg[79:16];
    assign state_after_xor = state_reg ^ round_key;

    // S-Box layer: 16 parallel 4-bit S-boxes
    always_comb begin
        for (int nibble = 0; nibble < 16; nibble = nibble + 1) begin
            state_after_sbox[nibble*4 +: 4] = sbox(state_after_xor[nibble*4 +: 4]);
        end
    end

    assign state_after_player = player(state_after_sbox);
    assign key_next = update_key(key_reg, round_reg);
    assign k32_post_whitening = key_next[79:16];

    // Main Control FSM / Round Counter
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_reg   <= 64'd0;
            key_reg     <= 80'd0;
            round_reg   <= 5'd0;
            active_reg  <= 1'b0;
            done        <= 1'b0;
            ciphertext  <= 64'd0;
        end else begin
            done <= 1'b0; // Default pulse
            if (start && !active_reg) begin
                state_reg   <= plaintext;
                key_reg     <= key;
                round_reg   <= 5'd1;
                active_reg  <= 1'b1;
            end else if (active_reg) begin
                if (round_reg == 5'd31) begin
                    // Final round (31) complete: Apply post-whitening K_32
                    ciphertext  <= state_after_player ^ k32_post_whitening;
                    done        <= 1'b1;
                    active_reg  <= 1'b0;
                    round_reg   <= 5'd0;
                end else begin
                    state_reg   <= state_after_player;
                    key_reg     <= key_next;
                    round_reg   <= round_reg + 5'd1;
                end
            end
        end
    end

    assign busy = active_reg;

endmodule
