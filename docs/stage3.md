# AXI4 refill and bus errors

The instruction path is

```
core <-> icache <-> axi_master  ==AXI4==  axi_mem <-> instruction RAM
```

With the data cache too, both share the master and slave: [stage5.md](stage5.md).

| File | What it does |
|---|---|
| `rtl/axi_master.v` | one INCR burst at a time, read or write, up to 256 beats of 32 bits |
| `rtl/axi_mem.v` | AXI4 slave over a word-wide memory; DECERR outside its range |

The instruction cache uses 4-beat reads; the data cache also uses the write channels. There are
no ID signals, so only one transaction is outstanding.

## Handshake rules kept

* VALID never waits for READY, and once high it stays, with the same payload, until the transfer.
* Write address and write data are independent; either may be accepted first.
* Bursts do not cross a 4 KiB page (the requester's job; a cache line never does).

## Errors

A failed beat does not end a burst, so the master collects RRESP to the last beat. The cache does
not keep a line with a failed word. It tells the core `ready` with `err`, the core carries that
flag down the pipeline, and EX raises an instruction access fault (`mcause` 1, `mtval` = the
address). A wrong-path fetch that fails is flushed like any other and raises nothing.

The fault is per line: if one word fails, a fetch of any word in that line faults.

## Testing

* `tb/tb_axi.v`: 3000 random read and write bursts with byte strobes, random delays on all five
  channels and error responses, against a reference memory, checking that every channel holds.
* `tb/fetch_error.s`: the program jumps into a line that fails and checks the trap registers.
* `formal/axi_master.sby`: proves by induction, for any slave timing, that AW, W and AR hold until
  accepted, one transaction runs at a time, bursts stay inside a page, and a write sends exactly
  AWLEN+1 beats with WLAST on the last.

The proof covers the master only; `axi_mem` is checked by simulation.
