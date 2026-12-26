// Delays one valid/ready channel by a random number of cycles. Simulation only.
// Once valid is let through it stays through until the transfer, as AXI requires.
//   +ifwait=N   each transfer waits 0..N cycles (default 3)
//   +ifseed=S   random seed (default 1)
module axi_stall #(parameter SALT = 0) (
    input  clk,
    input  rst,
    input  in_valid,
    output in_ready,
    output out_valid,
    input  out_ready
);
    integer maxw, seed;
    integer left;

    function integer draw(input integer max);
        draw = (max == 0) ? 0 : {$random(seed)} % (max + 1);
    endfunction

    wire    pass = !rst && (left == 0);

    initial begin
        if (!$value$plusargs("ifwait=%d", maxw)) maxw = 3;
        if (!$value$plusargs("ifseed=%d", seed)) seed = 1;
        seed = seed + 1000 * SALT;
        left = 0;
    end

    assign out_valid = in_valid & pass;
    assign in_ready  = out_ready & pass;

    always @(posedge clk) begin
        if (rst)                        left <= draw(maxw);
        else if (in_valid && left > 0)  left <= left - 1;
        else if (in_valid && out_ready) left <= draw(maxw);
    end
endmodule
