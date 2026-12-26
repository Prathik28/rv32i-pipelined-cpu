// Free inputs for cache_arbiter. The properties are at the end of rtl/cache_arbiter.v, next to
// the state they talk about (Yosys cannot read a submodule's registers from outside).
module f_cache_arbiter (input clk);
    (* anyseq *) reg        rst;
    (* anyseq *) reg        i_valid, d_valid, d_we, d_wd_valid, m_ready, m_wd_ready, m_rvalid, m_done;
    (* anyseq *) reg [31:0] i_addr, d_addr;

    wire        i_ready, i_rvalid, d_ready, d_wd_ready, d_rvalid, d_done;
    wire        m_valid, m_we, m_wd_valid;
    wire [31:0] m_addr;

    cache_arbiter dut (.*);

    reg past = 0;
    initial assume (rst);
    always @(posedge clk) begin
        past <= 1;
        cover (past && !rst && i_rvalid);
        cover (past && !rst && d_done);
    end
endmodule
