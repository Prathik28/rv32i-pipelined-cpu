// The memory side of both caches: arbiter -> AXI4 master -> AXI4 slave -> one memory port.
// With FETCH_WAIT (simulation) every one of the five AXI channels gets random delays.
module cache_bus (
    input         clk,
    input         rst,
    // instruction cache
    input         i_valid,
    output        i_ready,
    input  [31:0] i_addr,
    output        i_rvalid,
    output        i_rerr,
    // data cache
    input         d_valid,
    output        d_ready,
    input         d_we,
    input  [31:0] d_addr,
    input         d_wd_valid,
    input  [31:0] d_wd_data,
    output        d_wd_ready,
    output        d_rvalid,
    output        d_done,
    // read data, shared: rvalid above says whose it is
    output [31:0] rdata,
    output        rlast,
    // memory, addressed as on the data bus
    output [31:0] mem_addr,
    input  [31:0] mem_rdata,
    output        mem_we,
    output [3:0]  mem_be,
    output [31:0] mem_wdata
);
    wire        c_valid, c_ready, c_we, c_wd_valid, c_wd_ready, c_rvalid, c_done, c_err;
    wire [31:0] c_addr;

    cache_arbiter u_arb (
        .clk(clk), .rst(rst),
        .i_valid(i_valid), .i_ready(i_ready), .i_addr(i_addr), .i_rvalid(i_rvalid),
        .d_valid(d_valid), .d_ready(d_ready), .d_we(d_we), .d_addr(d_addr),
        .d_wd_valid(d_wd_valid), .d_wd_ready(d_wd_ready), .d_rvalid(d_rvalid), .d_done(d_done),
        .m_valid(c_valid), .m_ready(c_ready), .m_we(c_we), .m_addr(c_addr),
        .m_wd_valid(c_wd_valid), .m_wd_ready(c_wd_ready), .m_rvalid(c_rvalid), .m_done(c_done));

    assign i_rerr = i_rvalid & c_err;      // bus errors cannot happen on the data side

    // master side (m_) and slave side (s_) of the five AXI channels
    wire        m_awvalid, m_awready, m_wvalid, m_wready, m_bvalid, m_bready;
    wire        m_arvalid, m_arready, m_rvalid, m_rready;
    wire        s_awvalid, s_awready, s_wvalid, s_wready, s_bvalid, s_bready;
    wire        s_arvalid, s_arready, s_rvalid, s_rready;
    wire [31:0] awaddr, araddr, wdata, axi_rdata;
    wire [7:0]  awlen, arlen;
    wire [3:0]  wstrb;
    wire [1:0]  bresp, rresp;
    wire        wlast, axi_rlast;

    axi_master u_master (
        .clk(clk), .rst(rst),
        .cmd_valid(c_valid), .cmd_ready(c_ready), .cmd_we(c_we), .cmd_addr(c_addr),
        .cmd_len(8'd3),
        .wd_valid(c_wd_valid), .wd_data(d_wd_data), .wd_strb(4'hF), .wd_ready(c_wd_ready),
        .rd_valid(c_rvalid), .rd_data(rdata), .rd_last(rlast), .done(c_done), .err(c_err),
        .awvalid(m_awvalid), .awready(m_awready), .awaddr(awaddr), .awlen(awlen),
        .awsize(), .awburst(),
        .wvalid(m_wvalid), .wready(m_wready), .wdata(wdata), .wstrb(wstrb), .wlast(wlast),
        .bvalid(m_bvalid), .bready(m_bready), .bresp(bresp),
        .arvalid(m_arvalid), .arready(m_arready), .araddr(araddr), .arlen(arlen),
        .arsize(), .arburst(),
        .rvalid(m_rvalid), .rready(m_rready), .rdata(axi_rdata), .rresp(rresp),
        .rlast(axi_rlast));

`ifdef FETCH_WAIT
    axi_stall #(.SALT(1)) u_ar_stall (.clk(clk), .rst(rst),
        .in_valid(m_arvalid), .in_ready(m_arready), .out_valid(s_arvalid), .out_ready(s_arready));
    axi_stall #(.SALT(2)) u_r_stall (.clk(clk), .rst(rst),
        .in_valid(s_rvalid), .in_ready(s_rready), .out_valid(m_rvalid), .out_ready(m_rready));
    axi_stall #(.SALT(3)) u_aw_stall (.clk(clk), .rst(rst),
        .in_valid(m_awvalid), .in_ready(m_awready), .out_valid(s_awvalid), .out_ready(s_awready));
    axi_stall #(.SALT(4)) u_w_stall (.clk(clk), .rst(rst),
        .in_valid(m_wvalid), .in_ready(m_wready), .out_valid(s_wvalid), .out_ready(s_wready));
    axi_stall #(.SALT(5)) u_b_stall (.clk(clk), .rst(rst),
        .in_valid(s_bvalid), .in_ready(s_bready), .out_valid(m_bvalid), .out_ready(m_bready));
`else
    assign s_arvalid = m_arvalid, m_arready = s_arready;
    assign m_rvalid  = s_rvalid,  s_rready  = m_rready;
    assign s_awvalid = m_awvalid, m_awready = s_awready;
    assign s_wvalid  = m_wvalid,  m_wready  = s_wready;
    assign m_bvalid  = s_bvalid,  s_bready  = m_bready;
`endif

    // one slave for everything; addresses from 0x3000_1000 up answer DECERR
    axi_mem #(.BASE(32'h0), .BYTES(32'h3000_1000)) u_slave (
        .clk(clk), .rst(rst),
        .awvalid(s_awvalid), .awready(s_awready), .awaddr(awaddr), .awlen(awlen),
        .wvalid(s_wvalid), .wready(s_wready), .wdata(wdata), .wstrb(wstrb), .wlast(wlast),
        .bvalid(s_bvalid), .bready(s_bready), .bresp(bresp),
        .arvalid(s_arvalid), .arready(s_arready), .araddr(araddr), .arlen(arlen),
        .rvalid(s_rvalid), .rready(s_rready), .rdata(axi_rdata), .rresp(rresp), .rlast(axi_rlast),
        .mem_addr(mem_addr), .mem_rdata(mem_rdata), .mem_we(mem_we), .mem_be(mem_be),
        .mem_wdata(mem_wdata));
endmodule
