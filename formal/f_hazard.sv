// A load-use stall happens exactly when the load's destination (not x0) is read by the instruction behind it.
module f_hazard (input mem_read, input [4:0] rd, rs1, rs2);
    wire stall;
    hazard_unit dut (.idex_mem_read(mem_read), .idex_rd(rd), .id_rs1(rs1), .id_rs2(rs2), .stall(stall));
    wire depends = (rs1 != 0 && rs1 == rd) || (rs2 != 0 && rs2 == rd);
    always @* begin
        assert (stall == (mem_read && depends));
        cover (stall);
    end
endmodule
