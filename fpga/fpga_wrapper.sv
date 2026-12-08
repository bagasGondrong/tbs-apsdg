// =============================================================================
// Module: fpga_wrapper
// Description: Synthesizable FPGA Top-Level Wrapper for secure_uart_top
//   - Direct single-clock-domain integration with parameterizable BOARD_CLK_HZ
//     (50 MHz default for Terasic DE10-Lite; 100 MHz for Basys 3 / Arty A7).
//     secure_uart_top computes CLKS_PER_BIT = CLK_HZ / BAUD (434 @ 50 MHz,
//     868 @ 100 MHz -> 115,207.4 bps, +0.006% baud error).
//   - 2-FF Metastability Synchronizer + ~10 ms Reset Button Debouncer with
//     configurable polarity RST_ACTIVE_LOW (1 = active-low, 0 = active-high)
//     and natural power-on reset until button is stably idle.
//   - 400 ms LED Status Pulse Stretchers (ACK, ERR_AUTH, ERR_REPLAY) triggered
//     on status rising edges so every processed packet produces a human-visible
//     flash on physical board LEDs.
//   - ~1 Hz System Heartbeat LED (led_alive_o) confirming active clock & bitstream.
// Course: Aplikasi Sistem Digital (ACK3DAB3) - Deliverable W12
// Author: Aldi (Verification & FPGA Integration Lead)
// =============================================================================

