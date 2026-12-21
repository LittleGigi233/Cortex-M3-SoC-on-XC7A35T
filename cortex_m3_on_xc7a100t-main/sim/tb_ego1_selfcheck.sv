`timescale 1ns / 1ps

// Self-checking board-level testbench for the EGO1 Cortex-M3 eight-LED flow.
//
// The external EGO1 oscillator is 100 MHz; the Clocking Wizard generates the
// 40 MHz processor/bus clock. At 115200 baud one UART bit lasts about 8.6806 us.
//
// Normal run (final firmware, LED_FLOW_STEP_MS=200):
//   verifies the boot greeting and the first LED pattern (D2_0).
// Fast run (simulation-only firmware compiled with LED_FLOW_STEP_MS=1 and
// FAST_FLOW defined here):
//   verifies all eight consecutive one-hot LED steps D2_0..D2_7.
module tb_ego1_selfcheck;
  localparam real CLK_HALF_NS = 5.0;       // 100 MHz board clock
  localparam real BIT_NS      = 8680.56;   // 115200 baud at the 40 MHz core clock
  localparam real HALF_BIT_NS = BIT_NS / 2.0;
`ifdef FAST_FLOW
  localparam integer EXPECT_LED_STEPS = 8;
`else
  localparam integer EXPECT_LED_STEPS = 1;
`endif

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
    .clk(clk),
    .rst_n(rst_n),
    .swclk(swclk),
    .uart_rxd(uart_rxd),
    .key(key),
    .led(led),
    .uart_txd(uart_txd),
    .swdio(swdio)
  );

  integer failures = 0;
  integer rx_count = 0;
  integer led_step_count = 0;
  reg [7:0] rx_bytes [0:1023];
  reg [7:0] previous_led = 8'h00;
  reg [7:0] expected_led = 8'h80; // D2_0 first

  function automatic is_one_hot(input [7:0] value);
    is_one_hot = (value != 8'h00) && ((value & (value - 8'h01)) == 8'h00);
  endfunction

  // Check every observable LED transition. led[7:0] maps to D2_0..D2_7,
  // so the required pattern order is 80,40,20,10,08,04,02,01,80,...
  always @(led) begin
    if (rst_n === 1'b1 && (^led) !== 1'bx && led !== previous_led) begin
      if (led === 8'h00) begin
        if (led_step_count > 0) begin
          $display("ERROR: all LEDs off after flow started at %0t", $time);
          failures = failures + 1;
        end
      end else if (is_one_hot(led)) begin
        led_step_count = led_step_count + 1;
        $display("[%0t] LED one-hot step %0d = %b", $time, led_step_count, led);
        if (led !== expected_led) begin
          $display("ERROR: LED step %0d was %b, expected %b", led_step_count, led, expected_led);
          failures = failures + 1;
        end
        expected_led = {1'b0, expected_led[7:1]};
        if (expected_led == 8'h00) expected_led = 8'h80;
      end else begin
        $display("ERROR: LED output is not one-hot: %b at %0t", led, $time);
        failures = failures + 1;
      end
      previous_led = led;
    end
  end

  // UART receiver: 8 data bits, no parity, one stop bit, LSB first.
  initial begin : uart_monitor
    reg [7:0] b;
    integer i;
    wait (rst_n === 1'b1);
    forever begin
      @(negedge uart_txd);
      #(HALF_BIT_NS);
      if (uart_txd !== 1'b0) begin
        $display("ERROR: UART start-bit glitch at %0t", $time);
        failures = failures + 1;
      end
      for (i = 0; i < 8; i = i + 1) begin
        #(BIT_NS);
        b[i] = uart_txd;
      end
      #(BIT_NS);
      if (uart_txd !== 1'b1) begin
        $display("ERROR: UART framing error at %0t", $time);
        failures = failures + 1;
      end
      if (rx_count < 1024) rx_bytes[rx_count] = b;
      rx_count = rx_count + 1;
    end
  end

  // Explicit byte values avoid tool-dependent packed-string and \r handling.
  function automatic [7:0] greeting_byte(input integer index);
    case (index)
      0: greeting_byte = 8'h48; // H
      1: greeting_byte = 8'h65; // e
      2: greeting_byte = 8'h6c; // l
      3: greeting_byte = 8'h6c; // l
      4: greeting_byte = 8'h6f; // o
      5: greeting_byte = 8'h20; // space
      6: greeting_byte = 8'h57; // W
      7: greeting_byte = 8'h6f; // o
      8: greeting_byte = 8'h72; // r
      9: greeting_byte = 8'h6c; // l
      10: greeting_byte = 8'h64; // d
      11: greeting_byte = 8'h0d; // CR
      12: greeting_byte = 8'h0a; // LF
      default: greeting_byte = 8'h00;
    endcase
  endfunction

  integer k;
  initial begin : test_control
    #1000;
    rst_n = 1'b1;

    fork : wait_for_led
      begin
        wait (led_step_count >= EXPECT_LED_STEPS);
      end
      begin
        #(50_000_000.0);
        $display("ERROR: timeout waiting for %0d LED flow steps", EXPECT_LED_STEPS);
        failures = failures + 1;
      end
    join_any
    disable wait_for_led;
    if (led_step_count < EXPECT_LED_STEPS) begin
      $display("ERROR: expected %0d LED steps, saw %0d", EXPECT_LED_STEPS, led_step_count);
      failures = failures + 1;
    end

    // The greeting is printed once at boot.
    fork : wait_for_greeting
      begin
        wait (rx_count >= 13);
      end
      begin
        #(5_000_000.0);
        $display("ERROR: timeout waiting for UART greeting");
        failures = failures + 1;
      end
    join_any
    disable wait_for_greeting;

    if (rx_count >= 13) begin
      for (k = 0; k < 13; k = k + 1) begin
        if (rx_bytes[k] !== greeting_byte(k)) begin
          $display("ERROR: greeting byte %0d was 0x%02x, expected 0x%02x",
                   k, rx_bytes[k], greeting_byte(k));
          failures = failures + 1;
        end
      end
    end else begin
      $display("ERROR: only received %0d UART bytes", rx_count);
      failures = failures + 1;
    end

    if (failures == 0) begin
      $display("TEST_PASS: UART greeting verified; LED one-hot steps=%0d (expected at least %0d)",
               led_step_count, EXPECT_LED_STEPS);
    end else begin
      $display("TEST_FAIL: failures=%0d", failures);
    end
    $finish;
  end
endmodule
