`timescale 1ns/1ps

`ifdef SYNTHESIS
`define TB_ORDER_BOOK_FILE "../../tables/order_book.mem"
`define TB_HEAD_TABLE_FILE "../../tables/head_table.mem"
`elsif XILINX_SIMULATOR
`define TB_ORDER_BOOK_FILE "../../../../tables/order_book.mem"
`define TB_HEAD_TABLE_FILE "../../../../tables/head_table.mem"
`else
`define TB_ORDER_BOOK_FILE "tables/order_book.mem"
`define TB_HEAD_TABLE_FILE "tables/head_table.mem"
`endif

module top_tb;
    reg clk = 1'b0;
    reg reset_button = 1'b1;
    reg next_button = 1'b0;
    reg uart_rxd = 1'b1;
    wire uart_txd;
    wire vga_hsync;
    wire vga_vsync;
    wire [3:0] vga_red;
    wire [3:0] vga_green;
    wire [3:0] vga_blue;
    integer cycles;
    integer bit_index;
    integer uart_tx_response_count;
    integer response_bit_index;
    integer response_wait_cycles;
    reg [7:0] uart_tx_responses [0:31];
    reg [31:0] expected_order_book [0:4095];
    reg [11:0] expected_head_table [0:31];

    top dut (
        .clk(clk),
        .reset_button(reset_button),
        .next_button(next_button),
        .uart_rxd(uart_rxd),
        .uart_txd(uart_txd),
        .vga_hsync(vga_hsync),
        .vga_vsync(vga_vsync),
        .vga_red(vga_red),
        .vga_green(vga_green),
        .vga_blue(vga_blue)
    );

    always #5 clk = ~clk;

    task check_display_against_memory;
        input [3:0] stock;
        reg [11:0] address;
        reg [31:0] order_word;
        integer side;
        integer row;
        integer display_row;
        integer depth_display_row;
        integer expected_ask_quantity;
        integer expected_bid_quantity;
        begin
            expected_ask_quantity = 0;
            expected_bid_quantity = 0;
            for (side = 0; side < 2; side = side + 1) begin
                address = expected_head_table[{stock, side[0]}];
                for (row = 0; row < 10; row = row + 1) begin
                    display_row = side * 3 + row;
                    depth_display_row = side * 10 + row;
                    if (address == 12'hfff)
                        order_word = 32'd0;
                    else
                        order_word = expected_order_book[address];

                    if (order_word[0]) begin
                        if (side == 0)
                            expected_ask_quantity =
                                expected_ask_quantity + order_word[19:11];
                        else
                            expected_bid_quantity =
                                expected_bid_quantity + order_word[19:11];
                        if (dut.display_depth_valid[depth_display_row] !== 1'b1 ||
                            dut.display_depth_prices[depth_display_row*10 +: 10]
                                !== order_word[10:1] ||
                            dut.display_depth_quantities[depth_display_row*9 +: 9]
                                !== order_word[19:11])
                            $fatal(1, "Depth row %0d does not match the generated book",
                                   depth_display_row);
                        if (row < 3 &&
                            (dut.display_valid[display_row] !== 1'b1 ||
                             dut.display_depth_prices[depth_display_row*10 +: 10]
                                !== order_word[10:1] ||
                             dut.display_depth_quantities[depth_display_row*9 +: 9]
                                !== order_word[19:11]))
                            $fatal(1, "Displayed top row %0d is incorrect",
                                   display_row);
                    end else begin
                        if (dut.display_depth_valid[depth_display_row] !== 1'b0)
                            $fatal(1, "Unexpected valid depth row %0d",
                                   depth_display_row);
                        if (row < 3 &&
                            dut.display_valid[display_row] !== 1'b0)
                            $fatal(1, "Unexpected valid display row %0d",
                                   display_row);
                    end

                    if (address != 12'hfff)
                        address = order_word[31:20];
                end
            end
            if (dut.display.depth_ask_quantity !==
                    expected_ask_quantity[12:0] ||
                dut.display.depth_bid_quantity !==
                    expected_bid_quantity[12:0])
                $fatal(1, "Depth chart totals do not include every order");
        end
    endtask

    task send_uart_byte;
        input [7:0] value;
        begin
            @(negedge clk);
            uart_rxd = 1'b0;
            repeat (868) @(negedge clk);
            for (bit_index = 0; bit_index < 8;
                 bit_index = bit_index + 1) begin
                uart_rxd = value[bit_index];
                repeat (868) @(negedge clk);
            end
            uart_rxd = 1'b1;
            repeat (868) @(negedge clk);
        end
    endtask

    task send_test_order;
        begin
            send_uart_byte(8'h42); // B
            send_uart_byte(8'h2c); // ,
            send_uart_byte(8'h41); // A
            send_uart_byte(8'h41); // A
            send_uart_byte(8'h50); // P
            send_uart_byte(8'h4c); // L
            send_uart_byte(8'h2c); // ,
            send_uart_byte(8'h35); // 5
            send_uart_byte(8'h33); // 3
            send_uart_byte(8'h30); // 0
            send_uart_byte(8'h2c); // ,
            send_uart_byte(8'h34); // 4
            send_uart_byte(8'h32); // 2
            send_uart_byte(8'h0d); // CR, as sent by PuTTY's Enter key
        end
    endtask

    task send_followup_order;
        begin
            send_uart_byte(8'h42); // B
            send_uart_byte(8'h2c); // ,
            send_uart_byte(8'h41); // A
            send_uart_byte(8'h41); // A
            send_uart_byte(8'h50); // P
            send_uart_byte(8'h4c); // L
            send_uart_byte(8'h2c); // ,
            send_uart_byte(8'h35); // 5
            send_uart_byte(8'h33); // 3
            send_uart_byte(8'h35); // 5
            send_uart_byte(8'h2c); // ,
            send_uart_byte(8'h34); // 4
            send_uart_byte(8'h32); // 2
            send_uart_byte(8'h0d); // CR
        end
    endtask

    task send_bad_uart_frame;
        begin
            @(negedge clk);
            uart_rxd = 1'b0;
            repeat (868) @(negedge clk);
            for (bit_index = 0; bit_index < 8;
                 bit_index = bit_index + 1) begin
                uart_rxd = 1'b0;
                repeat (868) @(negedge clk);
            end
            uart_rxd = 1'b0;
            repeat (868) @(negedge clk);
            uart_rxd = 1'b1;
            repeat (868) @(negedge clk);
        end
    endtask

    task wait_for_uart_responses;
        input integer expected_count;
        begin
            response_wait_cycles = 0;
            while (uart_tx_response_count < expected_count &&
                   response_wait_cycles < 200000) begin
                @(posedge clk);
                response_wait_cycles = response_wait_cycles + 1;
            end
            if (uart_tx_response_count < expected_count)
                $fatal(1, "Timed out waiting for UART response bytes");
        end
    endtask

    initial begin
        uart_tx_response_count = 0;
        forever begin
            @(negedge uart_txd);
            repeat (434) @(posedge clk);
            if (uart_txd === 1'b0) begin
                for (response_bit_index = 0; response_bit_index < 8;
                     response_bit_index = response_bit_index + 1) begin
                    repeat (868) @(posedge clk);
                    uart_tx_responses[uart_tx_response_count]
                                     [response_bit_index] = uart_txd;
                end
                repeat (868) @(posedge clk);
                if (uart_txd !== 1'b1)
                    $fatal(1, "UART response had an invalid stop bit");
                uart_tx_response_count = uart_tx_response_count + 1;
            end
        end
    end

    initial begin
        $readmemh(`TB_ORDER_BOOK_FILE, expected_order_book);
        $readmemh(`TB_HEAD_TABLE_FILE, expected_head_table);
        repeat (3) @(posedge clk);
        reset_button = 1'b0;

        cycles = 0;
        while (!(dut.display_stock == 4'd0 &&
                 dut.display_valid == 6'b111111) && cycles < 1000) begin
            @(posedge clk);
            cycles = cycles + 1;
        end

        if (cycles == 1000)
            $fatal(1, "Timed out waiting for order-book rows");

        check_display_against_memory(4'd0);

        if (dut.display_price_bcd[15:0] !== 16'h0547 ||
            dut.display_price_bcd[31:16] !== 16'h0548 ||
            dut.display_price_bcd[47:32] !== 16'h0549 ||
            dut.display_price_bcd[63:48] !== 16'h0512 ||
            dut.display_price_bcd[79:64] !== 16'h0508 ||
            dut.display_price_bcd[95:80] !== 16'h0506)
            $fatal(1, "Unexpected BCD prices: %h", dut.display_price_bcd);

        if (dut.display_quantity_bcd[11:0] !== 12'h004 ||
            dut.display_quantity_bcd[23:12] !== 12'h005 ||
            dut.display_quantity_bcd[35:24] !== 12'h005 ||
            dut.display_quantity_bcd[47:36] !== 12'h007 ||
            dut.display_quantity_bcd[59:48] !== 12'h004 ||
            dut.display_quantity_bcd[71:60] !== 12'h010)
            $fatal(1, "Unexpected BCD quantities: %h",
                   dut.display_quantity_bcd);

        force dut.order_in_ready = 1'b0;
        force dut.order_in_valid = 1'b0;
        send_test_order();
        cycles = 0;
        while (!dut.parser_order_valid && cycles < 1000) begin
            @(posedge clk);
            cycles = cycles + 1;
        end
        if (cycles == 1000)
            $fatal(1, "First UART order was not parsed while the book was busy");
        send_followup_order();
        release dut.order_in_valid;
        release dut.order_in_ready;
        cycles = 0;
        while (!(dut.display_price_bcd[63:48] === 16'h0535 &&
                 dut.display_valid[5:3] === 3'b111) &&
               cycles < 1000) begin
            @(posedge clk);
            cycles = cycles + 1;
        end
        if (cycles == 1000)
            $fatal(1, "Buffered UART orders did not refresh the displayed bid");
        if (dut.display_price_bcd[79:64] !== 16'h0530 ||
            dut.display_price_bcd[95:80] !== 16'h0512 ||
            dut.display_quantity_bcd[47:36] !== 12'h042 ||
            dut.display_quantity_bcd[59:48] !== 12'h042)
            $fatal(1, "Buffered UART levels mismatch: prices=%h qty=%h",
                   {dut.display_price_bcd[95:80],
                    dut.display_price_bcd[79:64],
                    dut.display_price_bcd[63:48]},
                   {dut.display_quantity_bcd[71:60],
                    dut.display_quantity_bcd[59:48],
                    dut.display_quantity_bcd[47:36]});

        wait_for_uart_responses(8);
        if (uart_tx_responses[0] !== "O" ||
            uart_tx_responses[1] !== "K" ||
            uart_tx_responses[2] !== 8'h0d ||
            uart_tx_responses[3] !== 8'h0a ||
            uart_tx_responses[4] !== "O" ||
            uart_tx_responses[5] !== "K" ||
            uart_tx_responses[6] !== 8'h0d ||
            uart_tx_responses[7] !== 8'h0a)
            $fatal(1, "Accepted orders did not return OK responses");

        send_uart_byte(8'h58); // Invalid command side
        send_uart_byte(8'h0d); // CR
        wait_for_uart_responses(13);
        if (uart_tx_responses[8] !== "E" ||
            uart_tx_responses[9] !== "R" ||
            uart_tx_responses[10] !== "R" ||
            uart_tx_responses[11] !== 8'h0d ||
            uart_tx_responses[12] !== 8'h0a)
            $fatal(1, "Rejected command did not return ERR");

        send_bad_uart_frame();
        wait_for_uart_responses(23);
        if (uart_tx_responses[13] !== "U" ||
            uart_tx_responses[14] !== "A" ||
            uart_tx_responses[15] !== "R" ||
            uart_tx_responses[16] !== "T" ||
            uart_tx_responses[17] !== " " ||
            uart_tx_responses[18] !== "E" ||
            uart_tx_responses[19] !== "R" ||
            uart_tx_responses[20] !== "R" ||
            uart_tx_responses[21] !== 8'h0d ||
            uart_tx_responses[22] !== 8'h0a)
            $fatal(1, "Framing error did not return UART ERR");

        if (vga_hsync === 1'bx || vga_vsync === 1'bx)
            $fatal(1, "VGA sync outputs contain unknown values");

        force dut.transaction = {9'd1, 10'd777, 1'b0};
        force dut.transaction_valid = 1'b1;
        force dut.trade_symbol = 4'd0;
        @(posedge clk);
        #1;
        if (dut.graph_history[190 +: 10] !== 10'd777)
            $fatal(1, "Trade price was not appended to the selected stock graph");
        release dut.transaction;
        release dut.transaction_valid;
        release dut.trade_symbol;

        force dut.selected_stock = 4'd1;
        @(posedge clk);
        #1;
        release dut.selected_stock;

        cycles = 0;
        while (!(dut.display_stock == 4'd1 &&
                 dut.display_valid == 6'b111111) && cycles < 1000) begin
            @(posedge clk);
            cycles = cycles + 1;
        end
        if (cycles == 1000)
            $fatal(1, "Timed out waiting for the second stock's order-book rows");
        if (dut.ticker_symbol !== "MSFT")
            $fatal(1, "Second stock selection did not load the matching ticker");
        check_display_against_memory(4'd1);

        $display("PASS: top loads book rows, converts BCD, selects stocks, and appends trades to graph history.");
        $finish;
    end
endmodule
