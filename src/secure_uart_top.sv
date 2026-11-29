// =============================================================================
// Module: secure_uart_top
// Description: Top-Level Secure UART Core with PRESENT-80 (CTR + CBC-MAC)
// Protocol:
//   Input Frame  (17 Bytes): Header(1B) Nonce(4B) Payload(8B) Tag(4B)
//   Output Frame (13 Bytes): Status(1B) Data(8B) Tag(4B)
// Features:
//   - Parameterizable Clock and Baud rate
//   - PRESENT-80 Hardware Block Cipher Engine (ISO/IEC 29192-2)
//   - CTR Mode Encryption & Decryption
//   - CBC-MAC Generation & Verification
//   - Hardware Replay Protection (Monotonic Nonce tracking)
// Course: Aplikasi Sistem Digital (ACK3DAB3)
// Author: Aldi (Verification & FPGA Integration Lead)
// =============================================================================

`timescale 1ns / 1ps

module secure_uart_top #(
    parameter int CLK_FREQ   = 50_000_000,
    parameter int BAUD_RATE  = 115_200,
    parameter logic [79:0] KEY = 80'h0123456789ABCDEF0123
)(
    input  logic clk,
    input  logic rst_n,
    input  logic rx,
    output logic tx,
    output logic status_ack,
    output logic status_err_auth,
    output logic status_err_replay
);

    // Protocol Header & Status Codes
    localparam logic [7:0] CMD_ENCRYPT       = 8'hA1;
    localparam logic [7:0] CMD_DECRYPT       = 8'hA2;
    localparam logic [7:0] STATUS_ACK_VAL    = 8'h00;
    localparam logic [7:0] STATUS_AUTH_VAL   = 8'hE1;
    localparam logic [7:0] STATUS_REPLAY_VAL = 8'hE2;

    // FSM States
    typedef enum logic [3:0] {
        ST_IDLE            = 4'd0,
        ST_RECV_FRAME      = 4'd1,
        ST_CHECK_REPLAY    = 4'd2,
        ST_CTR_ENC_START   = 4'd3,
        ST_CTR_ENC_WAIT    = 4'd4,
        ST_MAC1_START      = 4'd5,
        ST_MAC1_WAIT       = 4'd6,
        ST_MAC2_START      = 4'd7,
        ST_MAC2_WAIT       = 4'd8,
        ST_CTR_DEC_START   = 4'd9,
        ST_CTR_DEC_WAIT    = 4'd10,
        ST_TX_INIT         = 4'd11,
        ST_TX_BYTE_START   = 4'd12,
        ST_TX_BYTE_WAIT    = 4'd13
    } fsm_state_t;

    fsm_state_t state;

    // UART RX Interface Signals
    logic [7:0] rx_byte;
    logic       rx_valid;

    // UART TX Interface Signals
    logic [7:0] tx_byte;
    logic       tx_start;
    logic       tx_busy;
    logic       tx_done;

    // PRESENT-80 Cipher Engine Signals
    logic        cipher_start;
    logic [63:0] cipher_pt;
    logic [79:0] cipher_key;
    logic [63:0] cipher_ct;
    logic        cipher_done;
    logic        cipher_busy;

    // Frame Buffers and Internal Registers
    logic [7:0]  rx_buffer [0:16];
    logic [4:0]  rx_byte_cnt;

    logic [7:0]  tx_buffer [0:12];
    logic [3:0]  tx_byte_cnt;

    logic [31:0] last_nonce_reg;

    // Decoded Input Fields
    logic [7:0]  header_reg;
    logic [31:0] nonce_reg;
    logic [63:0] payload_reg;
    logic [31:0] tag_in_reg;

    // Working Registers for Crypto Pipeline
    logic [63:0] keystream_reg;
    logic [63:0] ciphertext_reg;
    logic [63:0] mac_s1_reg;
    logic [31:0] computed_tag_reg;
    logic [63:0] resp_data_reg;
    logic [31:0] resp_tag_reg;
    logic [7:0]  resp_status_reg;

    // Module Instantiations
    uart_rx #(
        .CLK_FREQ(CLK_FREQ),
        .BAUD_RATE(BAUD_RATE)
    ) u_rx (
        .clk(clk),
        .rst_n(rst_n),
        .rx(rx),
        .data_out(rx_byte),
        .valid(rx_valid)
    );

    uart_tx #(
        .CLK_FREQ(CLK_FREQ),
        .BAUD_RATE(BAUD_RATE)
    ) u_tx (
        .clk(clk),
        .rst_n(rst_n),
        .start(tx_start),
        .data_in(tx_byte),
        .tx(tx),
        .busy(tx_busy),
        .done(tx_done)
    );

    present80_cipher u_present (
        .clk(clk),
        .rst_n(rst_n),
        .start(cipher_start),
        .plaintext(cipher_pt),
        .key(cipher_key),
        .ciphertext(cipher_ct),
        .done(cipher_done),
        .busy(cipher_busy)
    );

    assign cipher_key = KEY;

    // Main Control FSM
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state              <= ST_IDLE;
            rx_byte_cnt        <= 5'd0;
            tx_byte_cnt        <= 4'd0;
            tx_start           <= 1'b0;
            tx_byte            <= 8'd0;
            cipher_start       <= 1'b0;
            cipher_pt          <= 64'd0;
            last_nonce_reg     <= 32'd0;
            status_ack         <= 1'b0;
            status_err_auth    <= 1'b0;
            status_err_replay  <= 1'b0;
            header_reg         <= 8'd0;
            nonce_reg          <= 32'd0;
            payload_reg        <= 64'd0;
            tag_in_reg         <= 32'd0;
            keystream_reg      <= 64'd0;
            ciphertext_reg     <= 64'd0;
            mac_s1_reg         <= 64'd0;
            computed_tag_reg   <= 32'd0;
            resp_data_reg      <= 64'd0;
            resp_tag_reg       <= 32'd0;
            resp_status_reg    <= 8'd0;
        end else begin
            tx_start     <= 1'b0;
            cipher_start <= 1'b0;

            case (state)
                ST_IDLE: begin
                    rx_byte_cnt <= 5'd0;
                    if (rx_valid) begin
                        rx_buffer[0] <= rx_byte;
                        rx_byte_cnt  <= 5'd1;
                        state        <= ST_RECV_FRAME;
                    end
                end

                ST_RECV_FRAME: begin
                    if (rx_valid) begin
                        rx_buffer[rx_byte_cnt] <= rx_byte;
                        if (rx_byte_cnt == 5'd16) begin
                            // 17 bytes fully received, unpack frame
                            header_reg  <= rx_buffer[0];
                            nonce_reg   <= {rx_buffer[1], rx_buffer[2], rx_buffer[3], rx_buffer[4]};
                            payload_reg <= {rx_buffer[5],  rx_buffer[6],  rx_buffer[7],  rx_buffer[8],
                                            rx_buffer[9],  rx_buffer[10], rx_buffer[11], rx_buffer[12]};
                            tag_in_reg  <= {rx_buffer[13], rx_buffer[14], rx_buffer[15], rx_byte};
                            state       <= ST_CHECK_REPLAY;
                        end else begin
                            rx_byte_cnt <= rx_byte_cnt + 5'd1;
                        end
                    end
                end

                ST_CHECK_REPLAY: begin
                    // Replay protection: Nonce must be strictly greater than last_nonce_reg
                    if (nonce_reg <= last_nonce_reg) begin
                        resp_status_reg   <= STATUS_REPLAY_VAL;
                        status_ack        <= 1'b0;
                        status_err_auth   <= 1'b0;
                        status_err_replay <= 1'b1;
                        resp_data_reg     <= 64'd0;
                        resp_tag_reg      <= 32'd0;
                        state             <= ST_TX_INIT;
                    end else if (header_reg == CMD_ENCRYPT) begin
                        // Proceed to Encrypt: Step 1 is CTR Keystream generation
                        cipher_pt    <= {nonce_reg, 32'h00000001};
                        cipher_start <= 1'b1;
                        state        <= ST_CTR_ENC_WAIT;
                    end else if (header_reg == CMD_DECRYPT) begin
                        // Proceed to Decrypt: Step 1 is CBC-MAC Step 1 calculation
                        cipher_pt    <= {header_reg, nonce_reg, 24'd0};
                        cipher_start <= 1'b1;
                        state        <= ST_MAC1_WAIT;
                    end else begin
                        // Unknown command header
                        resp_status_reg   <= STATUS_AUTH_VAL;
                        status_ack        <= 1'b0;
                        status_err_auth   <= 1'b1;
                        status_err_replay <= 1'b0;
                        resp_data_reg     <= 64'd0;
                        resp_tag_reg      <= 32'd0;
                        state             <= ST_TX_INIT;
                    end
                end

                // -------------------------------------------------------------
                // ENCRYPTION PATH
                // -------------------------------------------------------------
                ST_CTR_ENC_WAIT: begin
                    if (cipher_done) begin
                        keystream_reg  <= cipher_ct;
                        ciphertext_reg <= payload_reg ^ cipher_ct;
                        resp_data_reg  <= payload_reg ^ cipher_ct;
                        // Trigger CBC-MAC Block 1
                        cipher_pt    <= {header_reg, nonce_reg, 24'd0};
                        cipher_start <= 1'b1;
                        state        <= ST_MAC1_WAIT;
                    end
                end

                ST_MAC1_WAIT: begin
                    if (cipher_done) begin
                        mac_s1_reg <= cipher_ct;
                        // For Encrypt: XOR with ciphertext_reg
                        // For Decrypt: XOR with payload_reg (which holds the received ciphertext)
                        if (header_reg == CMD_ENCRYPT) begin
                            cipher_pt <= cipher_ct ^ ciphertext_reg;
                        end else begin
                            cipher_pt <= cipher_ct ^ payload_reg;
                        end
                        cipher_start <= 1'b1;
                        state        <= ST_MAC2_WAIT;
                    end
                end

                ST_MAC2_WAIT: begin
                    if (cipher_done) begin
                        computed_tag_reg <= cipher_ct[63:32];
                        if (header_reg == CMD_ENCRYPT) begin
                            // Encryption Success
                            resp_status_reg   <= STATUS_ACK_VAL;
                            status_ack        <= 1'b1;
                            status_err_auth   <= 1'b0;
                            status_err_replay <= 1'b0;
                            resp_tag_reg      <= cipher_ct[63:32];
                            last_nonce_reg    <= nonce_reg; // Advance replay counter
                            state             <= ST_TX_INIT;
                        end else begin
                            // Decrypt: Verify received MAC Tag
                            if (tag_in_reg == cipher_ct[63:32]) begin
                                // Authentication Verified!
                                resp_status_reg   <= STATUS_ACK_VAL;
                                status_ack        <= 1'b1;
                                status_err_auth   <= 1'b0;
                                status_err_replay <= 1'b0;
                                resp_tag_reg      <= cipher_ct[63:32];
                                last_nonce_reg    <= nonce_reg; // Advance replay counter
                                // Now recover plaintext via CTR decryption
                                cipher_pt    <= {nonce_reg, 32'h00000001};
                                cipher_start <= 1'b1;
                                state        <= ST_CTR_DEC_WAIT;
                            end else begin
                                // Authentication Failed (Tampering detected!)
                                resp_status_reg   <= STATUS_AUTH_VAL;
                                status_ack        <= 1'b0;
                                status_err_auth   <= 1'b1;
                                status_err_replay <= 1'b0;
                                resp_data_reg     <= 64'd0;
                                resp_tag_reg      <= 32'd0;
                                state             <= ST_TX_INIT;
                            end
                        end
                    end
                end

                ST_CTR_DEC_WAIT: begin
                    if (cipher_done) begin
                        // Decrypted plaintext: payload ^ keystream
                        resp_data_reg <= payload_reg ^ cipher_ct;
                        state         <= ST_TX_INIT;
                    end
                end

                // -------------------------------------------------------------
                // RESPONSE TRANSMISSION PATH (13 Bytes)
                // -------------------------------------------------------------
                ST_TX_INIT: begin
                    // Load 13-byte response frame into tx_buffer
                    tx_buffer[0]  <= resp_status_reg;
                    tx_buffer[1]  <= resp_data_reg[63:56];
                    tx_buffer[2]  <= resp_data_reg[55:48];
                    tx_buffer[3]  <= resp_data_reg[47:40];
                    tx_buffer[4]  <= resp_data_reg[39:32];
                    tx_buffer[5]  <= resp_data_reg[31:24];
                    tx_buffer[6]  <= resp_data_reg[23:16];
                    tx_buffer[7]  <= resp_data_reg[15:8];
                    tx_buffer[8]  <= resp_data_reg[7:0];
                    tx_buffer[9]  <= resp_tag_reg[31:24];
                    tx_buffer[10] <= resp_tag_reg[23:16];
                    tx_buffer[11] <= resp_tag_reg[15:8];
                    tx_buffer[12] <= resp_tag_reg[7:0];
                    tx_byte_cnt   <= 4'd0;
                    state         <= ST_TX_BYTE_START;
                end

                ST_TX_BYTE_START: begin
                    if (!tx_busy) begin
                        tx_byte  <= tx_buffer[tx_byte_cnt];
                        tx_start <= 1'b1;
                        state    <= ST_TX_BYTE_WAIT;
                    end
                end

                ST_TX_BYTE_WAIT: begin
                    if (tx_done) begin
                        if (tx_byte_cnt == 4'd12) begin
                            // All 13 bytes sent!
                            state <= ST_IDLE;
                        end else begin
                            tx_byte_cnt <= tx_byte_cnt + 4'd1;
                            state       <= ST_TX_BYTE_START;
                        end
                    end
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

endmodule
