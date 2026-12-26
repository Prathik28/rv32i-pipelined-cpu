// SoC: core + instruction RAM + data RAM + slow RAM (wait states) + MMIO block.
//
//   0x0000_0000 .. 0x0000_0FFF   data RAM (4 KiB)
//   0x2000_0000 .. 0x2000_0FFF   slow RAM (4 KiB, WAITCFG extra wait cycles per access)
//   0x3000_0000 .. 0x3000_0FFF   instruction RAM through the data bus (self-modifying code; use FENCE.I)
//   0x1000_0000  HALT      (W)   write ends the program; value = exit code
//   0x1000_0004  PUTCHAR   (W)   prints a character in simulation
//   0x1000_0008  MTIMECMP  (RW)  low word   (reset all-ones => no timer interrupt)
//   0x1000_000C  MTIME     (R)   low word of the free-running 64-bit cycle counter
//   0x1000_0010  LEDS      (RW)  GPIO output (FPGA LEDs)
//   0x1000_0014  WAITCFG   (RW)  extra wait cycles of the slow RAM (0..15)
//   0x1000_0018  MSIP      (RW)  bit0 = machine software interrupt pending
//   0x1000_001C  EXTIRQ    (RW)  bit0 = software-driven external interrupt line (OR'd with the pin)
//   0x1000_0020  MTIMECMPH (RW)  high word
//   0x1000_0024  MTIMEH    (R)   high word
// Any address outside these regions raises an access fault in the core.
module riscv_soc #(parameter INIT_FILE = "", parameter BTB_ENTRIES = 16) (
    input         clk,
    input         rst,
    input         ext_irq,
    output        halt,
    output [31:0] exit_code,
    output [15:0] leds
);
    wire [31:0] imem_addr, imem_rdata, if_rdata;
    wire        imem_req, imem_ready, imem_err, fencei;
    wire [31:0] imem_next_addr, d_next_addr;
    wire        d_req, d_we, d_ready;
    wire [31:0] d_addr, d_wdata, d_rdata;
    wire [3:0]  d_be;

    // ---- address decode (word aligned bus address) ----
    wire sel_ram  = (d_addr[31:12] == 20'h00000);
    wire sel_slow = (d_addr[31:12] == 20'h20000);
    wire sel_iram = (d_addr[31:12] == 20'h30000);
    wire sel_mmio = (d_addr[31:8]  == 24'h100000);
    wire [5:0] reg_sel = d_addr[7:2];

    // ---- slow RAM wait-state generator ----
    reg [3:0] waitcfg, wcnt;
    reg       wbusy;
    wire      slow_acc   = d_req & sel_slow;
    wire      slow_ready = (waitcfg == 4'd0) | (wbusy & (wcnt == 4'd0));
    wire      cacheable  = sel_ram | sel_slow;   // devices and instruction RAM go direct
    wire      dc_ready;
`ifdef DCACHE
    assign    d_ready    = cacheable ? dc_ready : 1'b1;
`else
`ifdef DATA_WAIT
    // simulation: data RAM with the same kind of delay as the other buses, for fair comparison
    wire      dw_ready;
    axi_stall #(.SALT(8)) u_data_stall (.clk(clk), .rst(rst),
        .in_valid(d_req & cacheable), .in_ready(dw_ready), .out_valid(), .out_ready(1'b1));
    assign    d_ready    = cacheable ? dw_ready : 1'b1;
`else
    assign    d_ready    = slow_acc ? slow_ready : 1'b1;
`endif
`endif
    always @(posedge clk) begin
        if (rst) begin wbusy <= 0; wcnt <= 0; end
        else if (slow_acc && !slow_ready) begin
            if (!wbusy) begin wbusy <= 1; wcnt <= waitcfg - 4'd1; end
            else        wcnt <= wcnt - 4'd1;
        end else if (slow_acc && slow_ready) wbusy <= 0;
    end

    // ---- instruction fetch ----
    //   default:     core -> instruction RAM
    //   with ICACHE: core -> cache -> AXI4 master -> AXI4 slave -> instruction RAM
    // FETCH_WAIT (simulation) adds random delays on whichever bus leads to the RAM.
    wire [31:0] f_addr;                 // instruction RAM address
`ifdef ICACHE
`ifndef ICACHE_LINES
`define ICACHE_LINES 128
`endif
    wire        c_req, c_ack, c_rvalid, c_rlast;
    wire [31:0] c_addr, c_rdata;
    wire        m_arvalid, m_arready, m_rvalid, m_rready, s_arvalid, s_arready, s_rvalid, s_rready;
    wire [31:0] araddr, rdata;
    wire [7:0]  arlen;
    wire [1:0]  rresp;
    wire        rlast, c_done, c_err;

    icache #(.LINES(`ICACHE_LINES)) u_icache (
        .clk(clk), .rst(rst), .invalidate(fencei),
        .req(imem_req), .addr(imem_addr), .next_addr(imem_next_addr),
        .ready(imem_ready), .rdata(if_rdata), .err(imem_err),
        .mem_req(c_req), .mem_addr(c_addr), .mem_ack(c_ack), .mem_rvalid(c_rvalid),
        .mem_rdata(c_rdata), .mem_rlast(c_rlast), .mem_rerr(rresp[1]));

    // the cache only reads; the write channels are idle until there is a data cache
    axi_master u_axi (
        .clk(clk), .rst(rst),
        .cmd_valid(c_req), .cmd_ready(c_ack), .cmd_we(1'b0), .cmd_addr(c_addr), .cmd_len(8'd3),
        .wd_valid(1'b0), .wd_data(32'b0), .wd_strb(4'b0), .wd_ready(),
        .rd_valid(c_rvalid), .rd_data(c_rdata), .rd_last(c_rlast), .done(c_done), .err(c_err),
        .awvalid(), .awready(1'b0), .awaddr(), .awlen(), .awsize(), .awburst(),
        .wvalid(), .wready(1'b0), .wdata(), .wstrb(), .wlast(),
        .bvalid(1'b0), .bready(), .bresp(2'b00),
        .arvalid(m_arvalid), .arready(m_arready), .araddr(araddr), .arlen(arlen),
        .arsize(), .arburst(),
        .rvalid(m_rvalid), .rready(m_rready), .rdata(rdata), .rresp(rresp), .rlast(rlast));

`ifdef FETCH_WAIT
    axi_stall #(.SALT(1)) u_ar_stall (.clk(clk), .rst(rst),
        .in_valid(m_arvalid), .in_ready(m_arready), .out_valid(s_arvalid), .out_ready(s_arready));
    axi_stall #(.SALT(2)) u_r_stall (.clk(clk), .rst(rst),
        .in_valid(s_rvalid), .in_ready(s_rready), .out_valid(m_rvalid), .out_ready(m_rready));
`else
    assign s_arvalid = m_arvalid, m_arready = s_arready;
    assign m_rvalid  = s_rvalid,  s_rready  = m_rready;
`endif

    axi_mem u_axi_imem (
        .clk(clk), .rst(rst),
        .awvalid(1'b0), .awready(), .awaddr(32'b0), .awlen(8'b0),
        .wvalid(1'b0), .wready(), .wdata(32'b0), .wstrb(4'b0), .wlast(1'b0),
        .bvalid(), .bready(1'b0), .bresp(),
        .arvalid(s_arvalid), .arready(s_arready), .araddr(araddr), .arlen(arlen),
        .rvalid(s_rvalid), .rready(s_rready), .rdata(rdata), .rresp(rresp), .rlast(rlast),
        .mem_addr(f_addr), .mem_rdata(imem_rdata), .mem_we(), .mem_be(), .mem_wdata());
`else
    assign f_addr   = imem_addr;
    assign imem_err = 1'b0;
`ifdef FETCH_WAIT
    fetch_wait u_fetch_wait (
        .clk(clk), .rst(rst), .req(imem_req), .addr(imem_addr),
        .mem_rdata(imem_rdata), .ready(imem_ready), .rdata(if_rdata));
`else
    assign imem_ready = 1'b1;
    assign if_rdata   = imem_rdata;
`endif
`endif

    // ---- RAMs ----
    wire [31:0] ram_rdata, slow_rdata, iram_rdata;
    // data RAM ports: from the core, or with DCACHE from the AXI slave behind the cache
    wire [31:0] r_addr, r_wdata, dc_rdata;
    wire [3:0]  r_be;
    wire        ram_we, slow_we;
`ifdef DCACHE
`ifndef DCACHE_SETS
`define DCACHE_SETS 64
`endif
    wire        dc_cmd_valid, dc_cmd_ready, dc_cmd_we, dc_wd_valid, dc_wd_ready;
    wire        dc_rd_valid, dc_rd_last, dc_done;
    wire [31:0] dc_cmd_addr, dc_wd_data, dc_rd_data;

    // master side (dm_) and slave side (ds_) of the five AXI channels
    wire        dm_awvalid, dm_awready, dm_wvalid, dm_wready, dm_bvalid, dm_bready;
    wire        dm_arvalid, dm_arready, dm_rvalid, dm_rready;
    wire        ds_awvalid, ds_awready, ds_wvalid, ds_wready, ds_bvalid, ds_bready;
    wire        ds_arvalid, ds_arready, ds_rvalid, ds_rready;
    wire [31:0] d_awaddr, d_araddr, d_axi_wdata, d_axi_rdata, dm_addr;
    wire [7:0]  d_awlen, d_arlen;
    wire [3:0]  d_wstrb;
    wire [1:0]  d_bresp, d_rresp;
    wire        d_wlast, d_rlast, dm_we;

    dcache #(.SETS(`DCACHE_SETS)) u_dcache (
        .clk(clk), .rst(rst),
        .req(d_req & cacheable), .we(d_we), .addr(d_addr), .next_addr(d_next_addr),
        .wdata(d_wdata), .be(d_be), .ready(dc_ready), .rdata(dc_rdata),
        .cmd_valid(dc_cmd_valid), .cmd_ready(dc_cmd_ready), .cmd_we(dc_cmd_we),
        .cmd_addr(dc_cmd_addr), .wd_valid(dc_wd_valid), .wd_data(dc_wd_data),
        .wd_ready(dc_wd_ready), .rd_valid(dc_rd_valid), .rd_data(dc_rd_data),
        .rd_last(dc_rd_last), .done(dc_done));

    // bus errors cannot happen here (only mapped addresses are cached) and are not reported
    axi_master u_daxi (
        .clk(clk), .rst(rst),
        .cmd_valid(dc_cmd_valid), .cmd_ready(dc_cmd_ready), .cmd_we(dc_cmd_we),
        .cmd_addr(dc_cmd_addr), .cmd_len(8'd3),
        .wd_valid(dc_wd_valid), .wd_data(dc_wd_data), .wd_strb(4'hF), .wd_ready(dc_wd_ready),
        .rd_valid(dc_rd_valid), .rd_data(dc_rd_data), .rd_last(dc_rd_last),
        .done(dc_done), .err(),
        .awvalid(dm_awvalid), .awready(dm_awready), .awaddr(d_awaddr), .awlen(d_awlen),
        .awsize(), .awburst(),
        .wvalid(dm_wvalid), .wready(dm_wready), .wdata(d_axi_wdata), .wstrb(d_wstrb),
        .wlast(d_wlast), .bvalid(dm_bvalid), .bready(dm_bready), .bresp(d_bresp),
        .arvalid(dm_arvalid), .arready(dm_arready), .araddr(d_araddr), .arlen(d_arlen),
        .arsize(), .arburst(),
        .rvalid(dm_rvalid), .rready(dm_rready), .rdata(d_axi_rdata), .rresp(d_rresp),
        .rlast(d_rlast));

`ifdef FETCH_WAIT
    axi_stall #(.SALT(3)) u_daw_stall (.clk(clk), .rst(rst),
        .in_valid(dm_awvalid), .in_ready(dm_awready), .out_valid(ds_awvalid), .out_ready(ds_awready));
    axi_stall #(.SALT(4)) u_dw_stall (.clk(clk), .rst(rst),
        .in_valid(dm_wvalid), .in_ready(dm_wready), .out_valid(ds_wvalid), .out_ready(ds_wready));
    axi_stall #(.SALT(5)) u_db_stall (.clk(clk), .rst(rst),
        .in_valid(ds_bvalid), .in_ready(ds_bready), .out_valid(dm_bvalid), .out_ready(dm_bready));
    axi_stall #(.SALT(6)) u_dar_stall (.clk(clk), .rst(rst),
        .in_valid(dm_arvalid), .in_ready(dm_arready), .out_valid(ds_arvalid), .out_ready(ds_arready));
    axi_stall #(.SALT(7)) u_dr_stall (.clk(clk), .rst(rst),
        .in_valid(ds_rvalid), .in_ready(ds_rready), .out_valid(dm_rvalid), .out_ready(dm_rready));
`else
    assign ds_awvalid = dm_awvalid, dm_awready = ds_awready;
    assign ds_wvalid  = dm_wvalid,  dm_wready  = ds_wready;
    assign dm_bvalid  = ds_bvalid,  ds_bready  = dm_bready;
    assign ds_arvalid = dm_arvalid, dm_arready = ds_arready;
    assign dm_rvalid  = ds_rvalid,  ds_rready  = dm_rready;
`endif

    // one slave covers both RAMs; address bit 29 selects the slow one
    axi_mem #(.BASE(32'h0), .BYTES(32'h3000_0000)) u_axi_dmem (
        .clk(clk), .rst(rst),
        .awvalid(ds_awvalid), .awready(ds_awready), .awaddr(d_awaddr), .awlen(d_awlen),
        .wvalid(ds_wvalid), .wready(ds_wready), .wdata(d_axi_wdata), .wstrb(d_wstrb),
        .wlast(d_wlast), .bvalid(ds_bvalid), .bready(ds_bready), .bresp(d_bresp),
        .arvalid(ds_arvalid), .arready(ds_arready), .araddr(d_araddr), .arlen(d_arlen),
        .rvalid(ds_rvalid), .rready(ds_rready), .rdata(d_axi_rdata), .rresp(d_rresp),
        .rlast(d_rlast),
        .mem_addr(dm_addr), .mem_rdata(dm_addr[29] ? slow_rdata : ram_rdata),
        .mem_we(dm_we), .mem_be(r_be), .mem_wdata(r_wdata));

    assign r_addr  = dm_addr;
    assign ram_we  = dm_we & ~dm_addr[29];
    assign slow_we = dm_we &  dm_addr[29];
`else
    assign dc_ready = 1'b0;
    assign dc_rdata = 32'b0;
    assign r_addr   = d_addr;
    assign r_be     = d_be;
    assign r_wdata  = d_wdata;
`ifdef DATA_WAIT
    assign ram_we   = d_req & d_we & sel_ram  & d_ready;
    assign slow_we  = d_req & d_we & sel_slow & d_ready;
`else
    assign ram_we   = d_req & d_we & sel_ram;
    assign slow_we  = d_req & d_we & sel_slow & slow_ready;
`endif
`endif
    dmem u_ram  (.clk(clk), .we(ram_we),  .be(r_be), .addr(r_addr), .wdata(r_wdata), .rdata(ram_rdata));
    dmem u_slow (.clk(clk), .we(slow_we), .be(r_be), .addr(r_addr), .wdata(r_wdata), .rdata(slow_rdata));
    imem #(.INIT_FILE(INIT_FILE)) u_imem (
        .clk(clk), .addr(f_addr), .rdata(imem_rdata),
        .d_we(d_req & d_we & sel_iram), .d_be(d_be), .d_addr(d_addr),
        .d_wdata(d_wdata), .d_rdata(iram_rdata));

    // ---- MMIO ----
    wire       mmio_w = d_req & d_we & sel_mmio;
    wire [1:0] lane   = d_be[0] ? 2'd0 : d_be[1] ? 2'd1 : d_be[2] ? 2'd2 : 2'd3;
    wire [31:0] mw    = d_wdata >> {lane, 3'b000};

    reg [63:0] mtime, mtimecmp;
    reg [15:0] led_r;
    reg        msip_r, extirq_r;
    reg [31:0] mmio_rdata;

    assign halt      = mmio_w & (reg_sel == 6'd0);
    reg [31:0] exit_r;
    assign exit_code = exit_r;           // latched at the halt write (stable after the edge)
    always @(posedge clk) if (rst) exit_r <= 32'b0; else if (halt) exit_r <= mw;
    assign leds      = led_r;

    always @(posedge clk) begin
        if (rst) begin
            mtime <= 0; mtimecmp <= {64{1'b1}}; led_r <= 0; waitcfg <= 0; msip_r <= 0; extirq_r <= 0;
        end else begin
            mtime <= mtime + 64'd1;
            if (mmio_w) case (reg_sel)
                6'd2:  mtimecmp[31:0]  <= mw;
                6'd4:  led_r           <= mw[15:0];
                6'd5:  waitcfg         <= mw[3:0];
                6'd6:  msip_r          <= mw[0];
                6'd7:  extirq_r        <= mw[0];
                6'd8:  mtimecmp[63:32] <= mw;
                default: ;
            endcase
        end
    end

`ifndef SYNTHESIS
    always @(posedge clk)
        if (mmio_w && reg_sel == 6'd1) $write("%c", mw[7:0]);
`endif

    always @* begin
        case (reg_sel)
            6'd2:    mmio_rdata = mtimecmp[31:0];
            6'd3:    mmio_rdata = mtime[31:0];
            6'd4:    mmio_rdata = {16'b0, led_r};
            6'd5:    mmio_rdata = {28'b0, waitcfg};
            6'd6:    mmio_rdata = {31'b0, msip_r};
            6'd7:    mmio_rdata = {31'b0, extirq_r};
            6'd8:    mmio_rdata = mtimecmp[63:32];
            6'd9:    mmio_rdata = mtime[63:32];
            default: mmio_rdata = 32'b0;
        endcase
    end

`ifdef DCACHE
    assign d_rdata = cacheable ? dc_rdata :
`else
    assign d_rdata = sel_ram ? ram_rdata : sel_slow ? slow_rdata :
`endif
                     sel_iram ? iram_rdata : sel_mmio ? mmio_rdata : 32'b0;

    riscv_core #(.BTB_ENTRIES(BTB_ENTRIES)) u_core (
        .clk(clk), .rst(rst),
        .imem_req(imem_req), .imem_ready(imem_ready),
        .imem_addr(imem_addr), .imem_rdata(if_rdata), .imem_err(imem_err),
        .imem_next_addr(imem_next_addr), .fencei(fencei),
        .dmem_req(d_req), .dmem_we(d_we), .dmem_addr(d_addr), .dmem_next_addr(d_next_addr), .dmem_wdata(d_wdata),
        .dmem_be(d_be), .dmem_rdata(d_rdata), .dmem_ready(d_ready),
        .irq_timer(mtime >= mtimecmp), .irq_soft(msip_r), .irq_ext(ext_irq | extirq_r),
        .mtime(mtime), .stop(halt),
        .perf_cycles(), .perf_instret(), .perf_stall_lu(), .perf_stall_div(),
        .perf_flushes(), .perf_branches(), .perf_mispred(), .perf_traps(), .perf_stall_mem()
    );
endmodule
