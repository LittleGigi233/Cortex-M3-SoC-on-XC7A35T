`timescale 1ns / 1ps

// End-to-end RTL test of the resident UART bootloader.
// The testbench acts as the PC uploader at 115200 8N1 and sends the 136-byte
// demo application in sim/upload_demo/demo_app.bin (BOOT header + CRC-32).
// The demo is deliberately different from the default flowing-light firmware:
// after the jump it must print "UPLOAD DEMO OK\r\n" and set LED=10101010.
module tb_bootloader_upload;
  localparam real CLK_HALF_NS = 5.0;
  localparam real BIT_NS      = 8680.56;

  reg clk = 1'b0;
  reg rst_n = 1'b0;
  reg swclk = 1'b0;
  reg uart_rxd = 1'b1;
  reg [3:0] key = 4'h0;
  wire [7:0] led;
  wire uart_txd;
  wire swdio;
  pullup(swdio);
  always #(CLK_HALF_NS) clk = ~clk;

  top_hdl dut (
    .clk(clk), .rst_n(rst_n), .swclk(swclk), .uart_rxd(uart_rxd),
    .key(key), .led(led), .uart_txd(uart_txd), .swdio(swdio)
  );

  integer failures = 0;
  integer rx_count = 0;
  reg [7:0] rx_bytes [0:255];
  reg [7:0] payload [0:135];

  initial begin
    $readmemh("C:/Users/86135/Desktop/cortex_m3_on_xc7a100t-main/sim/upload_demo/demo_app_bytes.mem", payload);
  end

  // Decode DUT UART TX bytes at the fixed 115200 baud rate.
  initial begin : uart_monitor
    reg [7:0] b;
    integer i;
    wait (rst_n === 1'b1);
    forever begin
      @(negedge uart_txd);
      #(BIT_NS / 2.0);
      for (i = 0; i < 8; i = i + 1) begin
        #(BIT_NS);
        b[i] = uart_txd;
      end
      #(BIT_NS);
      if (b !== 8'h06 && b !== 8'h15) begin
        $display("[%0t] uploaded-app UART byte 0x%02x (%c)", $time, b, b);
      end
      if (rx_count < 256) rx_bytes[rx_count] = b;
      rx_count = rx_count + 1;
    end
  end

  task automatic send_byte(input [7:0] b);
    integer i;
    begin
      uart_rxd = 1'b0;
      #(BIT_NS);
      for (i = 0; i < 8; i = i + 1) begin
        uart_rxd = b[i];
        #(BIT_NS);
      end
      uart_rxd = 1'b1;
      #(BIT_NS);
    end
  endtask

  task automatic wait_for_rx(input integer target, input integer timeout_us);
    integer elapsed_us;
    begin
      elapsed_us = 0;
      while (rx_count < target && elapsed_us < timeout_us) begin
        #1000;
        elapsed_us = elapsed_us + 1;
      end
    end
  endtask

  task automatic expect_rx_count(input integer target, input [8*32-1:0] label);
    begin
      if (rx_count < target) begin
        $display("ERROR: timeout waiting for %0s (rx_count=%0d target=%0d)", label, rx_count, target);
        failures = failures + 1;
      end
    end
  endtask

  localparam [7:0] EXPECTED [0:15] = '{
    8'h55,8'h50,8'h4c,8'h4f,8'h41,8'h44,8'h20,8'h44,
    8'h45,8'h4d,8'h4f,8'h20,8'h4f,8'h4b,8'h0d,8'h0a
  };

  integer i;
  reg [7:0] header [0:11];
  initial begin : host_uploader
    header[0]=8'h42; header[1]=8'h4f; header[2]=8'h4f; header[3]=8'h54; // "BOOT"
    header[4]=8'h88; header[5]=8'h00; header[6]=8'h00; header[7]=8'h00; // 136 BYTES LE
    header[8]=8'h52; header[9]=8'h72; header[10]=8'h8b; header[11]=8'hf2; // CRC32 F28B7252 LE

    #1000; rst_n = 1'b1;
    #100000; // 100 us after reset release; bootloader is waiting for UART input
    send_byte(8'h55); // 'U': enter upload mode
    wait_for_rx(1, 5000); expect_rx_count(1, "U command ACK");
    if (rx_count >= 1 && rx_bytes[0] !== 8'h06) begin
      $display("ERROR: U command ACK was 0x%02x", rx_bytes[0]); failures = failures + 1;
    end

    for (i = 0; i < 12; i = i + 1) send_byte(header[i]);
    wait_for_rx(2, 5000); expect_rx_count(2, "header ACK");
    if (rx_count >= 2 && rx_bytes[1] !== 8'h06) begin
      $display("ERROR: header ACK was 0x%02x", rx_bytes[1]); failures = failures + 1;
    end

    for (i = 0; i < 136; i = i + 1) send_byte(payload[i]);
    wait_for_rx(3, 30000); expect_rx_count(3, "payload final ACK");
    if (rx_count >= 3 && rx_bytes[2] !== 8'h06) begin
      $display("ERROR: final upload ACK was 0x%02x", rx_bytes[2]); failures = failures + 1;
    end

    // After ACK the bootloader jumps to the uploaded demo, which sends 16 chars.
    wait_for_rx(19, 5000); expect_rx_count(19, "uploaded demo message");
    for (i = 0; i < 16; i = i + 1) begin
      if (rx_count >= 3 + i + 1 && rx_bytes[3+i] !== EXPECTED[i]) begin
        $display("ERROR: uploaded app byte %0d was 0x%02x expected 0x%02x",
                 i, rx_bytes[3+i], EXPECTED[i]);
        failures = failures + 1;
      end
    end
    #50000;
    if (led !== 8'hAA) begin
      $display("ERROR: uploaded app LED pattern was %b, expected 10101010", led);
      failures = failures + 1;
    end

    if (failures == 0) begin
      $display("TEST_PASS: bootloader accepted uploaded demo (CRC OK); message='UPLOAD DEMO OK'; LED=10101010");
    end else begin
      $display("TEST_FAIL: failures=%0d", failures);
    end
    $finish;
  end
endmodule
