// Forwarding must pick the youngest instruction still in flight that writes the register being read.
module f_forwarding (input [4:0] rs1, rs2, exmem_rd, memwb_rd, input exmem_we, memwb_we);
    wire [1:0] fwd_a, fwd_b;
    forwarding_unit dut (.idex_rs1(rs1), .idex_rs2(rs2), .exmem_rd(exmem_rd), .exmem_reg_write(exmem_we),
                         .memwb_rd(memwb_rd), .memwb_reg_write(memwb_we), .fwd_a(fwd_a), .fwd_b(fwd_b));

    // reference: apply the writes oldest first to one symbolic register and see who wrote it last
    function automatic [1:0] youngest(input [4:0] rs);
        youngest = 2'b00;
        if (rs != 0) begin
            if (memwb_we && memwb_rd == rs) youngest = 2'b01;
            if (exmem_we && exmem_rd == rs) youngest = 2'b10;
        end
    endfunction

    always @* begin
        assert (fwd_a == youngest(rs1));
        assert (fwd_b == youngest(rs2));
        cover (fwd_a == 2'b10 && fwd_b == 2'b01);
    end
endmodule
