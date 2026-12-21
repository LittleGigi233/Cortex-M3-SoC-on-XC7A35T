`timescale 1ns / 1ps

module tb_top_hdl;

  localparam real    CLK_PERIOD_NS = 20.0;
  localparam integer HALF_BIT_CYC  = 217;
  localparam integer FULL_BIT_CYC  = 434;

  reg         clk      = 1'b0;
  reg         rst_n    = 1'b0;
  reg  [3:0]  key      = 4'h0;
  reg         uart_rxd = 1'b1;
  reg         swclk    = 1'b0;

  wire [3:0]  led;
  wire        uart_txd;
  wire        swdio;

  pullup (swdio);

  integer sim_us = 20000;

  initial begin
    if ($value$plusargs("SIM_US=%d", sim_us)) begin
      $display("Simulation length set to %0d us", sim_us);
    end
  end

  always #(CLK_PERIOD_NS / 2.0) clk = ~clk;

  initial begin
    rst_n = 1'b0;
    key   = 4'h0;
    repeat (20) @(posedge clk);
    rst_n = 1'b1;
    repeat (200) @(posedge clk);
    key = 4'b1010;
    repeat (200) @(posedge clk);
    key = 4'h0;
    #(sim_us * 1000);
    $display("SIM_DONE at %t", $time);
    $finish;
  end

  always @(led) begin
    $display("%t  LED = %b", $time, led);
  end

  task automatic uart_recv_byte(output logic [7:0] d);
    integer i;
    @(negedge uart_txd);
    repeat (HALF_BIT_CYC) @(posedge clk);
    if (uart_txd !== 1'b0) begin
      $display("UART warning: invalid start bit at %t", $time);
    end
    for (i = 0; i < 8; i = i + 1) begin
      repeat (FULL_BIT_CYC) @(posedge clk);
      d[i] = uart_txd;
    end
    repeat (FULL_BIT_CYC) @(posedge clk);
    if (uart_txd !== 1'b1) begin
      $display("UART warning: invalid stop bit at %t", $time);
    end
  endtask

  initial begin : uart_monitor
    logic [7:0] b;
    forever begin
      uart_recv_byte(b);
      if (b == 8'h0A) begin
        $display("");
      end else if (b != 8'h0D) begin
        $write("%c", b);
      end
    end
  end

  top_hdl dut (
    .clk       (clk),
    .rst_n     (rst_n),
    .swclk     (swclk),
    .uart_rxd  (uart_rxd),
    .key       (key),
    .led       (led),
    .uart_txd  (uart_txd),
    .swdio     (swdio)
  );

endmodule
