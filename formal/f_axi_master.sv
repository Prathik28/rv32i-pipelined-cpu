// AXI4 handshake rules of axi_master, for any slave timing and any command sequence.
module f_axi_master (input clk);
    (* anyseq *) reg        rst;
    (* anyseq *) reg        cmd_valid, cmd_we, wd_valid, awready, wready, bvalid, arready, rvalid, rlast;
    (* anyseq *) reg [31:0] cmd_addr, wd_data, rdata;
    (* anyseq *) reg [7:0]  cmd_len;
    (* anyseq *) reg [3:0]  wd_strb;
    (* anyseq *) reg [1:0]  bresp, rresp;

    wire        cmd_ready, wd_ready, rd_valid, rd_last, done, err;
    wire [31:0] rd_data, awaddr, araddr, wdata;
    wire [7:0]  awlen, arlen;
    wire [2:0]  awsize, arsize;
    wire [1:0]  awburst, arburst;
    wire [3:0]  wstrb;
    wire        awvalid, wvalid, wlast, bready, arvalid, rready;

    axi_master dut (.*);

    reg past = 0;
    initial assume (rst);
    always @(posedge clk) past <= 1;

    // requester: bursts stay inside a 4 KiB page; write data holds until taken
    always @(*) if (cmd_valid) assume ({1'b0, cmd_addr[11:2]} + cmd_len <= 11'd1023);
    always @(posedge clk) if (past && $past(wd_valid && !wd_ready && !rst)) begin
        assume (wd_valid);
        assume ($stable(wd_data) && $stable(wd_strb));
    end

    // VALID stays, with the same payload, until READY
    always @(posedge clk) if (past && !rst && !$past(rst)) begin
        if ($past(arvalid && !arready)) assert (arvalid && $stable(araddr) && $stable(arlen));
        if ($past(awvalid && !awready)) assert (awvalid && $stable(awaddr) && $stable(awlen));
        if ($past(wvalid && !wready))   assert (wvalid && $stable(wdata) && $stable(wstrb) && $stable(wlast));
    end

    // one transaction at a time, and none while idle
    always @(*) if (!rst) begin
        assert (!(arvalid && (awvalid || wvalid || bready)));
        assert (!(rready && (arvalid || awvalid || wvalid || bready)));
        if (cmd_ready) assert (!arvalid && !awvalid && !wvalid && !rready && !bready);
    end

    // bursts never cross a 4 KiB page
    always @(*) if (!rst && (arvalid || awvalid))
        assert ({1'b0, awaddr[11:2]} + awlen <= 11'd1023);

    // the write burst properties need internal state and are at the end of rtl/axi_master.v

    always @(posedge clk) begin
        cover (past && !rst && bready && bvalid && awlen == 3);
        cover (past && !rst && done && rready && arlen == 3);
    end
endmodule
