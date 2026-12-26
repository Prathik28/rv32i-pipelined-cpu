// Functional coverage of the two caches and their bus, in the full SoC (needs -DICACHE -DDCACHE).
// Each bin counts the cycles in which a situation occurred; the testbench prints the counts and
// sw/run_soc.py adds them over all tests and fails if a bin was never hit.
// Included inside tb_riscv. (Icarus Verilog has no covergroups, hence plain counters.)
`define IC   dut.u_icache
`define DC   dut.u_dcache
`define CORE dut.u_core
`define BUS  dut.u_bus
`define ARB  dut.u_bus.u_arb
    integer cov_i_hit = 0;
    integer cov_i_miss = 0;
    integer cov_i_refill_error = 0;
    integer cov_i_fencei = 0;
    integer cov_i_fencei_during_refill = 0;
    integer cov_i_redirect_during_refill = 0;
    integer cov_i_fetch_while_frozen = 0;
    integer cov_d_load_hit_way0 = 0;
    integer cov_d_load_hit_way1 = 0;
    integer cov_d_store_hit_way0 = 0;
    integer cov_d_store_hit_way1 = 0;
    integer cov_d_load_miss = 0;
    integer cov_d_store_miss = 0;
    integer cov_d_fill_empty_way = 0;
    integer cov_d_evict_clean = 0;
    integer cov_d_evict_dirty = 0;
    integer cov_d_store_byte = 0;
    integer cov_d_store_half = 0;
    integer cov_d_store_word = 0;
    integer cov_d_misaligned_second_word = 0;
    integer cov_d_atomic_hit = 0;
    integer cov_d_atomic_miss = 0;
    integer cov_mmio_access = 0;
    integer cov_bus_both_ask_at_once = 0;
    integer cov_bus_fetch_waits_for_data = 0;
    integer cov_bus_data_waits_for_fetch = 0;
    integer cov_axi_ar_stalled = 0;
    integer cov_axi_r_stalled = 0;
    integer cov_axi_aw_stalled = 0;
    integer cov_axi_w_stalled = 0;
    integer cov_axi_b_stalled = 0;
    integer cov_trap_during_i_refill = 0;

    always @(posedge clk) if (!rst) begin
        if (`IC.hit) cov_i_hit <= cov_i_hit + 1;
        if (`IC.miss) cov_i_miss <= cov_i_miss + 1;
        if (`IC.err_hit) cov_i_refill_error <= cov_i_refill_error + 1;
        if (`IC.invalidate) cov_i_fencei <= cov_i_fencei + 1;
        if (`IC.invalidate && `IC.filling) cov_i_fencei_during_refill <= cov_i_fencei_during_refill + 1;
        if (`CORE.redirect && !`CORE.mem_hold && !`CORE.imem_ready && `IC.filling) cov_i_redirect_during_refill <= cov_i_redirect_during_refill + 1;
        if (`CORE.fetch_done && `CORE.mem_hold) cov_i_fetch_while_frozen <= cov_i_fetch_while_frozen + 1;
        if (`DC.hit0 && !`DC.we) cov_d_load_hit_way0 <= cov_d_load_hit_way0 + 1;
        if (`DC.hit1 && !`DC.we) cov_d_load_hit_way1 <= cov_d_load_hit_way1 + 1;
        if (`DC.hit0 && `DC.we) cov_d_store_hit_way0 <= cov_d_store_hit_way0 + 1;
        if (`DC.hit1 && `DC.we) cov_d_store_hit_way1 <= cov_d_store_hit_way1 + 1;
        if (`DC.miss && !`DC.we) cov_d_load_miss <= cov_d_load_miss + 1;
        if (`DC.miss && `DC.we) cov_d_store_miss <= cov_d_store_miss + 1;
        if (`DC.miss && !(`DC.victim ? `DC.valid1[`DC.set] : `DC.valid0[`DC.set])) cov_d_fill_empty_way <= cov_d_fill_empty_way + 1;
        if (`DC.miss && !`DC.victim_dirty && (`DC.victim ? `DC.valid1[`DC.set] : `DC.valid0[`DC.set])) cov_d_evict_clean <= cov_d_evict_clean + 1;
        if (`DC.miss && `DC.victim_dirty) cov_d_evict_dirty <= cov_d_evict_dirty + 1;
        if (`DC.store_hit && (`DC.be == 4'b0001 || `DC.be == 4'b0010 || `DC.be == 4'b0100 || `DC.be == 4'b1000)) cov_d_store_byte <= cov_d_store_byte + 1;
        if (`DC.store_hit && (`DC.be == 4'b0011 || `DC.be == 4'b1100)) cov_d_store_half <= cov_d_store_half + 1;
        if (`DC.store_hit && `DC.be == 4'b1111) cov_d_store_word <= cov_d_store_word + 1;
        if (`DC.ready && `CORE.crossing && `CORE.mphase) cov_d_misaligned_second_word <= cov_d_misaligned_second_word + 1;
        if (`DC.ready && `CORE.exmem_amo) cov_d_atomic_hit <= cov_d_atomic_hit + 1;
        if (`DC.miss && `CORE.exmem_amo) cov_d_atomic_miss <= cov_d_atomic_miss + 1;
        if (dut.d_req && dut.sel_mmio) cov_mmio_access <= cov_mmio_access + 1;
        if (`ARB.i_valid && `ARB.d_valid && !`ARB.busy) cov_bus_both_ask_at_once <= cov_bus_both_ask_at_once + 1;
        if (`ARB.i_valid && `ARB.busy && `ARB.owner_d) cov_bus_fetch_waits_for_data <= cov_bus_fetch_waits_for_data + 1;
        if (`ARB.d_valid && `ARB.busy && !`ARB.owner_d) cov_bus_data_waits_for_fetch <= cov_bus_data_waits_for_fetch + 1;
        if (`BUS.m_arvalid && !`BUS.m_arready) cov_axi_ar_stalled <= cov_axi_ar_stalled + 1;
        if (`BUS.s_rvalid && !`BUS.s_rready) cov_axi_r_stalled <= cov_axi_r_stalled + 1;
        if (`BUS.m_awvalid && !`BUS.m_awready) cov_axi_aw_stalled <= cov_axi_aw_stalled + 1;
        if (`BUS.m_wvalid && !`BUS.m_wready) cov_axi_w_stalled <= cov_axi_w_stalled + 1;
        if (`BUS.s_bvalid && !`BUS.s_bready) cov_axi_b_stalled <= cov_axi_b_stalled + 1;
        if (`CORE.trap_take && `IC.filling) cov_trap_during_i_refill <= cov_trap_during_i_refill + 1;
    end

    task report_coverage;
        begin
            $display("COV i_hit %0d", cov_i_hit);
            $display("COV i_miss %0d", cov_i_miss);
            $display("COV i_refill_error %0d", cov_i_refill_error);
            $display("COV i_fencei %0d", cov_i_fencei);
            $display("COV i_fencei_during_refill %0d", cov_i_fencei_during_refill);
            $display("COV i_redirect_during_refill %0d", cov_i_redirect_during_refill);
            $display("COV i_fetch_while_frozen %0d", cov_i_fetch_while_frozen);
            $display("COV d_load_hit_way0 %0d", cov_d_load_hit_way0);
            $display("COV d_load_hit_way1 %0d", cov_d_load_hit_way1);
            $display("COV d_store_hit_way0 %0d", cov_d_store_hit_way0);
            $display("COV d_store_hit_way1 %0d", cov_d_store_hit_way1);
            $display("COV d_load_miss %0d", cov_d_load_miss);
            $display("COV d_store_miss %0d", cov_d_store_miss);
            $display("COV d_fill_empty_way %0d", cov_d_fill_empty_way);
            $display("COV d_evict_clean %0d", cov_d_evict_clean);
            $display("COV d_evict_dirty %0d", cov_d_evict_dirty);
            $display("COV d_store_byte %0d", cov_d_store_byte);
            $display("COV d_store_half %0d", cov_d_store_half);
            $display("COV d_store_word %0d", cov_d_store_word);
            $display("COV d_misaligned_second_word %0d", cov_d_misaligned_second_word);
            $display("COV d_atomic_hit %0d", cov_d_atomic_hit);
            $display("COV d_atomic_miss %0d", cov_d_atomic_miss);
            $display("COV mmio_access %0d", cov_mmio_access);
            $display("COV bus_both_ask_at_once %0d", cov_bus_both_ask_at_once);
            $display("COV bus_fetch_waits_for_data %0d", cov_bus_fetch_waits_for_data);
            $display("COV bus_data_waits_for_fetch %0d", cov_bus_data_waits_for_fetch);
            $display("COV axi_ar_stalled %0d", cov_axi_ar_stalled);
            $display("COV axi_r_stalled %0d", cov_axi_r_stalled);
            $display("COV axi_aw_stalled %0d", cov_axi_aw_stalled);
            $display("COV axi_w_stalled %0d", cov_axi_w_stalled);
            $display("COV axi_b_stalled %0d", cov_axi_b_stalled);
            $display("COV trap_during_i_refill %0d", cov_trap_during_i_refill);
        end
    endtask