module fpga_wrapper #(
    parameter int          BOARD_CLK_HZ   = 50_000_000,
    parameter int          BAUD           = 115_200,
    parameter int          RST_ACTIVE_LOW = 1,   // 1: DE10-Lite KEY0 (active-low), 0: Basys3/ArtyA7 (active-high)
    parameter int          DEBOUNCE_MS    = 10,  // ~10 ms push-button debounce window
    parameter int          STRETCH_MS     = 400, // 400 ms LED status pulse stretch (250-500 ms)
    parameter logic [79:0] KEY            = 80'h0123_4567_89AB_CDEF_0123
) (
    input  logic clk_i,
    input  logic btn_rst_i,
    input  logic uart_rx_i,
    output logic uart_tx_o,
    output logic led_ack_o,
    output logic led_err_auth_o,
    output logic led_err_replay_o,
    output logic led_alive_o
);

    // -------------------------------------------------------------------------
    // Timing Constants (computed via /1000 first to avoid 32-bit int overflow)
    // -------------------------------------------------------------------------
    localparam int CLKS_PER_MS       = (BOARD_CLK_HZ >= 1000) ? (BOARD_CLK_HZ / 1000) : 1;
    localparam int DEBOUNCE_CLKS_INT = (CLKS_PER_MS * DEBOUNCE_MS > 0) ? (CLKS_PER_MS * DEBOUNCE_MS) : 1;
    localparam int STRETCH_CLKS_INT  = (CLKS_PER_MS * STRETCH_MS  > 0) ? (CLKS_PER_MS * STRETCH_MS)  : 1;
    localparam int HALF_SEC_CLKS_INT = (BOARD_CLK_HZ / 2 > 0)          ? (BOARD_CLK_HZ / 2)          : 1;

    localparam logic [31:0] DEBOUNCE_CLKS = 32'(DEBOUNCE_CLKS_INT);
    localparam logic [31:0] STRETCH_CLKS  = 32'(STRETCH_CLKS_INT);
    localparam logic [31:0] HALF_SEC_CLKS = 32'(HALF_SEC_CLKS_INT);

    // -------------------------------------------------------------------------
    // 1. Reset Polarity Normalization, 2-FF Synchronizer, & ~10 ms Debouncer
    //    Flip-flops naturally power up to 0 on Xilinx 7-Series & Intel MAX 10,
    //    holding rst_n = 0 for DEBOUNCE_MS after configuration (Power-On Reset).
    // -------------------------------------------------------------------------
    logic btn_not_pressed;
    assign btn_not_pressed = (RST_ACTIVE_LOW != 0) ? btn_rst_i : ~btn_rst_i;

    // FPGA bitstream power-up initialization (Xilinx GSR / Intel MAX 10 power-up = 0)
    /* verilator lint_off PROCASSINIT */
    logic        sync_n_ff1 = 1'b0;
    logic        sync_n_ff2 = 1'b0;
    logic        db_state_q = 1'b0;
    logic        rst_n_q    = 1'b0;
    logic [31:0] db_cnt     = 32'd0;
    /* verilator lint_on PROCASSINIT */

    always_ff @(posedge clk_i) begin
        sync_n_ff1 <= btn_not_pressed;
        sync_n_ff2 <= sync_n_ff1;

        if (sync_n_ff2 != db_state_q) begin
            if (db_cnt == DEBOUNCE_CLKS - 32'd1) begin
                db_state_q <= sync_n_ff2;
                db_cnt     <= 32'd0;
            end else begin
                db_cnt <= db_cnt + 32'd1;
            end
        end else begin
            db_cnt <= 32'd0;
        end

        // Dedicated glitch-free reset output register (solely drives async rst_n)
        rst_n_q <= db_state_q;
    end

    logic rst_n;
    assign rst_n = rst_n_q;

    // -------------------------------------------------------------------------
    // 2. Secure UART Core Instantiation (exact match to src/secure_uart_top.sv)
    // -------------------------------------------------------------------------
    logic core_led_ack;
    logic core_led_err_auth;
    logic core_led_err_replay;
    logic core_led_err_hdr;
    logic core_busy;

    secure_uart_top #(
        .CLK_HZ (BOARD_CLK_HZ),
        .BAUD   (BAUD),
        .KEY    (KEY)
    ) u_secure_uart_top (
        .clk            (clk_i),
        .rst_n          (rst_n),
        .uart_rx_i      (uart_rx_i),
        .uart_tx_o      (uart_tx_o),
        .led_ack        (core_led_ack),
        .led_err_auth   (core_led_err_auth),
        .led_err_replay (core_led_err_replay),
        .led_err_hdr    (core_led_err_hdr),
        .busy_o         (core_busy)
    );

    // Explicitly acknowledge unpinned auxiliary core indicators for clean lint
    logic unused_aux;
    assign unused_aux = &{1'b0, core_led_err_hdr, core_busy};

    // -------------------------------------------------------------------------
    // 3. LED Status Pulse Stretchers (400 ms human-visible flash per packet)
    // -------------------------------------------------------------------------
    logic        ack_d,  auth_d,  rep_d;
    logic        ack_re, auth_re, rep_re;
    logic [31:0] ack_cnt;
    logic [31:0] auth_cnt;
    logic [31:0] rep_cnt;

    assign ack_re  = core_led_ack        & ~ack_d;
    assign auth_re = core_led_err_auth   & ~auth_d;
    assign rep_re  = core_led_err_replay & ~rep_d;

    always_ff @(posedge clk_i or negedge rst_n) begin
        if (!rst_n) begin
            ack_d    <= 1'b0;
            auth_d   <= 1'b0;
            rep_d    <= 1'b0;
            ack_cnt  <= 32'd0;
            auth_cnt <= 32'd0;
            rep_cnt  <= 32'd0;
        end else begin
            ack_d  <= core_led_ack;
            auth_d <= core_led_err_auth;
            rep_d  <= core_led_err_replay;

            if (ack_re)                 ack_cnt <= STRETCH_CLKS;
            else if (ack_cnt != 32'd0)  ack_cnt <= ack_cnt - 32'd1;

            if (auth_re)                auth_cnt <= STRETCH_CLKS;
            else if (auth_cnt != 32'd0) auth_cnt <= auth_cnt - 32'd1;

            if (rep_re)                 rep_cnt <= STRETCH_CLKS;
            else if (rep_cnt != 32'd0)  rep_cnt <= rep_cnt - 32'd1;
        end
    end

    assign led_ack_o        = (ack_cnt  != 32'd0);
    assign led_err_auth_o   = (auth_cnt != 32'd0);
    assign led_err_replay_o = (rep_cnt  != 32'd0);

    // -------------------------------------------------------------------------
    // 4. ~1 Hz Heartbeat Generator (0.5 s ON / 0.5 s OFF)
    // -------------------------------------------------------------------------
    logic [31:0] hb_cnt;
    logic        alive_q;

    always_ff @(posedge clk_i or negedge rst_n) begin
        if (!rst_n) begin
            hb_cnt  <= 32'd0;
            alive_q <= 1'b0;
        end else begin
            if (hb_cnt == HALF_SEC_CLKS - 32'd1) begin
                hb_cnt  <= 32'd0;
                alive_q <= ~alive_q;
            end else begin
                hb_cnt <= hb_cnt + 32'd1;
            end
        end
    end

    assign led_alive_o = alive_q;

endmodule
