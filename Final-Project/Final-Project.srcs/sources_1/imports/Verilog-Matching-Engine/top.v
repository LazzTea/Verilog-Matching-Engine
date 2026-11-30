module top (
    input wire clk,
    input wire reset_button,
    input wire next_button,
    input wire uart_rxd,
    output wire uart_txd,
    output wire vga_hsync,
    output wire vga_vsync,
    output wire [3:0] vga_red,
    output wire [3:0] vga_green,
    output wire [3:0] vga_blue
);
    // Display and graph dimensions. The order book uses one 4-bit symbol ID
    // for each stock shown by the selector.
    localparam integer STOCK_COUNT = 16;
    localparam integer GRAPH_POINTS = 20;
    localparam integer PRELOAD_COUNT = 480;
    localparam integer DEPTH_ROWS = 20;
    localparam integer DEPTH_SIDE_ROWS = DEPTH_ROWS / 2;
`ifdef SYNTHESIS
    localparam BOOK_FILE = "../../tables/order_book.mem";
    localparam HEAD_FILE = "../../tables/head_table.mem";
`elsif XILINX_SIMULATOR
    localparam BOOK_FILE = "../../../../tables/order_book.mem";
    localparam HEAD_FILE = "../../../../tables/head_table.mem";
`else
    localparam BOOK_FILE = "tables/order_book.mem";
    localparam HEAD_FILE = "tables/head_table.mem";
`endif

    wire [7:0] uart_rx_data;
    wire uart_rx_data_valid;
    wire uart_rx_framing_error;
    wire parser_order_valid;
    wire [3:0] parser_order_symbol;
    wire parser_order_buy;
    wire [9:0] parser_order_price;
    wire [8:0] parser_order_qty;
    wire parser_command_error;
    wire order_in_ready;
    wire parser_order_ready = order_in_ready;
    wire uart_tx_data_ready;
    wire [7:0] uart_tx_data;
    wire uart_tx_data_valid;

    localparam integer UART_RESPONSE_QUEUE_DEPTH = 8;
    reg [1:0] uart_response_fifo [0:UART_RESPONSE_QUEUE_DEPTH-1];
    reg [2:0] uart_response_write_ptr;
    reg [2:0] uart_response_read_ptr;
    reg [3:0] uart_response_count;
    reg uart_response_active;
    reg [1:0] uart_response_code;
    reg [3:0] uart_response_char_index;

    wire order_accepted = parser_order_valid && parser_order_ready;
    wire uart_response_event = uart_rx_framing_error ||
                               parser_command_error || order_accepted;
    wire [1:0] uart_response_event_code = uart_rx_framing_error ? 2'd2 :
                                         parser_command_error ? 2'd1 : 2'd0;
    wire uart_response_pop = !uart_response_active &&
                             uart_response_count != 0;
    wire uart_response_push = uart_response_event &&
        ((uart_response_count < UART_RESPONSE_QUEUE_DEPTH) ||
         uart_response_pop);
    wire uart_response_tx_last =
        ((uart_response_code == 2'd0) &&
         (uart_response_char_index == 4'd3)) ||
        ((uart_response_code == 2'd1) &&
         (uart_response_char_index == 4'd4)) ||
        ((uart_response_code == 2'd2) &&
         (uart_response_char_index == 4'd9));

    function [7:0] uart_response_byte;
        input [1:0] code;
        input [3:0] char_index;
        begin
            case (code)
                2'd0: begin
                    case (char_index)
                        4'd0: uart_response_byte = "O";
                        4'd1: uart_response_byte = "K";
                        4'd2: uart_response_byte = 8'h0d;
                        default: uart_response_byte = 8'h0a;
                    endcase
                end
                2'd1: begin
                    case (char_index)
                        4'd0: uart_response_byte = "E";
                        4'd1: uart_response_byte = "R";
                        4'd2: uart_response_byte = "R";
                        4'd3: uart_response_byte = 8'h0d;
                        default: uart_response_byte = 8'h0a;
                    endcase
                end
                default: begin
                    case (char_index)
                        4'd0: uart_response_byte = "U";
                        4'd1: uart_response_byte = "A";
                        4'd2: uart_response_byte = "R";
                        4'd3: uart_response_byte = "T";
                        4'd4: uart_response_byte = " ";
                        4'd5: uart_response_byte = "E";
                        4'd6: uart_response_byte = "R";
                        4'd7: uart_response_byte = "R";
                        4'd8: uart_response_byte = 8'h0d;
                        default: uart_response_byte = 8'h0a;
                    endcase
                end
            endcase
        end
    endfunction

    assign uart_tx_data_valid = uart_response_active;
    assign uart_tx_data = uart_response_byte(uart_response_code,
                                             uart_response_char_index);

    uart_tx #(
        .CLK_FREQ(100_000_000),
        .BAUD_RATE(115_200)
    ) pc_uart_transmitter (
        .clk(clk),
        .rst(reset_button),
        .data(uart_tx_data),
        .data_valid(uart_tx_data_valid),
        .data_ready(uart_tx_data_ready),
        .tx_serial(uart_txd)
    );

    always @(posedge clk) begin
        if (reset_button) begin
            uart_response_write_ptr <= 3'd0;
            uart_response_read_ptr <= 3'd0;
            uart_response_count <= 4'd0;
            uart_response_active <= 1'b0;
            uart_response_code <= 2'd0;
            uart_response_char_index <= 4'd0;
        end else begin
            if (uart_response_push) begin
                uart_response_fifo[uart_response_write_ptr] <=
                    uart_response_event_code;
                uart_response_write_ptr <= uart_response_write_ptr + 1'b1;
            end

            if (uart_response_pop) begin
                uart_response_code <=
                    uart_response_fifo[uart_response_read_ptr];
                uart_response_read_ptr <= uart_response_read_ptr + 1'b1;
                uart_response_char_index <= 4'd0;
                uart_response_active <= 1'b1;
            end else if (uart_response_active &&
                         uart_tx_data_ready) begin
                if (uart_response_tx_last) begin
                    uart_response_active <= 1'b0;
                    uart_response_char_index <= 4'd0;
                end else begin
                    uart_response_char_index <=
                        uart_response_char_index + 1'b1;
                end
            end

            case ({uart_response_push, uart_response_pop})
                2'b10: uart_response_count <= uart_response_count + 1'b1;
                2'b01: uart_response_count <= uart_response_count - 1'b1;
                default: uart_response_count <= uart_response_count;
            endcase
        end
    end

    uart_rx #(
        .CLK_FREQ(100_000_000),
        .BAUD_RATE(115_200)
    ) pc_uart_receiver (
        .clk(clk),
        .rst(reset_button),
        .rx_serial(uart_rxd),
        .data(uart_rx_data),
        .data_valid(uart_rx_data_valid),
        .framing_error(uart_rx_framing_error)
    );

    // Controller phases for reading the selected stock's ask and bid sides.
    localparam [3:0] ST_IDLE       = 4'd0,
                     ST_ASK_START  = 4'd1,
                     ST_ASK_WAIT   = 4'd2,
                     ST_BID_START  = 4'd3,
                     ST_BID_WAIT   = 4'd4;

    // selected_stock follows button presses or accepted UART orders;
    // display_stock changes after the corresponding book rows are collected.
    reg [3:0] selected_stock;
    reg [3:0] display_stock;
    reg [3:0] active_stock;
    reg [3:0] controller_state;
    reg [1:0] row_index;
    reg [5:0] depth_row_index;
    reg [3:0] read_timer;
    reg display_refresh_pending;

    // Order-book write and read-port signals.
    wire next_stock_pressed;
    reg [GRAPH_POINTS * STOCK_COUNT * 10 - 1:0] graph_history;
    wire [31:0] ticker_symbol;

    wire order_in_valid = parser_order_valid;
    wire [3:0] order_symbol = parser_order_symbol;
    wire order_buy = parser_order_buy;
    wire [9:0] order_price = parser_order_price;
    wire [8:0] order_qty = parser_order_qty;

    localparam integer UART_FIFO_DEPTH = 64;
    reg [7:0] uart_byte_fifo [0:UART_FIFO_DEPTH-1];
    reg [5:0] uart_fifo_write_ptr;
    reg [5:0] uart_fifo_read_ptr;
    reg [6:0] uart_fifo_count;
    wire parser_can_accept_byte =
        !(parser_order_valid && !parser_order_ready);
    wire uart_fifo_pop =
        (uart_fifo_count != 0) && parser_can_accept_byte;
    wire uart_fifo_push = uart_rx_data_valid &&
        ((uart_fifo_count < UART_FIFO_DEPTH) || uart_fifo_pop);
    wire [7:0] parser_byte_data = uart_byte_fifo[uart_fifo_read_ptr];
    wire parser_byte_valid = uart_fifo_count != 0 && parser_can_accept_byte;

    always @(posedge clk) begin
        if (reset_button) begin
            uart_fifo_write_ptr <= 6'd0;
            uart_fifo_read_ptr <= 6'd0;
            uart_fifo_count <= 7'd0;
        end else begin
            if (uart_fifo_push) begin
                uart_byte_fifo[uart_fifo_write_ptr] <= uart_rx_data;
                uart_fifo_write_ptr <= uart_fifo_write_ptr + 1'b1;
            end
            if (uart_fifo_pop)
                uart_fifo_read_ptr <= uart_fifo_read_ptr + 1'b1;

            case ({uart_fifo_push, uart_fifo_pop})
                2'b10: uart_fifo_count <= uart_fifo_count + 1'b1;
                2'b01: uart_fifo_count <= uart_fifo_count - 1'b1;
                default: uart_fifo_count <= uart_fifo_count;
            endcase
        end
    end

    uart_command_parser command_parser (
        .clk(clk),
        .rst(reset_button),
        .byte_data(parser_byte_data),
        .byte_valid(parser_byte_valid),
        .order_valid(parser_order_valid),
        .order_ready(parser_order_ready),
        .order_symbol(parser_order_symbol),
        .order_buy(parser_order_buy),
        .order_price(parser_order_price),
        .order_qty(parser_order_qty),
        .command_error(parser_command_error)
    );

    // Port B reads one side of the selected stock. Each returned order is
    // packed as {next pointer, quantity, price, valid}.
    reg [3:0] request_symbol;
    reg request_buy;
    reg [11:0] request_num;
    wire [31:0] request_order;
    wire request_order_valid;
    wire [19:0] transaction;
    wire transaction_valid;
    reg [3:0] trade_symbol;

    // Graphics expects six rows (three asks, then three bids), with price and
    // quantity in packed BCD rather than the order book's binary fields.
    reg [5:0] display_valid;
    reg [95:0] display_price_bcd;
    reg [71:0] display_quantity_bcd;
    reg [DEPTH_ROWS-1:0] display_depth_valid;
    wire [DEPTH_ROWS-1:0] display_depth_is_bid =
        {{DEPTH_SIDE_ROWS{1'b1}}, {DEPTH_SIDE_ROWS{1'b0}}};
    reg [DEPTH_ROWS*10-1:0] display_depth_prices;
    reg [DEPTH_ROWS*9-1:0] display_depth_quantities;
    wire [2:0] display_row = request_buy ?
                             (row_index + 3'd3) : {1'b0, row_index};
    wire [5:0] depth_display_row = request_buy ?
        (DEPTH_SIDE_ROWS + depth_row_index) : depth_row_index;

    // Keep the displayed ticker names aligned with the symbol IDs used by the
    // selector and order book.
    function [31:0] ticker_for_stock;
        input [3:0] stock;
        begin
            case (stock)
                4'd0: ticker_for_stock = "AAPL";
                4'd1: ticker_for_stock = "MSFT";
                4'd2: ticker_for_stock = "GOOG";
                4'd3: ticker_for_stock = "AMZN";
                4'd4: ticker_for_stock = "NVDA";
                4'd5: ticker_for_stock = "TSLA";
                4'd6: ticker_for_stock = "META";
                4'd7: ticker_for_stock = "NFLX";
                4'd8: ticker_for_stock = "INTC";
                4'd9: ticker_for_stock = "AMD ";
                4'd10: ticker_for_stock = "ORCL";
                4'd11: ticker_for_stock = "IBM ";
                4'd12: ticker_for_stock = "JPM ";
                4'd13: ticker_for_stock = "DIS ";
                4'd14: ticker_for_stock = "BA  ";
                default: ticker_for_stock = "KO  ";
            endcase
        end
    endfunction

    // Convert a 10-bit binary value (0-1023) to four decimal BCD digits using
    // the shift-and-add-3 (double-dabble) algorithm.
    function [15:0] binary_to_bcd;
        input [9:0] binary_value;
        reg [19:0] digits;
        integer bit_index;
        begin
            digits = 20'd0;
            for (bit_index = 0; bit_index < 10; bit_index = bit_index + 1) begin
                if (digits[3:0] >= 5)
                    digits[3:0] = digits[3:0] + 4'd3;
                if (digits[7:4] >= 5)
                    digits[7:4] = digits[7:4] + 4'd3;
                if (digits[11:8] >= 5)
                    digits[11:8] = digits[11:8] + 4'd3;
                if (digits[15:12] >= 5)
                    digits[15:12] = digits[15:12] + 4'd3;
                if (digits[19:16] >= 5)
                    digits[19:16] = digits[19:16] + 4'd3;
                digits = {digits[18:0], binary_value[9-bit_index]};
            end
            binary_to_bcd = digits[15:0];
        end
    endfunction

    // Initial graph curve shown until actual trades arrive for a stock.
    function [9:0] demo_price;
        input integer stock;
        input integer sample;
        integer triangle;
        begin
            if ((sample % 16) < 8)
                triangle = sample % 16;
            else
                triangle = 15 - (sample % 16);
            demo_price = 250 + stock * 20 + triangle * 35 + sample * 2;
        end
    endfunction

    // Debounce the stock-advance button and wrap naturally through all 16 IDs.
    debouncer next_stock_debouncer (
        .clk(clk),
        .rst(reset_button),
        .button_async(next_button),
        .button_state(),
        .button_pressed(next_stock_pressed)
    );

    always @(posedge clk) begin
        if (reset_button)
            selected_stock <= 4'd0;
        else if (parser_order_valid && parser_order_ready)
            selected_stock <= parser_order_symbol;
        else if (next_stock_pressed)
            selected_stock <= selected_stock + 1'b1;
    end

    // Remember the symbol of the submitted order so its resulting trade can
    // be appended to the correct per-stock graph history.
    always @(posedge clk) begin
        if (reset_button)
            trade_symbol <= 4'd0;
        else if (order_in_valid && order_in_ready)
            trade_symbol <= order_symbol;
    end

    // The generated memory images provide the initial book; UART orders update it.
    order_book #(
        .BOOK_FILE(BOOK_FILE),
        .HEAD_FILE(HEAD_FILE),
        .PRELOAD_COUNT(PRELOAD_COUNT)
    ) book (
        .clk(clk),
        .rst(reset_button),
        .in_valid(order_in_valid),
        .in_ready(order_in_ready),
        .symbol(order_symbol),
        .buy(order_buy),
        .price(order_price),
        .qty(order_qty),
        .transaction(transaction),
        .trans_valid(transaction_valid),
        .full(),
        .request_symbol(request_symbol),
        .request_buy(request_buy),
        .request_num(request_num),
        .req_out(request_order),
        .req_out_valid(request_order_valid)
    );

    // Coordinate order insertion and display reads. The short timeout handles
    // empty sides because Port B does not signal completion for an empty list.
    always @(posedge clk) begin
        if (reset_button) begin
            display_stock <= 4'hf;
            active_stock <= 4'd0;
            controller_state <= ST_IDLE;
            row_index <= 2'd0;
            depth_row_index <= 6'd0;
            read_timer <= 4'd0;
            display_refresh_pending <= 1'b0;
            request_symbol <= 4'd0;
            request_buy <= 1'b0;
            request_num <= 12'd0;
            display_valid <= 6'd0;
            display_price_bcd <= 96'd0;
            display_quantity_bcd <= 72'd0;
            display_depth_valid <= {DEPTH_ROWS{1'b0}};
            display_depth_prices <= {DEPTH_ROWS*10{1'b0}};
            display_depth_quantities <= {DEPTH_ROWS*9{1'b0}};
        end else begin
            if (parser_order_valid && parser_order_ready &&
                parser_order_symbol == display_stock)
                display_refresh_pending <= 1'b1;

            case (controller_state)
                ST_IDLE: begin
                    if (display_stock != selected_stock) begin
                        if (order_in_ready &&
                            !(parser_order_valid && parser_order_ready)) begin
                            // Clear old rows once the book is idle so a stock
                            // never briefly shows stale prices.
                            active_stock <= selected_stock;
                            display_valid <= 6'd0;
                            display_price_bcd <= 96'd0;
                            display_quantity_bcd <= 72'd0;
                            display_depth_valid <= {DEPTH_ROWS{1'b0}};
                            display_depth_prices <= {DEPTH_ROWS*10{1'b0}};
                            display_depth_quantities <= {DEPTH_ROWS*9{1'b0}};
                            row_index <= 2'd0;
                            depth_row_index <= 6'd0;
                            read_timer <= 4'd0;
                            controller_state <= ST_ASK_START;
                        end
                    end else if (display_refresh_pending &&
                                 order_in_ready &&
                                 !(parser_order_valid &&
                                   parser_order_ready)) begin
                        active_stock <= display_stock;
                        display_valid <= 6'd0;
                        display_price_bcd <= 96'd0;
                        display_quantity_bcd <= 72'd0;
                        display_depth_valid <= {DEPTH_ROWS{1'b0}};
                        display_depth_prices <= {DEPTH_ROWS*10{1'b0}};
                        display_depth_quantities <= {DEPTH_ROWS*9{1'b0}};
                        row_index <= 2'd0;
                        depth_row_index <= 6'd0;
                        read_timer <= 4'd0;
                        display_refresh_pending <= 1'b0;
                        controller_state <= ST_ASK_START;
                    end
                end

                ST_ASK_START: begin
                    // Read the full depth slice for the asks.
                    request_symbol <= active_stock;
                    request_buy <= 1'b0;
                    request_num <= DEPTH_SIDE_ROWS;
                    row_index <= 2'd0;
                    depth_row_index <= 6'd0;
                    read_timer <= 4'd0;
                    controller_state <= ST_ASK_WAIT;
                end

                ST_ASK_WAIT: begin
                    request_num <= 12'd0;
                    if (request_order_valid) begin
                        if (depth_row_index < DEPTH_SIDE_ROWS) begin
                            display_depth_valid[depth_display_row] <=
                                request_order[0];
                            display_depth_prices[depth_display_row*10 +: 10] <=
                                request_order[10:1];
                            display_depth_quantities[
                                depth_display_row*9 +: 9
                            ] <= request_order[19:11];
                        end
                        if (depth_row_index < 3) begin
                            // Convert and store the returned binary values.
                            display_valid[display_row] <= request_order[0];
                            display_price_bcd[display_row * 16 +: 16] <=
                                binary_to_bcd({1'b0, request_order[10:1]});
                            display_quantity_bcd[display_row * 12 +: 12] <=
                                binary_to_bcd({1'b0, request_order[19:11]});
                        end
                        if (depth_row_index == DEPTH_SIDE_ROWS - 1 ||
                            request_order[31:20] == 12'hfff) begin
                            request_buy <= 1'b1;
                            row_index <= 2'd0;
                            depth_row_index <= 6'd0;
                            read_timer <= 4'd0;
                            controller_state <= ST_BID_START;
                        end else begin
                            if (depth_row_index < 3)
                                row_index <= row_index + 1'b1;
                            depth_row_index <= depth_row_index + 1'b1;
                        end
                    end else if (read_timer == 4'd8) begin
                        request_buy <= 1'b1;
                        row_index <= 2'd0;
                        read_timer <= 4'd0;
                        controller_state <= ST_BID_START;
                    end else begin
                        read_timer <= read_timer + 1'b1;
                    end
                end

                ST_BID_START: begin
                    // Read the full depth slice for the bids.
                    request_symbol <= active_stock;
                    request_buy <= 1'b1;
                    request_num <= DEPTH_SIDE_ROWS;
                    row_index <= 2'd0;
                    depth_row_index <= 6'd0;
                    read_timer <= 4'd0;
                    controller_state <= ST_BID_WAIT;
                end

                ST_BID_WAIT: begin
                    request_num <= 12'd0;
                    if (request_order_valid) begin
                        if (depth_row_index < DEPTH_SIDE_ROWS) begin
                            display_depth_valid[depth_display_row] <=
                                request_order[0];
                            display_depth_prices[depth_display_row*10 +: 10] <=
                                request_order[10:1];
                            display_depth_quantities[
                                depth_display_row*9 +: 9
                            ] <= request_order[19:11];
                        end
                        if (depth_row_index < 3) begin
                            display_valid[display_row] <= request_order[0];
                            display_price_bcd[display_row * 16 +: 16] <=
                                binary_to_bcd({1'b0, request_order[10:1]});
                            display_quantity_bcd[display_row * 12 +: 12] <=
                                binary_to_bcd({1'b0, request_order[19:11]});
                        end
                        if (depth_row_index == DEPTH_SIDE_ROWS - 1 ||
                            request_order[31:20] == 12'hfff) begin
                            display_stock <= active_stock;
                            controller_state <= ST_IDLE;
                        end else begin
                            if (depth_row_index < 3)
                                row_index <= row_index + 1'b1;
                            depth_row_index <= depth_row_index + 1'b1;
                        end
                    end else if (read_timer == 4'd8) begin
                        display_stock <= active_stock;
                        controller_state <= ST_IDLE;
                    end else begin
                        read_timer <= read_timer + 1'b1;
                    end
                end

                default: controller_state <= ST_IDLE;
            endcase
        end
    end

    assign ticker_symbol = ticker_for_stock(display_stock);

    // Seed every graph with a visible demo trace on reset. Each accepted
    // transaction shifts that stock's trace left and appends the trade price.
    genvar stock_index;
    generate
        for (stock_index = 0; stock_index < STOCK_COUNT;
             stock_index = stock_index + 1) begin : stock_history
            integer history_sample;
            always @(posedge clk) begin
                if (reset_button) begin
                    for (history_sample = 0;
                         history_sample < GRAPH_POINTS;
                         history_sample = history_sample + 1) begin
                        graph_history[
                            (stock_index * GRAPH_POINTS + history_sample) * 10
                            +: 10
                        ] <= demo_price(stock_index, history_sample);
                    end
                end else if (transaction_valid &&
                             trade_symbol == stock_index) begin
                    for (history_sample = 0;
                         history_sample < GRAPH_POINTS - 1;
                         history_sample = history_sample + 1) begin
                        graph_history[
                            (stock_index * GRAPH_POINTS + history_sample) * 10
                            +: 10
                        ] <= graph_history[
                            (stock_index * GRAPH_POINTS + history_sample + 1) * 10
                            +: 10
                        ];
                    end
                    graph_history[
                        (stock_index * GRAPH_POINTS + GRAPH_POINTS - 1) * 10
                        +: 10
                    ] <= transaction[10:1];
                end
            end
        end
    endgenerate

    wire [GRAPH_POINTS * STOCK_COUNT * 10 - 1:0] graph_history_data;
    assign graph_history_data = graph_history;

    // The VGA counters are internal to graphics; only sync and color outputs
    // leave this top-level module.
    wire [9:0] x_unused;
    wire [9:0] y_unused;
    wire video_on_unused;

    graphics #(
        .GRAPH_POINTS(GRAPH_POINTS),
        .GRAPH_STOCKS(STOCK_COUNT),
        .DEPTH_ROWS(DEPTH_ROWS)
    ) display (
        .clk(clk),
        .rst(reset_button),
        .mock_valid(display_valid),
        .mock_is_bid(6'b111000),
        .mock_price_bcd(display_price_bcd),
        .mock_quantity_bcd(display_quantity_bcd),
        .mock_symbol(ticker_symbol),
        .selected_stock(display_stock),
        .depth_valid(display_depth_valid),
        .depth_is_bid(display_depth_is_bid),
        .depth_prices(display_depth_prices),
        .depth_quantities(display_depth_quantities),
        .mock_graph_price_history(graph_history_data),
        .hsync(vga_hsync),
        .vsync(vga_vsync),
        .x(x_unused),
        .y(y_unused),
        .video_on(video_on_unused),
        .red(vga_red),
        .green(vga_green),
        .blue(vga_blue)
    );
endmodule
