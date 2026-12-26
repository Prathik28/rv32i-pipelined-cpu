# Both caches on one AXI port

```
icache --\
          cache_arbiter -> axi_master ==AXI4== axi_mem -> instruction RAM, data RAM, slow RAM
dcache --/
```

`rtl/cache_bus.v` holds the memory side; `-DICACHE` and `-DDCACHE` can be used together or alone.

## Arbitration

A command is granted when the master is free, and its owner keeps the master until the burst
(and for a write, the response) is done. The data cache wins a tie, because its access belongs
to an older instruction. It cannot starve instruction fetch: with a fetch waiting, the pipeline
runs out of new loads and stores.

Both memories start at address 0, so on the shared bus instruction addresses are moved to
`0x3000_0000`, where the instruction RAM already sits on the data bus. An address that cannot be
fetched from goes to an unmapped one and returns a bus error.

Sharing has a price: a miss in one cache waits while the other is being served.

## Verification

| Check | Command | Covers |
|---|---|---|
| Formal | `make formal` | arbiter gives one owner at a time and returns data only to it; AXI master rules |
| Block tests | part of `make test-icache`, `make test-dcache` | AXI master and slave, each cache |
| SoC with coverage | `make test-soc` | all programs, both caches, full size and tiny, three delay settings |
| Official riscv-tests | `python3 sw/run_isa.py <riscv-tests> -DICACHE -DDCACHE` | 75 pass, 2 expected failures, the same as without caches |

`tb/coverage.vh` counts 32 situations (hits and misses per way, clean and dirty eviction, errors,
`FENCE.I` and redirects during a refill, both caches asking at once, a stall on each AXI channel,
and so on). `make test-soc` fails if any of them never happens. These are situations chosen by
hand, so full coverage does not mean that nothing is left untested.

## Cycles per instruction

`make compare-caches`, the same delay on every memory handshake:

| Test | Delay | No cache | Instruction | Data | Both |
|---|---|---|---|---|---|
| `06_fibonacci` | none | 1.14 | 1.40 | 1.32 | 1.57 |
| | 0 to 8 | 6.00 | 2.62 | 5.83 | 2.44 |
| `07_bubble_sort` | none | 1.27 | 1.43 | 1.37 | 1.52 |
| | 0 to 8 | 6.77 | 3.15 | 5.57 | 1.97 |
| `12_branch_predict` (no loads or stores) | none | 1.16 | 1.30 | 1.16 | 1.30 |
| | 0 to 8 | 5.33 | 1.58 | 5.33 | 1.58 |
| `05_memory` (21 instructions, run once) | none | 1.25 | 4.00 | 2.40 | 4.90 |
| | 0 to 8 | 8.10 | 10.10 | 7.38 | 11.40 |

The caches pay off in loops when memory is slow. With memory that answers at once, or code that
runs once, they cost more than they save.

## Not done

* Place-and-route timing with the caches.
* The cache tests are not part of CI yet.
