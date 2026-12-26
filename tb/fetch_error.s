# Run with +ierr=30000804 (instruction cache build): the memory refuses the word at 0x804, which
# is 0x3000_0804 on the bus.
# A word of a line fails, so the whole line is refused: fetching 0x800 must raise an instruction
# access fault with mtval = mepc = 0x800.
    la   x1, handler
    csrw mtvec, x1
    li   x5, 0x800
    jalr x6, 0(x5)
    li   x30, 1
    li   x2, 0x10000000
    sw   x30, 0(x2)          # reached only if no trap was taken
handler:
    li   x2, 0x10000000
    li   x30, 2
    csrr x10, mcause
    li   x11, 1              # instruction access fault
    bne  x10, x11, done
    li   x30, 3
    csrr x12, mepc
    csrr x13, mtval
    bne  x12, x13, done
    li   x11, 0x800          
    bne  x12, x11, done
    li   x30, 0
done:
    sw   x30, 0(x2)
