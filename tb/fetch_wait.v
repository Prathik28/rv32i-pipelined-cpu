// Stage 1 test harness: instruction memory that answers after a random number of wait
// states, plus a checker for the fetch handshake. Simulation only.
//   +ifwait=N   each request waits 0..N cycles (default 3)
//   +ifseed=S   random seed (default 1)
//
// Handshake: a fetch completes on a rising edge where imem_req and imem_ready are both 1.
// Once imem_req is raised, imem_req and imem_addr must hold until that edge.
// While imem_ready is 0 the read data is all ones (an illegal instruction).
module fetch_wait (
    input         clk,
    input         rst,
    input         req,
    input  [31:0] addr,
    input  [31:0] mem_rdata,
    output        ready,
    output [31:0] rdata
);
    integer    maxw, seed, left;
    reg        pending;
    reg [31:0] pend_addr;

    function integer draw(input integer max);
        draw = (max == 0) ? 0 : {$random(seed)} % (max + 1);
    endfunction

    initial begin
        if (!$value$plusargs("ifwait=%d", maxw)) maxw = 3;
        if (!$value$plusargs("ifseed=%d", seed)) seed = 1;
        left = 0;
        pending = 0;
    end

    assign ready = !rst && (req === 1'b1) && (left == 0);
    assign rdata = ready ? mem_rdata : 32'hFFFFFFFF;

    task fail(input [479:0] why);
        begin
            $display("FETCH ERROR at time %0t: %0s (addr=%08x, was %08x)", $time, why, addr, pend_addr);
            $finish;
        end
    endtask

    always @(posedge clk) begin
        if (rst) begin
            pending <= 0;
            left    <= draw(maxw);
        end else begin
            if (req !== 1'b0 && req !== 1'b1)    fail("imem_req is unknown");
            if (pending && req !== 1'b1)         fail("imem_req dropped before imem_ready");
            if (pending && addr !== pend_addr)   fail("imem_addr changed before imem_ready");
            if (req && ready) begin
                pending <= 0;
                left    <= draw(maxw);
            end else if (req) begin
                pending   <= 1;
                pend_addr <= addr;
                left      <= left - 1;
            end
        end
    end
endmodule
