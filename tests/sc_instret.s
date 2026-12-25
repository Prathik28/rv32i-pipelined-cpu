# Self-checking: minstret is exact. A write is not followed by the writer's own increment, and reads
# count exactly the instructions that completed before the reader. Exit code 0 = pass, else the failing step.
    li   x2, 0x10000000
    li   x31, 0
    li   x5, 100
    # step 1: the next instruction reads the value just written
    li   x31, 1
    csrw minstret, x5
    csrr x6, minstret
    bne  x6, x5, fail
    # step 2: instructions still in the pipe are counted exactly once
    li   x31, 2
    csrw minstret, x5
    nop
    nop
    nop
    csrr x6, minstret
    li   x7, 103
    bne  x6, x7, fail
    # step 3: a load-use stall adds no count
    li   x31, 3
    csrw minstret, x5
    lw   x8, 0(x0)
    add  x9, x8, x8
    csrr x6, minstret
    li   x7, 102
    bne  x6, x7, fail
    # step 4: writing the high half does not count the writing instruction either
    li   x31, 4
    csrw minstret, x5
    csrw minstreth, x0
    csrr x6, minstret
    bne  x6, x5, fail
    sw   x0, 0(x2)
fail:
    sw   x31, 0(x2)
