`timescale 1ns/1ps
// Testbench: runs +hex=prog.hex until the program stores to the HALT register, then dumps
// registers, data memory, exit code and performance counters for the Python checker.
// Options: +maxcycles=N  +vcd (waveform)  +trace (per-cycle pipeline trace)
module tb_riscv;
    reg clk = 0, rst = 1;
    wire halt;
    wire [31:0] exit_code;
    wire [15:0] leds;
    integer i, maxc;
    reg trace;

    riscv_soc dut (.clk(clk), .rst(rst), .ext_irq(1'b0), .halt(halt), .exit_code(exit_code), .leds(leds));
    always #5 clk = ~clk;

    initial begin
        if (!$value$plusargs("maxcycles=%d", maxc)) maxc = 200000;
        trace = $test$plusargs("trace");
        if ($test$plusargs("vcd")) begin
            $dumpfile("build/wave.vcd");
            $dumpvars(0, tb_riscv);
        end
        repeat (3) @(posedge clk);
        #1 rst = 0;
    end

    // per-cycle pipeline trace (+trace): cycle, PCs in IF ID EX MEM WB (FFFFFFFF = bubble),
    // then flags: load_use ex_stall mispredict trap fwd_a fwd_b
    reg [31:0] s_mem_pc = 32'hFFFFFFFF, s_wb_pc = 32'hFFFFFFFF;
    always @(posedge clk) begin
        if (!dut.u_core.mem_hold) begin
            s_wb_pc  <= s_mem_pc;
            s_mem_pc <= (dut.u_core.idex_valid && dut.u_core.ex_commit) ? dut.u_core.idex_pc : 32'hFFFFFFFF;
        end
    end
    always @(posedge clk) if (!rst && trace) begin
        $display("TRACE %0d %08x %08x %08x %08x %08x %0d %0d %0d %0d %0d %0d",
            dut.u_core.perf_cycles,
            dut.u_core.pc,
            dut.u_core.ifid_valid ? dut.u_core.ifid_pc : 32'hFFFFFFFF,
            dut.u_core.idex_valid ? dut.u_core.idex_pc : 32'hFFFFFFFF,
            s_mem_pc, s_wb_pc,
            dut.u_core.load_use && !dut.u_core.ex_stall && dut.u_core.ex_active, dut.u_core.ex_stall && dut.u_core.ex_active,
            dut.u_core.mispredict, dut.u_core.trap_take,
            dut.u_core.fwd_a, dut.u_core.fwd_b);
    end

    always @(posedge clk) if ($test$plusargs("dbgmmio") && dut.mmio_w) $display("MMIOW t=%0d reg=%0d data=%0d x30=%0d", dut.u_core.perf_cycles, dut.reg_sel, dut.mw, dut.u_core.rf.regs[30]);

    always @(posedge clk) begin
        if (!rst && halt) begin
            #1;
`ifdef DCACHE
            writeback_dirty;            // the memory dumps below must include what is still cached
`endif
            $display("");
            $display("----");
            for (i = 0; i < 32; i = i + 1)
                $display("REG %0d %08x", i, dut.u_core.rf.regs[i]);
            for (i = 0; i < 1024; i = i + 1)
                if ({dut.u_ram.b3[i], dut.u_ram.b2[i], dut.u_ram.b1[i], dut.u_ram.b0[i]} != 0)
                    $display("MEM %0d %08x", i*4,
                        {dut.u_ram.b3[i], dut.u_ram.b2[i], dut.u_ram.b1[i], dut.u_ram.b0[i]});
            for (i = 0; i < 1024; i = i + 1)
                if ({dut.u_slow.b3[i], dut.u_slow.b2[i], dut.u_slow.b1[i], dut.u_slow.b0[i]} != 0)
                    $display("SLOW %0d %08x", i*4,
                        {dut.u_slow.b3[i], dut.u_slow.b2[i], dut.u_slow.b1[i], dut.u_slow.b0[i]});
            $display("DBG mcycle=%0d minstret=%0d priv=%0d", dut.u_core.u_csr.mcycle, dut.u_core.u_csr.minstret, dut.u_core.u_csr.priv);
            $display("EXIT %0d", exit_code);
            $display("PERF %0d %0d %0d %0d %0d %0d %0d %0d %0d",
                dut.u_core.perf_cycles, dut.u_core.perf_instret,
                dut.u_core.perf_stall_lu, dut.u_core.perf_stall_div,
                dut.u_core.perf_flushes, dut.u_core.perf_branches,
                dut.u_core.perf_mispred, dut.u_core.perf_traps, dut.u_core.perf_stall_mem);
`ifdef DCACHE
            $display("DCACHE %0d %0d %0d", dut.u_dcache.n_access, dut.u_dcache.n_miss, dut.u_dcache.n_wback);
`endif
`ifdef ICACHE
            $display("ICACHE %0d %0d", dut.u_icache.n_fetch, dut.u_icache.n_miss);
`endif
`ifdef COVER
            report_coverage;
`endif
            $display("DONE");
            $finish;
        end else if (!rst && dut.u_core.perf_cycles > maxc) begin
            $display("TIMEOUT pc=%08x x20=%0d x6=%0d mcause=%08x mie=%0d priv=%0d irq_pend=%0d", dut.u_core.pc, dut.u_core.rf.regs[20], dut.u_core.rf.regs[6], dut.u_core.u_csr.mcause, dut.u_core.u_csr.mie_g, dut.u_core.u_csr.priv, dut.u_core.irq_pending);
            $finish;
        end
    end

`ifdef DCACHE
    localparam SETS = `DCACHE_SETS, IW = $clog2(SETS);

    task put(input [31:0] a, input [31:0] d);      // a = byte address
        if (a[29]) {dut.u_slow.b3[a[11:2]], dut.u_slow.b2[a[11:2]], dut.u_slow.b1[a[11:2]], dut.u_slow.b0[a[11:2]]} = d;
        else       {dut.u_ram.b3[a[11:2]],  dut.u_ram.b2[a[11:2]],  dut.u_ram.b1[a[11:2]],  dut.u_ram.b0[a[11:2]]}  = d;
    endtask

    task writeback_dirty;
        integer s, w;
        for (s = 0; s < SETS; s = s + 1) for (w = 0; w < 4; w = w + 1) begin
            if (dut.u_dcache.valid0[s] && dut.u_dcache.dirty0[s])
                put(({dut.u_dcache.tag0[s], 4'b0} << IW) + s * 16 + w * 4, dut.u_dcache.data0[s*4 + w]);
            if (dut.u_dcache.valid1[s] && dut.u_dcache.dirty1[s])
                put(({dut.u_dcache.tag1[s], 4'b0} << IW) + s * 16 + w * 4, dut.u_dcache.data1[s*4 + w]);
        end
    endtask
`endif

`ifdef COVER
`include "coverage.vh"
`endif
endmodule
