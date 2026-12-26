`timescale 1ns/1ps
// Testbench for the official riscv-tests. The SoC has separate instruction and data memories at the same
// addresses; the tests assume one memory. So the same image is loaded into both, and every data-bus write to
// data RAM is copied into instruction memory (this is what lets fence_i modify code). The RTL is unchanged.
// +hex=<image> +tohost=<hex address>. A store to tohost ends the run: value 1 = pass, else (test number<<1)|1.
module tb_isa;
    reg clk = 0, rst = 1;
    wire halt;
    wire [31:0] exit_code;
    wire [15:0] leds;
    reg [31:0] tohost, image [0:1023];
    reg [1023:0] fname;
    integer i, cycles = 0;

    riscv_soc dut (.clk(clk), .rst(rst), .ext_irq(1'b0), .halt(halt), .exit_code(exit_code), .leds(leds));
    always #5 clk = ~clk;

    initial begin
        if (!$value$plusargs("hex=%s", fname) || !$value$plusargs("tohost=%h", tohost)) begin
            $display("RESULT usage"); $finish;
        end
        for (i = 0; i < 1024; i = i + 1) image[i] = 32'b0;
        $readmemh(fname, image);
        #1 for (i = 0; i < 1024; i = i + 1)
            {dut.u_ram.b3[i], dut.u_ram.b2[i], dut.u_ram.b1[i], dut.u_ram.b0[i]} = image[i];
        repeat (3) @(posedge clk);
        #1 rst = 0;
    end

    // d_ready: with a data cache a store is only done once the cache has taken it
    wire ram_write = !rst && dut.d_req && dut.d_ready && dut.d_we && dut.sel_ram;
    always @(posedge clk) begin
        if (ram_write) begin
            if (dut.d_be[0]) dut.u_imem.b0[dut.d_addr[11:2]] <= dut.d_wdata[7:0];
            if (dut.d_be[1]) dut.u_imem.b1[dut.d_addr[11:2]] <= dut.d_wdata[15:8];
            if (dut.d_be[2]) dut.u_imem.b2[dut.d_addr[11:2]] <= dut.d_wdata[23:16];
            if (dut.d_be[3]) dut.u_imem.b3[dut.d_addr[11:2]] <= dut.d_wdata[31:24];
        end
        if (ram_write && dut.d_addr == tohost && dut.d_wdata != 32'b0) begin
            $display("RESULT %0d", dut.d_wdata); $finish;
        end
        cycles <= cycles + 1;
        if (cycles > 100000) begin $display("RESULT timeout pc=%08x", dut.u_core.pc); $finish; end
    end
endmodule
