// AXI4 slave in front of a word-wide memory with combinational read. Serves one INCR burst of
// 32-bit words at a time. Addresses outside BASE..BASE+BYTES-1 answer with DECERR and are not
// written. In simulation, +ierr=<hex address> makes reads of one word answer SLVERR.
module axi_mem #(parameter [31:0] BASE = 32'h0, parameter [31:0] BYTES = 32'h1000) (
    input             clk,
    input             rst,
    input             awvalid,
    output            awready,
    input      [31:0] awaddr,
    input      [7:0]  awlen,
    input             wvalid,
    output            wready,
    input      [31:0] wdata,
    input      [3:0]  wstrb,
    input             wlast,
    output            bvalid,
    input             bready,
    output     [1:0]  bresp,
    input             arvalid,
    output            arready,
    input      [31:0] araddr,
    input      [7:0]  arlen,
    output reg        rvalid,
    input             rready,
    output reg [31:0] rdata,
    output reg [1:0]  rresp,
    output reg        rlast,
    // memory port
    output     [31:0] mem_addr,
    input      [31:0] mem_rdata,
    output            mem_we,
    output     [3:0]  mem_be,
    output     [31:0] mem_wdata
);
    localparam IDLE = 2'd0, READ = 2'd1, WRITE = 2'd2, RESP = 2'd3;

    reg [1:0]  state;
    reg [31:0] addr;
    reg [7:0]  left;              // beats still to send after this one
    reg        all_sent, wr_err;

    wire in_range = (addr - BASE) < BYTES;

    wire bad_word;
`ifndef SYNTHESIS
    reg [31:0] ierr;
    initial if (!$value$plusargs("ierr=%h", ierr)) ierr = 32'hFFFFFFFF;
    assign bad_word = (addr == ierr);
`else
    assign bad_word = 1'b0;
`endif

    assign arready = (state == IDLE) & ~rst;
    assign awready = (state == IDLE) & ~rst & ~arvalid;     // reads first
    assign wready  = (state == WRITE);
    assign bvalid  = (state == RESP);
    assign bresp   = wr_err ? 2'b11 : 2'b00;

    assign mem_addr  = addr;
    assign mem_we    = wvalid & wready & in_range;
    assign mem_be    = wstrb;
    assign mem_wdata = wdata;

    // read data is registered, so it holds still while the master is not ready
    wire load = (state == READ) & ~all_sent & (~rvalid | rready);

    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE; addr <= 32'b0; left <= 8'b0; all_sent <= 1'b0; wr_err <= 1'b0;
            rvalid <= 1'b0; rdata <= 32'b0; rresp <= 2'b00; rlast <= 1'b0;
        end else case (state)
            IDLE: if (arvalid) begin
                state <= READ; addr <= araddr; left <= arlen; all_sent <= 1'b0;
            end else if (awvalid) begin
                state <= WRITE; addr <= awaddr; wr_err <= 1'b0;
            end
            READ: begin
                if (load) begin
                    rvalid   <= 1'b1;
                    rdata    <= mem_rdata;
                    rresp    <= !in_range ? 2'b11 : bad_word ? 2'b10 : 2'b00;
                    rlast    <= (left == 8'd0);
                    all_sent <= (left == 8'd0);
                    left     <= left - 8'd1;
                    addr     <= addr + 32'd4;
                end else if (rready) begin
                    rvalid <= 1'b0;
                end
                if (rvalid & rready & rlast) state <= IDLE;
            end
            WRITE: if (wvalid) begin
                wr_err <= wr_err | ~in_range;
                addr   <= addr + 32'd4;
                if (wlast) state <= RESP;
            end
            RESP: if (bready) state <= IDLE;
        endcase
    end
endmodule
