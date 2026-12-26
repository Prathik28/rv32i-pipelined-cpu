`timescale 1ns/1ps
// Data cache with its AXI master and memory slave: random loads and byte-enabled stores, wrong
// next_addr guesses and random delays on all five channels. Every load is compared with a
// reference memory; at the end the memory plus the dirty lines must equal it too.
module tb_dcache;
    localparam SETS = 2, WORDS = 128;      // memory is 8 times the cache

    reg clk = 0, rst = 1;
    reg         req = 0, we = 0, wrong = 0;
    reg  [31:0] addr = 0, wdata = 0, junk = 0;
    reg  [3:0]  be = 0;
    reg         nxt_req = 1, nxt_we = 0;
    reg  [31:0] nxt_addr = 0, nxt_wdata = 0;
    reg  [3:0]  nxt_be = 0;
    wire        ready;
    wire [31:0] rdata;
    reg  [31:0] mem [0:WORDS-1], ref_mem [0:WORDS-1];
    integer i, s, w, loads = 0, stores = 0, seed = 5;

    wire [31:0] next_addr = wrong ? junk : (ready || !req) ? nxt_addr : addr;

    wire        cmd_valid, cmd_ready, cmd_we, wd_valid, wd_ready, rd_valid, rd_last, done;
    wire [31:0] cmd_addr, wd_data, rd_data;
    wire        m_awvalid, m_awready, m_wvalid, m_wready, m_bvalid, m_bready;
    wire        m_arvalid, m_arready, m_rvalid, m_rready;
    wire        s_awvalid, s_awready, s_wvalid, s_wready, s_bvalid, s_bready;
    wire        s_arvalid, s_arready, s_rvalid, s_rready;
    wire [31:0] awaddr, araddr, axi_wdata, axi_rdata, mem_addr, mem_wdata;
    wire [7:0]  awlen, arlen;
    wire [3:0]  wstrb, mem_be;
    wire [1:0]  bresp, rresp;
    wire        wlast, rlast, mem_we;

    dcache #(.SETS(SETS)) dut (
        .clk(clk), .rst(rst), .req(req), .we(we), .addr(addr), .next_addr(next_addr),
        .wdata(wdata), .be(be), .ready(ready), .rdata(rdata),
        .cmd_valid(cmd_valid), .cmd_ready(cmd_ready), .cmd_we(cmd_we), .cmd_addr(cmd_addr),
        .wd_valid(wd_valid), .wd_data(wd_data), .wd_ready(wd_ready),
        .rd_valid(rd_valid), .rd_data(rd_data), .rd_last(rd_last), .done(done));

    axi_master u_m (
        .clk(clk), .rst(rst), .cmd_valid(cmd_valid), .cmd_ready(cmd_ready), .cmd_we(cmd_we),
        .cmd_addr(cmd_addr), .cmd_len(8'd3), .wd_valid(wd_valid), .wd_data(wd_data),
        .wd_strb(4'hF), .wd_ready(wd_ready), .rd_valid(rd_valid), .rd_data(rd_data),
        .rd_last(rd_last), .done(done),
        .awvalid(m_awvalid), .awready(m_awready), .awaddr(awaddr), .awlen(awlen),
        .wvalid(m_wvalid), .wready(m_wready), .wdata(axi_wdata), .wstrb(wstrb), .wlast(wlast),
        .bvalid(m_bvalid), .bready(m_bready), .bresp(bresp),
        .arvalid(m_arvalid), .arready(m_arready), .araddr(araddr), .arlen(arlen),
        .rvalid(m_rvalid), .rready(m_rready), .rdata(axi_rdata), .rresp(rresp), .rlast(rlast));

    axi_stall #(.SALT(1)) u_aw (.clk(clk), .rst(rst),
        .in_valid(m_awvalid), .in_ready(m_awready), .out_valid(s_awvalid), .out_ready(s_awready));
    axi_stall #(.SALT(2)) u_w (.clk(clk), .rst(rst),
        .in_valid(m_wvalid), .in_ready(m_wready), .out_valid(s_wvalid), .out_ready(s_wready));
    axi_stall #(.SALT(3)) u_b (.clk(clk), .rst(rst),
        .in_valid(s_bvalid), .in_ready(s_bready), .out_valid(m_bvalid), .out_ready(m_bready));
    axi_stall #(.SALT(4)) u_ar (.clk(clk), .rst(rst),
        .in_valid(m_arvalid), .in_ready(m_arready), .out_valid(s_arvalid), .out_ready(s_arready));
    axi_stall #(.SALT(5)) u_r (.clk(clk), .rst(rst),
        .in_valid(s_rvalid), .in_ready(s_rready), .out_valid(m_rvalid), .out_ready(m_rready));

    axi_mem #(.BASE(0), .BYTES(WORDS * 4)) u_s (
        .clk(clk), .rst(rst),
        .awvalid(s_awvalid), .awready(s_awready), .awaddr(awaddr), .awlen(awlen),
        .wvalid(s_wvalid), .wready(s_wready), .wdata(axi_wdata), .wstrb(wstrb), .wlast(wlast),
        .bvalid(s_bvalid), .bready(s_bready), .bresp(bresp),
        .arvalid(s_arvalid), .arready(s_arready), .araddr(araddr), .arlen(arlen),
        .rvalid(s_rvalid), .rready(s_rready), .rdata(axi_rdata), .rresp(rresp), .rlast(rlast),
        .mem_addr(mem_addr), .mem_rdata(mem[mem_addr[8:2]]), .mem_we(mem_we), .mem_be(mem_be),
        .mem_wdata(mem_wdata));

    always #5 clk = ~clk;
    always @(posedge clk) if (mem_we) begin
        if (mem_be[0]) mem[mem_addr[8:2]][7:0]   <= mem_wdata[7:0];
        if (mem_be[1]) mem[mem_addr[8:2]][15:8]  <= mem_wdata[15:8];
        if (mem_be[2]) mem[mem_addr[8:2]][23:16] <= mem_wdata[23:16];
        if (mem_be[3]) mem[mem_addr[8:2]][31:24] <= mem_wdata[31:24];
    end

    // The first ten accesses are fixed. A, B, C, D share a set, and replacement and write-back
    // counts are known: 6 misses (least recently used line goes) and 1 write-back (only A is dirty).
    localparam [31:0] A = 32'h00, B = 32'h20, C = 32'h40, D = 32'h60;
    reg [31:0] script [0:9];
    integer step = 0;
    initial begin
        script[0] = A; script[1] = B; script[2] = A; script[3] = C; script[4] = A;
        script[5] = A; script[6] = C; script[7] = D; script[8] = B; script[9] = A;
    end

    // the access after the current one; often near it, so that there are hits
    task draw;
        if (step < 10) begin
            nxt_req = 1; nxt_we = (step == 5); nxt_addr = script[step];
            nxt_wdata = 32'h12345678; nxt_be = 4'hF;
            step = step + 1;
        end else begin
            nxt_req   = {$random(seed)} % 5 != 0;
            nxt_we    = $random(seed);
            nxt_addr  = ({$random(seed)} % 3 == 0) ? ({$random(seed)} % WORDS) * 4
                                                   : (addr + 4 * ({$random(seed)} % 3)) % (WORDS * 4);
            nxt_wdata = $random(seed);
            nxt_be    = $random(seed);
        end
    endtask

    always @(negedge clk) begin
        wrong = {$random(seed)} % 6 == 0;
        junk  = ({$random(seed)} % WORDS) * 4;
    end

    always @(posedge clk) if (!rst && (ready || !req)) begin
        if (ready) begin
            if (we) begin
                for (i = 0; i < 4; i = i + 1)
                    if (be[i]) ref_mem[addr[8:2]][8*i +: 8] = wdata[8*i +: 8];
                stores = stores + 1;
            end else begin
                if (rdata !== ref_mem[addr[8:2]]) begin
                    $display("FAIL: load %08x got %08x expected %08x after %0d accesses",
                             addr, rdata, ref_mem[addr[8:2]], loads + stores);
                    $finish;
                end
                loads = loads + 1;
            end
            if (loads + stores == 10 && (dut.n_miss != 6 || dut.n_wback != 1)) begin
                $display("FAIL: replacement: %0d misses, %0d write-backs, expected 6 and 1",
                         dut.n_miss, dut.n_wback);
                $finish;
            end
        end
        req <= nxt_req; we <= nxt_we; addr <= nxt_addr; wdata <= nxt_wdata; be <= nxt_be;
        #1 draw;
    end

    initial begin
        for (i = 0; i < WORDS; i = i + 1) begin mem[i] = $random(seed); ref_mem[i] = mem[i]; end
        draw;
        repeat (3) @(posedge clk);
        #1 rst = 0;
        repeat (200000) @(posedge clk);
        // stop requesting, let a miss in progress finish, then overlay the dirty lines
        wait (ready);
        @(negedge clk); force req = 0;
        repeat (200) @(posedge clk);
        for (s = 0; s < SETS; s = s + 1) for (w = 0; w < 4; w = w + 1) begin
            if (dut.valid0[s] && dut.dirty0[s]) mem[{dut.tag0[s], s[0], w[1:0]}] = dut.data0[s*4 + w];
            if (dut.valid1[s] && dut.dirty1[s]) mem[{dut.tag1[s], s[0], w[1:0]}] = dut.data1[s*4 + w];
        end
        for (i = 0; i < WORDS; i = i + 1)
            if (mem[i] !== ref_mem[i]) begin $display("FAIL: word %0d differs at the end", i); $finish; end
        if (loads < 5000 || stores < 5000) $display("FAIL: too few accesses");
        else $display("PASS: %0d loads, %0d stores, %0d misses, %0d write-backs",
                      loads, stores, dut.n_miss, dut.n_wback);
        $finish;
    end

    initial begin #20_000_000 $display("FAIL: timeout"); $finish; end
endmodule
