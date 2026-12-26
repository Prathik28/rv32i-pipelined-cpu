# Instruction fetch with wait states

A cache miss makes an instruction arrive late. The core therefore fetches with a handshake
instead of assuming that every word arrives in the cycle it is asked for.

## Interface

| Signal | Direction | Meaning |
|---|---|---|
| `imem_req` | out | the core wants the word at `imem_addr` |
| `imem_addr` | out | address of that word (the PC) |
| `imem_ready` | in | the word is on `imem_rdata` in this cycle |
| `imem_rdata` | in | the instruction, valid only with `imem_ready` |

A fetch completes on a rising edge where `imem_req` and `imem_ready` are both 1. Once `imem_req`
is high, `imem_addr` must not change until that edge, and `imem_req` must not depend
combinationally on `imem_ready`. AXI has the same rules.

## Design

**Nothing has arrived.** IF/ID gets a bubble, so the older instructions carry on. Holding the old
IF/ID contents instead would execute that instruction twice.

**When the PC moves.** The PC is the address on the bus, so it may only change on an edge where
`imem_ready` is 1.

**A redirect during a fetch.** A branch resolves in EX while the fetch behind it is still waiting.
The address cannot change yet, so the core sets `kill` and saves the target in `kill_pc`.
When the old word arrives it is thrown away and the PC takes the saved target. If the redirect
and `imem_ready` happen in the same cycle, the PC takes the target directly.

```
cycle        1     2     3     4     5     6
imem_addr    A     A     A     A     T     T
imem_ready   0     0     0     1     0     1
redirect     0     1     0     0     0     0
kill         0     0     1     1     0     0
to IF/ID     -     -     -     -     -     T       "-" is a bubble
```

`A` is on the wrong path and `T` is the branch target.

**The pipeline is frozen when the word arrives** (`mem_hold` or `front_stall`). The PC stays, and
the same address is requested again. This wastes a fetch but needs no buffer. An instruction
cache answers the repeat from a hit, so the cost there is small; with a slow memory and no
cache, a one-word buffer would be worth adding.

**Branch prediction.** The predictor looks up the PC, and its answer is used on the edge where
the fetch completes, so prediction and instruction belong to the same address.

With `imem_ready` tied to 1, as in the current SoC, `kill` is never set and the cycle counts are
the same as before.

## Testing

`make test-fetch` runs the programs with 0, 0..1, 0..3 and 0..8 wait cycles. `tb/fetch_wait.v`
also checks that the request and address hold, and returns an illegal instruction while not
ready, so a core that reads too early fails. Cycle limits in the tests apply only with no wait
states, and `sc_irq_timer` uses a longer timer interval with them, because 60 cycles is too
short for the program to move forward with slow fetch.
