// secure_uart_top.sv -- UART with PRESENT-80 encryption (CTR + CBC-MAC), portable core.
//
// Frame, 17 bytes MSB first:  HDR(1) | NONCE(4) | PAYLOAD(8) | TAG(4)
//   A1 (Encrypt+MAC)    in : A1|nonce|plaintext|xxxx   out: A2|nonce|ciphertext|tag
//   A2 (Decrypt+Verify) in : A2|nonce|ciphertext|tag   out: C1|nonce|plaintext|0   (ACK)
//                                                           E1 (bad tag) / E2 (replay) / body = 0
//   any other header                                    out: E3 (bad header), body = 0
// One PRESENT-80 engine is time-shared: CTR keystream (1 call) + CBC-MAC (2 calls).
//   CTR block   = {nonce, 32'h1}          MAC block1 = {8'hA2, nonce, 24'h0}
//   MAC block2  = E(block1) ^ ciphertext  tag        = top 32 bits of E(block2)
// Replay protection (A2 only): accept iff nonce > last accepted nonce (reset = 0).
// Half-duplex: bytes received while a response is being sent are ignored.
module secure_uart_top #(
    parameter int          CLK_HZ = 50_000_000,
    parameter int          BAUD   = 115_200,
    parameter logic [79:0] KEY    = 80'h0123_4567_89AB_CDEF_0123   // demo key
) (
    input  logic clk,
    input  logic rst_n,            // async, active low
    input  logic uart_rx_i,
    output logic uart_tx_o,
    output logic led_ack,          // last A2 frame accepted
    output logic led_err_auth,     // last A2 frame failed MAC check
    output logic led_err_replay,   // last A2 frame had a stale nonce
    output logic led_err_hdr,      // last frame had an unknown header
    output logic busy_o            // processing / transmitting a frame
);

    localparam int CLKS_PER_BIT = CLK_HZ / BAUD;
    localparam int TIMEOUT_CLKS = CLKS_PER_BIT * 20;   // inter-byte timeout (~2 byte times)

    localparam logic [7:0] HDR_ENC        = 8'hA1;
    localparam logic [7:0] HDR_DEC        = 8'hA2;
    localparam logic [7:0] MAC_HDR        = 8'hA2;
    localparam logic [7:0] RSP_ACK        = 8'hC1;
    localparam logic [7:0] RSP_ERR_AUTH   = 8'hE1;
    localparam logic [7:0] RSP_ERR_REPLAY = 8'hE2;
    localparam logic [7:0] RSP_ERR_HDR    = 8'hE3;

    typedef enum logic [2:0] {
        S_RX     = 3'd0,   // collect 17 bytes
        S_DECODE = 3'd1,   // check header, load payload
        S_KS     = 3'd2,   // CTR keystream call
        S_MAC1   = 3'd3,   // CBC-MAC block 1
        S_MAC2   = 3'd4,   // CBC-MAC block 2
        S_CHECK  = 3'd5,   // build reply (enc) / verify tag + nonce (dec)
        S_TX     = 3'd6    // send 17-byte reply
    } state_t;
    state_t state;

    // ---- UART blocks ----
    logic [7:0] rx_data;
    logic       rx_valid;
    logic       tx_start, tx_busy;
    logic [7:0] tx_byte;

    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_rx (
        .clk(clk), .rst_n(rst_n), .rx_i(uart_rx_i), .data_o(rx_data), .valid_o(rx_valid));
    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_tx (
        .clk(clk), .rst_n(rst_n), .start_i(tx_start), .data_i(tx_byte),
        .tx_o(uart_tx_o), .busy_o(tx_busy));

    // ---- cipher engine ----
    logic        eng_start, eng_done, eng_busy;
    logic [63:0] eng_in, eng_out;
    logic        issued;                 // engine call issued, waiting for done

    present80_engine u_eng (
        .clk(clk), .rst_n(rst_n), .start(eng_start), .block_in(eng_in), .key_in(KEY),
        .busy(eng_busy), .done(eng_done), .block_out(eng_out));

    // ---- datapath registers ----
    logic [135:0] rx_frame;              // HDR | NONCE | PAYLOAD | TAG
    logic [4:0]   rx_cnt;
    logic [23:0]  idle_cnt;
    logic [63:0]  pl;                    // payload (plaintext or ciphertext)
    logic [63:0]  mac_acc;               // CBC-MAC chaining value
    logic         mode_enc;
    logic [31:0]  last_nonce;
    logic [135:0] tx_reg;                // reply, shifted out MSB first
    logic [4:0]   tx_cnt;

    logic [31:0]  nonce;
    logic [31:0]  tag_rx;
    assign nonce  = rx_frame[127:96];
    assign tag_rx = rx_frame[31:0];

    assign busy_o = (state != S_RX);

    // ---- combinational: engine request ----
    always_comb begin
        eng_in = '0;
        case (state)
            S_KS:    eng_in = {nonce, 32'h0000_0001};
            S_MAC1:  eng_in = {MAC_HDR, nonce, 24'h0};
            S_MAC2:  eng_in = mac_acc ^ pl;
            default: eng_in = '0;
        endcase
        eng_start = ((state == S_KS) || (state == S_MAC1) || (state == S_MAC2)) && !issued && !eng_busy;
    end

    // ---- sequential: FSM + datapath ----
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state          <= S_RX;
            issued         <= 1'b0;
            rx_frame       <= '0;
            rx_cnt         <= '0;
            idle_cnt       <= '0;
            pl             <= '0;
            mac_acc        <= '0;
            mode_enc       <= 1'b0;
            last_nonce     <= '0;
            tx_reg         <= '0;
            tx_cnt         <= '0;
            tx_start       <= 1'b0;
            tx_byte        <= '0;
            led_ack        <= 1'b0;
            led_err_auth   <= 1'b0;
            led_err_replay <= 1'b0;
            led_err_hdr    <= 1'b0;
        end else begin
            tx_start <= 1'b0;
            case (state)
                S_RX: begin
                    if (rx_valid) begin
                        rx_frame <= {rx_frame[127:0], rx_data};
                        idle_cnt <= '0;
                        if (rx_cnt == 5'd16) begin
                            rx_cnt <= '0;
                            state  <= S_DECODE;
                        end else rx_cnt <= rx_cnt + 5'd1;
                    end else if (rx_cnt != 5'd0) begin           // drop a stalled partial frame
                        if (idle_cnt == 24'(TIMEOUT_CLKS)) begin
                            rx_cnt   <= '0;
                            idle_cnt <= '0;
                        end else idle_cnt <= idle_cnt + 24'd1;
                    end
                end

                S_DECODE: begin
                    led_ack        <= 1'b0;
                    led_err_auth   <= 1'b0;
                    led_err_replay <= 1'b0;
                    led_err_hdr    <= 1'b0;
                    pl             <= rx_frame[95:32];
                    case (rx_frame[135:128])
                        HDR_ENC: begin mode_enc <= 1'b1; state <= S_KS;   end
                        HDR_DEC: begin mode_enc <= 1'b0; state <= S_MAC1; end
                        default: begin
                            tx_reg      <= {RSP_ERR_HDR, 128'h0};
                            led_err_hdr <= 1'b1;
                            tx_cnt      <= '0;
                            state       <= S_TX;
                        end
                    endcase
                end

                S_KS: begin
                    if (!issued) issued <= 1'b1;
                    else if (eng_done) begin
                        issued <= 1'b0;
                        if (mode_enc) begin                       // plaintext -> ciphertext
                            pl    <= pl ^ eng_out;
                            state <= S_MAC1;
                        end else begin                            // verified: ciphertext -> plaintext
                            tx_reg     <= {RSP_ACK, nonce, pl ^ eng_out, 32'h0};
                            last_nonce <= nonce;
                            led_ack    <= 1'b1;
                            tx_cnt     <= '0;
                            state      <= S_TX;
                        end
                    end
                end

                S_MAC1: begin
                    if (!issued) issued <= 1'b1;
                    else if (eng_done) begin
                        issued  <= 1'b0;
                        mac_acc <= eng_out;
                        state   <= S_MAC2;
                    end
                end

                S_MAC2: begin
                    if (!issued) issued <= 1'b1;
                    else if (eng_done) begin
                        issued  <= 1'b0;
                        mac_acc <= eng_out;
                        state   <= S_CHECK;
                    end
                end

                S_CHECK: begin
                    if (mode_enc) begin
                        tx_reg <= {HDR_DEC, nonce, pl, mac_acc[63:32]};
                        tx_cnt <= '0;
                        state  <= S_TX;
                    end else if (mac_acc[63:32] != tag_rx) begin
                        tx_reg       <= {RSP_ERR_AUTH, 128'h0};
                        led_err_auth <= 1'b1;
                        tx_cnt       <= '0;
                        state        <= S_TX;
                    end else if (nonce <= last_nonce) begin
                        tx_reg         <= {RSP_ERR_REPLAY, 128'h0};
                        led_err_replay <= 1'b1;
                        tx_cnt         <= '0;
                        state          <= S_TX;
                    end else begin
                        state <= S_KS;                            // tag + nonce OK -> decrypt
                    end
                end

                S_TX: begin
                    if (!tx_busy && !tx_start) begin
                        if (tx_cnt == 5'd17) begin
                            tx_cnt <= '0;
                            state  <= S_RX;
                        end else begin
                            tx_start <= 1'b1;
                            tx_byte  <= tx_reg[135:128];
                            tx_reg   <= {tx_reg[127:0], 8'h00};
                            tx_cnt   <= tx_cnt + 5'd1;
                        end
                    end
                end

                default: state <= S_RX;
            endcase
        end
    end

endmodule
