// uart_rx.sv -- UART receiver, 8N1, LSB first, samples at mid-bit.
// valid_o is a 1-cycle pulse when data_o holds a good byte (stop bit = 1).
module uart_rx #(
    parameter int CLKS_PER_BIT = 434          // CLK_HZ / BAUD
) (
    input  logic       clk,
    input  logic       rst_n,
    input  logic       rx_i,
    output logic [7:0] data_o,
    output logic       valid_o
);

    typedef enum logic [1:0] {R_IDLE, R_START, R_DATA, R_STOP} r_state_t;
    r_state_t r_state;

    logic        rx_meta, rx_s;               // 2-FF synchronizer
    logic [15:0] clk_cnt;
    logic [2:0]  bit_idx;
    logic [7:0]  shift;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_meta <= 1'b1;
            rx_s    <= 1'b1;
        end else begin
            rx_meta <= rx_i;
            rx_s    <= rx_meta;
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            r_state <= R_IDLE;
            clk_cnt <= '0;
            bit_idx <= '0;
            shift   <= '0;
            data_o  <= '0;
            valid_o <= 1'b0;
        end else begin
            valid_o <= 1'b0;
            case (r_state)
                R_IDLE: begin
                    clk_cnt <= '0;
                    bit_idx <= '0;
                    if (!rx_s) r_state <= R_START;
                end
                R_START: begin                                  // verify start bit at its middle
                    if (clk_cnt == 16'(CLKS_PER_BIT / 2 - 1)) begin
                        clk_cnt <= '0;
                        r_state <= rx_s ? R_IDLE : R_DATA;
                    end else clk_cnt <= clk_cnt + 16'd1;
                end
                R_DATA: begin
                    if (clk_cnt == 16'(CLKS_PER_BIT - 1)) begin
                        clk_cnt <= '0;
                        shift   <= {rx_s, shift[7:1]};
                        if (bit_idx == 3'd7) r_state <= R_STOP;
                        bit_idx <= bit_idx + 3'd1;
                    end else clk_cnt <= clk_cnt + 16'd1;
                end
                R_STOP: begin                                   // mid stop bit
                    if (clk_cnt == 16'(CLKS_PER_BIT - 1)) begin
                        clk_cnt <= '0;
                        r_state <= R_IDLE;
                        if (rx_s) begin
                            data_o  <= shift;
                            valid_o <= 1'b1;
                        end
                    end else clk_cnt <= clk_cnt + 16'd1;
                end
                default: r_state <= R_IDLE;
            endcase
        end
    end

endmodule
