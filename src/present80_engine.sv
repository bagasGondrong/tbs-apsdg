// present80_engine.sv -- PRESENT-80 block cipher, iterative (1 round per clock).
// 64-bit block, 80-bit key, 31 rounds + final key XOR. Portable: no vendor primitives.
// Latency: start -> done = 33 clocks. start is ignored while busy.
module present80_engine (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        start,       // 1-cycle pulse, block_in/key_in sampled here
    input  logic [63:0] block_in,
    input  logic [79:0] key_in,
    output logic        busy,
    output logic        done,        // 1-cycle pulse, block_out valid and held
    output logic [63:0] block_out
);

    typedef enum logic [1:0] {E_IDLE, E_ROUND, E_FINAL} e_state_t;
    e_state_t e_state;

    logic [63:0] state_q;            // cipher state
    logic [79:0] key_q;              // key register (top 64 bits = round key)
    logic [4:0]  rnd_q;              // round counter 1..31

    function automatic logic [3:0] sbox(input logic [3:0] x);
        case (x)
            4'h0: sbox = 4'hC;  4'h1: sbox = 4'h5;  4'h2: sbox = 4'h6;  4'h3: sbox = 4'hB;
            4'h4: sbox = 4'h9;  4'h5: sbox = 4'h0;  4'h6: sbox = 4'hA;  4'h7: sbox = 4'hD;
            4'h8: sbox = 4'h3;  4'h9: sbox = 4'hE;  4'hA: sbox = 4'hF;  4'hB: sbox = 4'h8;
            4'hC: sbox = 4'h4;  4'hD: sbox = 4'h7;  4'hE: sbox = 4'h1;  default: sbox = 4'h2;
        endcase
    endfunction

    // ---- datapath (combinational) ----
    logic [63:0] add_out, sbox_out, perm_out;
    logic [79:0] key_rot, key_next;

    always_comb begin
        add_out = state_q ^ key_q[79:16];                       // addRoundKey
        for (int i = 0; i < 16; i++) begin
            sbox_out[4*i +: 4] = sbox(add_out[4*i +: 4]);       // sBoxLayer
        end
        perm_out = sbox_out;                                    // bit 63 stays in place
        for (int i = 0; i < 63; i++) begin
            perm_out[(i * 16) % 63] = sbox_out[i];              // pLayer: i -> 16*i mod 63
        end
        key_rot  = {key_q[18:0], key_q[79:19]};                 // rotate left 61
        key_next = key_rot;
        key_next[79:76] = sbox(key_rot[79:76]);                 // S-box on top nibble
        key_next[19:15] = key_rot[19:15] ^ rnd_q;               // XOR round counter
    end

    // ---- control (sequential) ----
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            e_state   <= E_IDLE;
            state_q   <= '0;
            key_q     <= '0;
            rnd_q     <= 5'd1;
            block_out <= '0;
            done      <= 1'b0;
        end else begin
            done <= 1'b0;
            case (e_state)
                E_IDLE: begin
                    if (start) begin
                        state_q <= block_in;
                        key_q   <= key_in;
                        rnd_q   <= 5'd1;
                        e_state <= E_ROUND;
                    end
                end
                E_ROUND: begin
                    state_q <= perm_out;
                    key_q   <= key_next;
                    rnd_q   <= rnd_q + 5'd1;
                    if (rnd_q == 5'd31) e_state <= E_FINAL;
                end
                E_FINAL: begin
                    block_out <= state_q ^ key_q[79:16];        // final addRoundKey (K32)
                    done      <= 1'b1;
                    e_state   <= E_IDLE;
                end
                default: e_state <= E_IDLE;
            endcase
        end
    end

    assign busy = (e_state != E_IDLE);

endmodule
