// Register file against a one-register reference model: for any address, reads return the last value written,
// including a write happening in the same cycle; x0 always reads zero.
module f_regfile (input clk, input we, input [4:0] waddr, raddr1, raddr2, input [31:0] wdata);
    wire [31:0] rdata1, rdata2;
    regfile dut (.clk(clk), .we(we), .waddr(waddr), .wdata(wdata),
                 .raddr1(raddr1), .raddr2(raddr2), .rdata1(rdata1), .rdata2(rdata2));
    (* anyconst *) wire [4:0] a;
    reg [31:0] model = 32'b0;
    always @(posedge clk) if (we && waddr == a && a != 0) model <= wdata;
    wire [31:0] expect_now = (a == 0) ? 32'b0 : (we && waddr == a) ? wdata : model;
    always @* begin
        if (raddr1 == a) assert (rdata1 == expect_now);
        if (raddr2 == a) assert (rdata2 == expect_now);
    end
endmodule
