// Data cache: 2-way set associative, write-back, write-allocate, LRU. SETS sets of two 4-word
// lines (2 KiB by default).
//
// Core side:   a word access completes when req & ready. The core gives the address it expects
//              to use next (next_addr), so the arrays can be read on the clock edge; a wrong
//              guess costs one cycle.
// Memory side: commands for axi_master, 4-word bursts. A miss on a dirty line writes that line
//              back before reading the new one.
// Only cacheable addresses may be sent here. There is one master of this memory, so nothing
// ever has to be invalidated.
module dcache #(parameter SETS = 64) (
    input             clk,
    input             rst,
    // core
    input             req,
    input             we,
    input      [31:0] addr,
    input      [31:0] next_addr,
    input      [31:0] wdata,
    input      [3:0]  be,
    output            ready,
    output     [31:0] rdata,
    // AXI master
    output            cmd_valid,
    input             cmd_ready,
    output            cmd_we,
    output     [31:0] cmd_addr,
    output            wd_valid,
    output     [31:0] wd_data,
    input             wd_ready,
    input             rd_valid,
    input      [31:0] rd_data,
    input             rd_last,
    input             done
);
    localparam IW = $clog2(SETS);       // index bits
    localparam TW = 32 - 4 - IW;        // tag bits
    localparam IDLE = 2'd0, WBACK = 2'd1, FILL = 2'd2;

    reg [31:0]     data0 [0:SETS*4-1], data1 [0:SETS*4-1];
    reg [TW-1:0]   tag0  [0:SETS-1],   tag1  [0:SETS-1];
    reg [SETS-1:0] valid0, valid1, dirty0, dirty1;
    reg [SETS-1:0] lru;                 // way to replace next

    reg [1:0]  state;
    reg [27:0] line;                    // address bits [31:4] of the line being fetched
    reg        way;                     // way being replaced
    reg [TW-1:0] old_tag;               // tag of the line being written back
    reg        sent;                    // the command has been accepted
    reg [2:0]  cnt;                     // words moved
    reg        wb_loaded;               // the array outputs hold word cnt of the victim

    wire [IW-1:0] set     = addr[4+IW-1:4];
    wire [TW-1:0] tag     = addr[31:4+IW];
    wire [IW-1:0] m_set   = line[IW-1:0];

    // ---- array read (registered) ----
    wire wb_beat = wd_valid & wd_ready;
    wire [2:0] cnt_next = cnt + {2'b0, wb_beat};
    wire [IW+1:0] raddr = (state == WBACK) ? {m_set, cnt_next[1:0]} : next_addr[4+IW-1:2];

    reg [31:0]   q0, q1;
    reg [TW-1:0] qt0, qt1;
    reg [29:0]   q_word;
    reg          q_ok;                  // read in a cycle in which nothing was written

    wire hit0, hit1, store_hit;
    wire fill_word = (state == FILL) & rd_valid;

    always @(posedge clk) begin
        q0     <= data0[raddr];
        q1     <= data1[raddr];
        qt0    <= tag0[next_addr[4+IW-1:4]];
        qt1    <= tag1[next_addr[4+IW-1:4]];
        q_word <= next_addr[31:2];
        q_ok   <= ~rst & (state == IDLE) & ~store_hit;
    end

    // ---- lookup ----
    wire looked_up = req & (state == IDLE) & q_ok & (q_word == addr[31:2]);
    assign hit0 = looked_up & valid0[set] & (qt0 == tag);
    assign hit1 = looked_up & valid1[set] & (qt1 == tag);
    wire miss = looked_up & ~hit0 & ~hit1;

    assign ready     = hit0 | hit1;
    assign rdata     = hit1 ? q1 : q0;
    assign store_hit = ready & we;

    wire victim       = !valid0[set] ? 1'b0 : !valid1[set] ? 1'b1 : lru[set];
    wire victim_dirty = victim ? (valid1[set] & dirty1[set]) : (valid0[set] & dirty0[set]);

    // ---- array write: a store that hits, or a word of a refill ----
    wire [IW+1:0] waddr = fill_word ? {m_set, cnt[1:0]} : addr[4+IW-1:2];
    wire [31:0]   win   = fill_word ? rd_data : wdata;
    wire [3:0]    wbe   = fill_word ? 4'b1111 : be;
    wire          w0    = fill_word ? ~way : (hit0 & we);
    wire          w1    = fill_word ?  way : (hit1 & we);

    always @(posedge clk) if (w0) begin
        if (wbe[0]) data0[waddr][7:0]   <= win[7:0];
        if (wbe[1]) data0[waddr][15:8]  <= win[15:8];
        if (wbe[2]) data0[waddr][23:16] <= win[23:16];
        if (wbe[3]) data0[waddr][31:24] <= win[31:24];
    end
    always @(posedge clk) if (w1) begin
        if (wbe[0]) data1[waddr][7:0]   <= win[7:0];
        if (wbe[1]) data1[waddr][15:8]  <= win[15:8];
        if (wbe[2]) data1[waddr][23:16] <= win[23:16];
        if (wbe[3]) data1[waddr][31:24] <= win[31:24];
    end

    wire fill_last = fill_word & rd_last;
    always @(posedge clk) if (fill_last & ~way) tag0[m_set] <= line[27:IW];
    always @(posedge clk) if (fill_last &  way) tag1[m_set] <= line[27:IW];

    // ---- memory side ----
    assign cmd_valid = (state != IDLE) & ~sent;
    assign cmd_we    = (state == WBACK);
    assign cmd_addr  = (state == WBACK) ? {old_tag, m_set, 4'b0000} : {line, 4'b0000};
    assign wd_valid  = (state == WBACK) & wb_loaded & ~cnt[2];
    assign wd_data   = way ? q1 : q0;

    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE; line <= 28'b0; way <= 1'b0; old_tag <= {TW{1'b0}};
            sent <= 1'b0; cnt <= 3'd0; wb_loaded <= 1'b0;
            valid0 <= {SETS{1'b0}}; valid1 <= {SETS{1'b0}};
            dirty0 <= {SETS{1'b0}}; dirty1 <= {SETS{1'b0}}; lru <= {SETS{1'b0}};
        end else begin
            if (ready)         lru[set] <= hit0;          // replace the other way next
            if (hit0 & we)     dirty0[set] <= 1'b1;
            if (hit1 & we)     dirty1[set] <= 1'b1;
            case (state)
                IDLE: if (miss) begin
                    line <= addr[31:4]; way <= victim; old_tag <= victim ? qt1 : qt0;
                    sent <= 1'b0; cnt <= 3'd0; wb_loaded <= 1'b0;
                    state <= victim_dirty ? WBACK : FILL;
                    // not valid again until the refill has finished
                    if (victim) begin valid1[set] <= 1'b0; dirty1[set] <= 1'b0; end
                    else        begin valid0[set] <= 1'b0; dirty0[set] <= 1'b0; end
                end
                WBACK: begin
                    wb_loaded <= 1'b1;
                    if (cmd_valid & cmd_ready) sent <= 1'b1;
                    cnt <= cnt_next;
                    if (done) begin state <= FILL; sent <= 1'b0; cnt <= 3'd0; end
                end
                FILL: begin
                    if (cmd_valid & cmd_ready) sent <= 1'b1;
                    if (fill_word) cnt <= cnt + 3'd1;
                    if (fill_last) begin
                        state <= IDLE;
                        if (way) valid1[m_set] <= 1'b1;
                        else     valid0[m_set] <= 1'b1;
                    end
                end
                default: state <= IDLE;
            endcase
        end
    end

`ifndef SYNTHESIS
    integer n_access = 0, n_miss = 0, n_wback = 0;     // printed by the testbench
    always @(posedge clk) if (!rst) begin
        if (ready)                n_access <= n_access + 1;
        if (miss)                 n_miss   <= n_miss + 1;
        if (miss && victim_dirty) n_wback  <= n_wback + 1;
    end
`endif
endmodule
