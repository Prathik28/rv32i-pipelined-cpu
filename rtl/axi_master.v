// AXI4 master for one INCR burst of 32-bit words at a time, read or write.
// The requester must keep a burst inside one 4 KiB page, and must hold wd_valid, wd_data and
// wd_strb until wd_ready. There is a single transaction ID, so the ID signals are left out.
module axi_master (
    input             clk,
    input             rst,
    // command: cmd_len = number of beats - 1
    input             cmd_valid,
    output            cmd_ready,
    input             cmd_we,
    input      [31:0] cmd_addr,
    input      [7:0]  cmd_len,
    // write data
    input             wd_valid,
    input      [31:0] wd_data,
    input      [3:0]  wd_strb,
    output            wd_ready,
    // read data
    output            rd_valid,
    output     [31:0] rd_data,
    output            rd_last,
    // done is high for one cycle when a burst ends; err says any beat or the response failed
    output            done,
    output            err,
    // AXI4
    output            awvalid,
    input             awready,
    output reg [31:0] awaddr,
    output reg [7:0]  awlen,
    output     [2:0]  awsize,
    output     [1:0]  awburst,
    output            wvalid,
    input             wready,
    output     [31:0] wdata,
    output     [3:0]  wstrb,
    output            wlast,
    input             bvalid,
    output            bready,
    input      [1:0]  bresp,
    output            arvalid,
    input             arready,
    output     [31:0] araddr,
    output     [7:0]  arlen,
    output     [2:0]  arsize,
    output     [1:0]  arburst,
    input             rvalid,
    output            rready,
    input      [31:0] rdata,
    input      [1:0]  rresp,
    input             rlast
);
    localparam IDLE = 3'd0, RADDR = 3'd1, RDATA = 3'd2, WRITE = 3'd3, WRESP = 3'd4;

    reg [2:0] state;
    reg       aw_done, w_done, rd_err;
    reg [7:0] beat;

    assign cmd_ready = (state == IDLE) & ~rst;

    // the read and write address channels never run together, so they share the registers
    assign araddr  = awaddr;
    assign arlen   = awlen;
    assign awsize  = 3'd2;          // 4 bytes per beat
    assign arsize  = 3'd2;
    assign awburst = 2'b01;         // INCR
    assign arburst = 2'b01;

    assign arvalid = (state == RADDR);
    assign rready  = (state == RDATA);
    assign awvalid = (state == WRITE) & ~aw_done;
    assign wvalid  = (state == WRITE) & ~w_done & wd_valid;    // does not depend on wready
    assign wdata   = wd_data;
    assign wstrb   = wd_strb;
    assign wlast   = (beat == awlen);
    assign wd_ready = (state == WRITE) & ~w_done & wready;
    assign bready  = (state == WRESP);

    assign rd_valid = rready & rvalid;
    assign rd_data  = rdata;
    assign rd_last  = rlast;

    assign done = (rd_valid & rlast) | (bready & bvalid);
    assign err  = bready ? bresp[1] : (rd_err | rresp[1]);

    wire aw_fire = awvalid & awready;
    wire w_fire  = wvalid & wready;
    wire w_end   = w_fire & wlast;

    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE; awaddr <= 32'b0; awlen <= 8'b0;
            aw_done <= 1'b0; w_done <= 1'b0; rd_err <= 1'b0; beat <= 8'b0;
        end else case (state)
            IDLE: if (cmd_valid) begin
                state   <= cmd_we ? WRITE : RADDR;
                awaddr  <= {cmd_addr[31:2], 2'b00};
                awlen   <= cmd_len;
                aw_done <= 1'b0; w_done <= 1'b0; rd_err <= 1'b0; beat <= 8'b0;
            end
            RADDR: if (arready) state <= RDATA;
            RDATA: if (rvalid) begin
                rd_err <= rd_err | rresp[1];
                if (rlast) state <= IDLE;
            end
            WRITE: begin
                if (aw_fire) aw_done <= 1'b1;
                if (w_fire)  beat <= beat + 8'd1;
                if (w_end)   w_done <= 1'b1;
                if ((aw_done | aw_fire) & (w_done | w_end)) state <= WRESP;
            end
            WRESP: if (bvalid) state <= IDLE;
            default: state <= IDLE;
        endcase
    end

`ifdef FORMAL
    // Write burst: exactly awlen+1 beats, WLAST on the final one, and the response is awaited
    // only after the address and all the data. `sent` counts beats independently of `beat`.
    reg [8:0] sent = 0;
    always @(posedge clk) begin
        if (rst || (cmd_valid && cmd_ready)) sent <= 0;
        else if (wvalid && wready)           sent <= sent + 9'd1;
    end
    always @(*) if (!rst) begin
        if (state == WRITE && !w_done) assert (sent == beat && beat <= awlen);
        if (state == WRITE && w_done)  assert (sent == awlen + 9'd1);
        if (wvalid)                    assert (wlast == (sent == awlen));
        if (state == WRESP)            assert (sent == awlen + 9'd1);
        assert (state <= WRESP);
    end
`endif
endmodule
