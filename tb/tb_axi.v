`timescale 1ns/1ps
// AXI master against the AXI slave with random delays on all five channels: random read and
// write bursts, byte strobes and out-of-range addresses, checked against a reference memory.
// Every channel is also checked for VALID and payload holding until READY.
module tb_axi;
    localparam WORDS = 256, MAPPED = 192;     // the top quarter answers DECERR
    localparam BAD = 16;                      // run with +ierr=40 (this word's address)

    reg clk = 0, rst = 1;
    reg         cmd_valid = 0, cmd_we = 0, wd_valid = 0;
    reg  [31:0] cmd_addr = 0, wd_data = 0;
    reg  [7:0]  cmd_len = 0;
    reg  [3:0]  wd_strb = 0;
    wire        cmd_ready, wd_ready, rd_valid, rd_last, done, err;
    wire [31:0] rd_data;

    wire        m_awvalid, m_awready, m_wvalid, m_wready, m_bvalid, m_bready;
    wire        m_arvalid, m_arready, m_rvalid, m_rready;
    wire        s_awvalid, s_awready, s_wvalid, s_wready, s_bvalid, s_bready;
    wire        s_arvalid, s_arready, s_rvalid, s_rready;
    wire [31:0] awaddr, araddr, wdata, rdata, mem_addr, mem_wdata;
    wire [7:0]  awlen, arlen;
    wire [3:0]  wstrb, mem_be;
    wire [1:0]  bresp, rresp;
    wire        wlast, rlast, mem_we;

    reg [31:0] mem [0:WORDS-1], ref_mem [0:WORDS-1];
    integer    seed = 11, i, n, b, base, bursts = 0, beats = 0, errors = 0;
    reg        expect_err;

    axi_master u_m (
        .clk(clk), .rst(rst), .cmd_valid(cmd_valid), .cmd_ready(cmd_ready), .cmd_we(cmd_we),
        .cmd_addr(cmd_addr), .cmd_len(cmd_len), .wd_valid(wd_valid), .wd_data(wd_data),
        .wd_strb(wd_strb), .wd_ready(wd_ready), .rd_valid(rd_valid), .rd_data(rd_data),
        .rd_last(rd_last), .done(done), .err(err),
        .awvalid(m_awvalid), .awready(m_awready), .awaddr(awaddr), .awlen(awlen),
        .wvalid(m_wvalid), .wready(m_wready), .wdata(wdata), .wstrb(wstrb), .wlast(wlast),
        .bvalid(m_bvalid), .bready(m_bready), .bresp(bresp),
        .arvalid(m_arvalid), .arready(m_arready), .araddr(araddr), .arlen(arlen),
        .rvalid(m_rvalid), .rready(m_rready), .rdata(rdata), .rresp(rresp), .rlast(rlast));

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

    axi_mem #(.BASE(0), .BYTES(MAPPED * 4)) u_s (
        .clk(clk), .rst(rst),
        .awvalid(s_awvalid), .awready(s_awready), .awaddr(awaddr), .awlen(awlen),
        .wvalid(s_wvalid), .wready(s_wready), .wdata(wdata), .wstrb(wstrb), .wlast(wlast),
        .bvalid(s_bvalid), .bready(s_bready), .bresp(bresp),
        .arvalid(s_arvalid), .arready(s_arready), .araddr(araddr), .arlen(arlen),
        .rvalid(s_rvalid), .rready(s_rready), .rdata(rdata), .rresp(rresp), .rlast(rlast),
        .mem_addr(mem_addr), .mem_rdata(mem[mem_addr[9:2]]), .mem_we(mem_we), .mem_be(mem_be),
        .mem_wdata(mem_wdata));

    always #5 clk = ~clk;
    always @(posedge clk) if (mem_we) begin
        if (mem_be[0]) mem[mem_addr[9:2]][7:0]   <= mem_wdata[7:0];
        if (mem_be[1]) mem[mem_addr[9:2]][15:8]  <= mem_wdata[15:8];
        if (mem_be[2]) mem[mem_addr[9:2]][23:16] <= mem_wdata[23:16];
        if (mem_be[3]) mem[mem_addr[9:2]][31:24] <= mem_wdata[31:24];
    end

    task fail(input [239:0] why);
        begin $display("FAIL: %0s (burst %0d, addr %08x)", why, bursts, cmd_addr); $finish; end
    endtask

    // VALID and payload must hold until READY
`define HOLD(name, v, r, p, w) \
    reg name``_wait = 0; reg [w-1:0] name``_old; \
    always @(posedge clk) begin \
        if (!rst && name``_wait && (v !== 1'b1 || p !== name``_old)) fail(`"name changed`"); \
        name``_wait <= !rst && v && !r; name``_old <= p; \
    end
    `HOLD(AW, m_awvalid, m_awready, {awaddr, awlen}, 40)
    `HOLD(W,  m_wvalid,  m_wready,  {wdata, wstrb, wlast}, 37)
    `HOLD(B,  m_bvalid,  m_bready,  bresp, 2)
    `HOLD(AR, m_arvalid, m_arready, {araddr, arlen}, 40)
    `HOLD(R,  m_rvalid,  m_rready,  {rdata, rresp, rlast}, 35)

    initial begin
        for (i = 0; i < WORDS; i = i + 1) begin mem[i] = $random(seed); ref_mem[i] = mem[i]; end
        repeat (3) @(posedge clk);
        #1 rst = 0;
        repeat (3000) begin
            n    = {$random(seed)} % 16;                  // beats - 1
            base = {$random(seed)} % (WORDS - n);
            @(negedge clk);
            cmd_valid = 1; cmd_we = $random(seed); cmd_addr = base * 4; cmd_len = n;
            // word BAD fails on reads only, so errors also hit beats in the middle of a burst
            expect_err = (base + n >= MAPPED) || (!cmd_we && base <= BAD && base + n >= BAD);
            @(posedge clk); while (!cmd_ready) @(posedge clk);
            @(negedge clk); cmd_valid = 0;
            b = 0;
            if (cmd_we) begin
                while (b <= n) begin
                    wd_valid = 1; wd_data = $random(seed); wd_strb = $random(seed);
                    @(posedge clk); while (!wd_ready) @(posedge clk);
                    if (base + b < MAPPED)
                        for (i = 0; i < 4; i = i + 1)
                            if (wd_strb[i]) ref_mem[base + b][8*i +: 8] = wd_data[8*i +: 8];
                    b = b + 1;
                    @(negedge clk); wd_valid = 0;
                end
                @(posedge clk); while (!done) @(posedge clk);
            end else begin
                while (b <= n) begin
                    @(posedge clk);
                    if (rd_valid) begin
                        if (base + b < MAPPED && base + b != BAD && rd_data !== ref_mem[base + b]) fail("wrong read data");
                        if (rd_last !== (b == n)) fail("RLAST on the wrong beat");
                        if (rd_last !== done)     fail("done not with the last beat");
                        b = b + 1;
                    end
                end
            end
            if (err !== expect_err) fail("wrong error response");
            bursts = bursts + 1; beats = beats + n + 1; errors = errors + expect_err;
        end
        for (i = 0; i < WORDS; i = i + 1) if (mem[i] !== ref_mem[i]) fail("memory differs at the end");
        $display("PASS: %0d bursts, %0d beats, %0d error responses", bursts, beats, errors);
        $finish;
    end

    initial begin #20_000_000 fail("timeout"); end
endmodule
