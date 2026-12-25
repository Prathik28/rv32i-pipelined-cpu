// Divider: handshake and timing for every operand, the RISC-V special cases for every operand,
// and the quotient / remainder identity for small unsigned operands (full 32-bit is out of reach for the solver).
module f_div #(parameter SMALL = 0) (input clk, input start_in, input [31:0] a, b, input [1:0] op);
    reg rst = 1'b1;
    always @(posedge clk) rst <= 1'b0;

    reg        busy = 1'b0;
    reg [31:0] fa, fb;
    reg [1:0]  fop;
    reg [5:0]  age = 0;
    wire       start = start_in && !busy && !rst;
    wire       active, done;
    wire [31:0] result;
    div_unit dut (.clk(clk), .rst(rst), .en(1'b1), .start(start), .a(a), .b(b), .op(op),
                  .active(active), .done(done), .result(result));

    always @(posedge clk) begin
        if (start) begin busy <= 1'b1; fa <= a; fb <= b; fop <= op; age <= 0; end
        else if (busy) begin age <= age + 1'b1; if (done) busy <= 1'b0; end
    end

    wire by_zero  = (fb == 0);
    wire overflow = !fop[0] && fa == 32'h8000_0000 && fb == 32'hFFFF_FFFF;

    always @* if (start && SMALL) assume (op[0] && a < 64 && b < 64);

    always @(posedge clk) if (!rst) begin
        if (done) assert (busy);                                             // no spurious result
        if (busy && (by_zero || overflow)) assert (done && age == 0);        // special cases answer at once
        if (busy && !(by_zero || overflow)) begin
            assert (done == (age == 32));                                    // normal case: exactly 32 steps
            assert (active == (age < 32));
        end
        if (done && by_zero)  assert (result == (fop[1] ? fa : 32'hFFFF_FFFF));
        if (done && overflow) assert (result == (fop[1] ? 32'b0 : 32'h8000_0000));
        if (SMALL && done && !by_zero) begin
            if (!fop[1]) assert (result[31:6] == 0 && result[5:0] * fb[5:0] <= fa[5:0] && fa[5:0] - result[5:0] * fb[5:0] < fb[5:0]);
            else         assert (result < fb);
        end
        cover (done && !by_zero && !overflow);
    end
endmodule
