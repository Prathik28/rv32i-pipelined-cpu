// Lets the two caches share one axi_master. A command is granted when the master is free, the
// data cache first; the owner keeps the master until done, and only the owner sees data.
// The data side cannot shut out instruction fetch: with a fetch waiting, the pipeline runs out
// of new loads and stores.
//
// Instruction addresses are mapped to where the instruction RAM sits on the data bus
// (0x3000_0000); anything outside the 4 KiB that can be fetched is sent to an unmapped address.
module cache_arbiter (
    input         clk,
    input         rst,
    // instruction cache (reads only)
    input         i_valid,
    output        i_ready,
    input  [31:0] i_addr,
    output        i_rvalid,
    // data cache
    input         d_valid,
    output        d_ready,
    input         d_we,
    input  [31:0] d_addr,
    input         d_wd_valid,
    output        d_wd_ready,
    output        d_rvalid,
    output        d_done,
    // axi_master
    output        m_valid,
    input         m_ready,
    output        m_we,
    output [31:0] m_addr,
    output        m_wd_valid,
    input         m_wd_ready,
    input         m_rvalid,
    input         m_done
);
    reg busy, owner_d;

    wire pick_d = d_valid;
    wire [31:0] i_mapped = (i_addr[31:12] == 20'b0) ? {20'h30000, i_addr[11:0]}
                                                   : {20'hFFFFF, i_addr[11:0]};

    assign m_valid = ~busy & (d_valid | i_valid);
    assign m_we    = pick_d & d_we;
    assign m_addr  = pick_d ? d_addr : i_mapped;
    assign d_ready = ~busy & pick_d & m_ready;
    assign i_ready = ~busy & ~pick_d & m_ready;

    assign i_rvalid   = busy & ~owner_d & m_rvalid;
    assign d_rvalid   = busy &  owner_d & m_rvalid;
    assign m_wd_valid = busy &  owner_d & d_wd_valid;
    assign d_wd_ready = busy &  owner_d & m_wd_ready;
    assign d_done     = busy &  owner_d & m_done;

    always @(posedge clk) begin
        if (rst) begin
            busy <= 1'b0; owner_d <= 1'b0;
        end else if (m_valid & m_ready) begin
            busy <= 1'b1; owner_d <= pick_d;
        end else if (m_done) begin
            busy <= 1'b0;
        end
    end

`ifdef FORMAL
    // one owner at a time, and everything that comes back goes to the cache that was granted.
    // `taken` records the grants independently of `busy`.
    reg taken = 0, taken_d = 0;
    always @(posedge clk) begin
        if (rst)                    taken <= 0;
        else if (d_valid & d_ready) begin taken <= 1; taken_d <= 1; end
        else if (i_valid & i_ready) begin taken <= 1; taken_d <= 0; end
        else if (m_done)            taken <= 0;
    end

    always @(*) if (!taken) assume (!m_done);     // the master only finishes what it was given

    always @(*) if (!rst) begin
        assert (busy == taken && (!taken || owner_d == taken_d));
        assert (!(i_ready && d_ready));
        assert (!(i_rvalid && d_rvalid));
        if (i_ready || d_ready)               assert (!taken && m_ready);
        if (i_rvalid)                         assert (taken && !taken_d);
        if (d_rvalid || d_wd_ready || d_done) assert (taken && taken_d);
        if (m_wd_valid)                       assert (taken && taken_d && d_wd_valid);
        if (m_valid && d_valid)               assert (m_addr == d_addr && m_we == d_we);
        if (m_valid && !d_valid) begin
            assert (!m_we);
            assert (m_addr[31:12] == (i_addr[31:12] == 0 ? 20'h30000 : 20'hFFFFF));
            assert (m_addr[11:0] == i_addr[11:0]);
        end
    end
`endif
endmodule
