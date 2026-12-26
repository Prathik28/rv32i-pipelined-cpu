// Direct-mapped instruction cache: LINES lines of 4 words (2 KiB by default).
//
// Tag and data arrays are read on the clock edge, so they map to block RAM / SRAM. The core
// gives the address it will ask for next (next_addr); it is read now and is ready to compare
// when the core asks. If that guess is wrong the only cost is one cycle: ready stays low and
// the right address is read.
//
// Core side:   a fetch completes when req & ready; err = 1 means the memory refused it.
// Memory side: asks for one line (mem_req until mem_ack), then receives its 4 words, the last
//              one marked by mem_rlast. A line with a failed word is not kept.
// invalidate (FENCE.I) empties the cache, including a line that is being filled.
module icache #(parameter LINES = 128) (
    input         clk,
    input         rst,
    input         invalidate,
    // core
    input         req,
    input  [31:0] addr,
    input  [31:0] next_addr,
    output        ready,
    output [31:0] rdata,
    output        err,
    // memory
    output        mem_req,
    output [31:0] mem_addr,
    input         mem_ack,
    input         mem_rvalid,
    input  [31:0] mem_rdata,
    input         mem_rlast,
    input         mem_rerr
);
    localparam IW = $clog2(LINES);      // index bits
    localparam TW = 32 - 4 - IW;        // tag bits

    reg [31:0]      data [0:LINES*4-1];
    reg [TW-1:0]    tags [0:LINES-1];
    reg [LINES-1:0] valid;

    wire [IW-1:0] index = addr[4+IW-1:4];
    wire [TW-1:0] tag   = addr[31:4+IW];

    // ---- array read (registered) ----
    reg [31:0]   q_data;
    reg [TW-1:0] q_tag;
    reg [29:0]   q_word;                // word address the outputs belong to
    reg          q_ok;                  // read while no write was going on

    reg          filling, poisoned;
    reg [27:0]   fill_line;             // address bits [31:4] of the line being filled
    reg [1:0]    fill_cnt;
    wire [IW-1:0] fill_index = fill_line[IW-1:0];

    always @(posedge clk) begin
        q_data <= data[next_addr[4+IW-1:2]];
        q_tag  <= tags[next_addr[4+IW-1:4]];
        q_word <= next_addr[31:2];
        q_ok   <= ~rst & ~filling;
    end

    // a failed refill is reported to the fetch that caused it, and remembered only while the
    // core stays in that line
    reg        sent, fill_bad, err_valid;
    reg [27:0] err_line;
    wire       err_hit = req & ~filling & err_valid & (addr[31:4] == err_line);

    wire looked_up = req & ~filling & q_ok & (q_word == addr[31:2]);
    wire hit       = looked_up & valid[index] & (q_tag == tag);
    wire miss      = looked_up & ~hit & ~err_hit;

    assign ready = hit | err_hit;
    assign err   = err_hit;
    assign rdata = q_data;

    // ---- refill ----
    assign mem_req  = filling & ~sent;
    assign mem_addr = {fill_line, 4'b0000};

    wire fill_word = filling & mem_rvalid;
    wire fill_last = fill_word & mem_rlast;
    wire bad       = fill_bad | mem_rerr;

    always @(posedge clk) if (fill_word) data[{fill_index, fill_cnt}] <= mem_rdata;
    always @(posedge clk) if (fill_last) tags[fill_index] <= fill_line[27:IW];

    always @(posedge clk) begin
        if (rst) begin
            filling <= 1'b0; poisoned <= 1'b0; fill_line <= 28'b0; fill_cnt <= 2'b0;
            sent <= 1'b0; fill_bad <= 1'b0; err_valid <= 1'b0; err_line <= 28'b0;
            valid <= {LINES{1'b0}};
        end else begin
            if (req && addr[31:4] != err_line) err_valid <= 1'b0;
            if (miss) begin
                filling <= 1'b1; poisoned <= 1'b0; fill_line <= addr[31:4]; fill_cnt <= 2'b0;
                sent <= 1'b0; fill_bad <= 1'b0; err_valid <= 1'b0;
                valid[index] <= 1'b0;          // the line is partly overwritten from now on
            end
            if (mem_req && mem_ack) sent <= 1'b1;
            if (fill_word) begin
                fill_cnt <= fill_cnt + 2'd1;
                fill_bad <= bad;
            end
            if (fill_last) begin
                filling <= 1'b0;
                valid[fill_index] <= ~poisoned & ~bad;
                err_valid <= ~poisoned & bad;
                err_line  <= fill_line;
            end
            if (invalidate) begin              // last, so that it wins
                valid     <= {LINES{1'b0}};
                poisoned  <= 1'b1;
                err_valid <= 1'b0;
            end
        end
    end

`ifndef SYNTHESIS
    integer n_fetch = 0, n_miss = 0;    // for the hit rate printed by the testbench
    always @(posedge clk) if (!rst) begin
        if (req & ready) n_fetch <= n_fetch + 1;
        if (miss)        n_miss  <= n_miss + 1;
    end
`endif
endmodule
