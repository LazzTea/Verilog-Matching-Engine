module uart_tx #(
    parameter integer CLK_FREQ = 100_000_000,
    parameter integer BAUD_RATE = 115_200
) (
    input wire clk,
    input wire rst,
    input wire [7:0] data,
    input wire data_valid,
    output wire data_ready,
    output reg tx_serial
);
    localparam integer CLKS_PER_BIT =
        (CLK_FREQ + BAUD_RATE / 2) / BAUD_RATE;
    localparam integer COUNTER_WIDTH =
        (CLKS_PER_BIT > 1) ? $clog2(CLKS_PER_BIT) : 1;

    localparam [1:0] STATE_IDLE  = 2'd0,
                     STATE_START = 2'd1,
                     STATE_DATA  = 2'd2,
                     STATE_STOP  = 2'd3;

    reg [1:0] state;
    reg [COUNTER_WIDTH-1:0] clock_count;
    reg [2:0] bit_index;
    reg [7:0] data_reg;

    assign data_ready = state == STATE_IDLE;

    always @(posedge clk) begin
        if (rst) begin
            state <= STATE_IDLE;
            clock_count <= 0;
            bit_index <= 0;
            data_reg <= 8'd0;
            tx_serial <= 1'b1;
        end else begin
            case (state)
                STATE_IDLE: begin
                    tx_serial <= 1'b1;
                    clock_count <= 0;
                    bit_index <= 0;
                    if (data_valid) begin
                        data_reg <= data;
                        tx_serial <= 1'b0;
                        state <= STATE_START;
                    end
                end

                STATE_START: begin
                    if (clock_count == CLKS_PER_BIT - 1) begin
                        clock_count <= 0;
                        tx_serial <= data_reg[0];
                        state <= STATE_DATA;
                    end else begin
                        clock_count <= clock_count + 1'b1;
                    end
                end

                STATE_DATA: begin
                    if (clock_count == CLKS_PER_BIT - 1) begin
                        clock_count <= 0;
                        if (bit_index == 3'd7) begin
                            tx_serial <= 1'b1;
                            state <= STATE_STOP;
                        end else begin
                            bit_index <= bit_index + 1'b1;
                            tx_serial <= data_reg[bit_index + 1'b1];
                        end
                    end else begin
                        clock_count <= clock_count + 1'b1;
                    end
                end

                STATE_STOP: begin
                    if (clock_count == CLKS_PER_BIT - 1) begin
                        clock_count <= 0;
                        state <= STATE_IDLE;
                    end else begin
                        clock_count <= clock_count + 1'b1;
                    end
                end

                default: begin
                    state <= STATE_IDLE;
                    clock_count <= 0;
                    bit_index <= 0;
                    tx_serial <= 1'b1;
                end
            endcase
        end
    end
endmodule
