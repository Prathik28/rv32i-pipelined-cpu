`timescale 1ns/1ps
// Cache on its own: random fetch addresses, wrong next_addr guesses, memory delays and
// invalidations (with the memory contents changed at the same time, as for FENCE.I).
// Every word the cache returns must equal what is in memory.
module tb_icache;
    localparam LINES = 4, WORDS = 64;     // memory is 4 times the cache, so lines collide

    reg clk = 0, rst = 1, invalidate = 0;
    reg [31:0] addr = 0, nxt = 4, junk = 0;
    reg        wrong = 0, poke = 0;
    wire       ready, err;
    wire [31:0] rdata;
    reg [31:0] mem [0:WORDS-1];
    integer i, done = 0, errs = 0, wrongs = 0, invals = 0, seed = 7;

    wire [31:0] next_addr = wrong ? junk : ready ? nxt : addr;

    // cache -> AXI master -> delays -> AXI slave
    wire        c_req, c_ack, c_rvalid, c_rlast;
    wire [31:0] c_addr, c_rdata, araddr, axi_rdata, mem_addr;
    wire        m_arvalid, m_arready, m_rvalid, m_rready, s_arvalid, s_arready, s_rvalid, s_rready;
    wire [7:0]  arlen;
    wire [1:0]  rresp;
    wire        rlast;

    icache #(.LINES(LINES)) dut (
        .clk(clk), .rst(rst), .invalidate(invalidate),
        .req(~rst), .addr(addr), .next_addr(next_addr), .ready(ready), .rdata(rdata), .err(err),
        .mem_req(c_req), .mem_addr(c_addr), .mem_ack(c_ack), .mem_rvalid(c_rvalid),
        .mem_rdata(c_rdata), .mem_rlast(c_rlast), .mem_rerr(rresp[1]));

    axi_master u_m (
        .clk(clk), .rst(rst),
        .cmd_valid(c_req), .cmd_ready(c_ack), .cmd_we(1'b0), .cmd_addr(c_addr), .cmd_len(8'd3),
        .wd_valid(1'b0), .wd_data(32'b0), .wd_strb(4'b0),
        .rd_valid(c_rvalid), .rd_data(c_rdata), .rd_last(c_rlast),
        .awready(1'b0), .wready(1'b0), .bvalid(1'b0), .bresp(2'b00),
        .arvalid(m_arvalid), .arready(m_arready), .araddr(araddr), .arlen(arlen),
        .rvalid(m_rvalid), .rready(m_rready), .rdata(axi_rdata), .rresp(rresp), .rlast(rlast));

    axi_stall #(.SALT(1)) u_ar (.clk(clk), .rst(rst),
        .in_valid(m_arvalid), .in_ready(m_arready), .out_valid(s_arvalid), .out_ready(s_arready));
    axi_stall #(.SALT(2)) u_r (.clk(clk), .rst(rst),
        .in_valid(s_rvalid), .in_ready(s_rready), .out_valid(m_rvalid), .out_ready(m_rready));

    // the last quarter of the address range is outside the slave, so fetches there must fail
    axi_mem #(.BASE(0), .BYTES(WORDS * 3)) u_s (
        .clk(clk), .rst(rst),
        .awvalid(1'b0), .awaddr(32'b0), .awlen(8'b0), .wvalid(1'b0), .wdata(32'b0),
        .wstrb(4'b0), .wlast(1'b0), .bready(1'b0),
        .arvalid(s_arvalid), .arready(s_arready), .araddr(araddr), .arlen(arlen),
        .rvalid(s_rvalid), .rready(s_rready), .rdata(axi_rdata), .rresp(rresp), .rlast(rlast),
        .mem_addr(mem_addr), .mem_rdata(mem[mem_addr[7:2]]));

    always #5 clk = ~clk;

    function [31:0] pick(input [31:0] from);
        pick = ({$random(seed)} % 4 == 0) ? ({$random(seed)} % WORDS) * 4
                                          : (from + 4) % (WORDS * 4);
    endfunction

    // inputs change between clock edges
    always @(negedge clk) begin
        wrong      = {$random(seed)} % 5 == 0;
        junk       = ({$random(seed)} % WORDS) * 4;
        invalidate = !rst & ({$random(seed)} % 40 == 0);
    end

    always @(posedge clk) if (!rst) begin
        if (ready && !invalidate) begin
            if (err !== (addr >= WORDS * 3)) begin
                $display("FAIL: addr=%08x err=%b after %0d fetches", addr, err, done);
                $finish;
            end
            if (err) errs <= errs + 1;
            if (!err && rdata !== mem[addr[7:2]]) begin
                $display("FAIL: addr=%08x got %08x expected %08x after %0d fetches",
                         addr, rdata, mem[addr[7:2]], done);
                $finish;
            end
            done <= done + 1;
            addr <= nxt;
            nxt  <= pick(nxt);
        end
        if (wrong) wrongs <= wrongs + 1;
        if (invalidate) begin
            invals <= invals + 1;
            for (i = 0; i < WORDS; i = i + 1) mem[i] <= $random(seed);
        end
    end

    initial begin
        for (i = 0; i < WORDS; i = i + 1) mem[i] = $random(seed);
        repeat (3) @(posedge clk);
        #1 rst = 0;
        repeat (200000) @(posedge clk);
        if (done < 10000) $display("FAIL: only %0d fetches completed", done);
        else $display("PASS: %0d fetches, %0d misses, %0d errors, %0d wrong guesses, %0d invalidations",
                      done, dut.n_miss, errs, wrongs, invals);
        $finish;
    end
endmodule
