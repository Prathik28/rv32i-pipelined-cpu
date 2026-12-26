# Instruction cache

`rtl/icache.v`: direct-mapped, 128 lines of 4 words (2 KiB). Built into the SoC with
`-DICACHE`; without it the SoC is as before. It sits between the core's fetch handshake
([stage1.md](stage1.md)) and the instruction RAM, which it reads one line at a time.

```
address:  | tag (21 bits) | index (7) | word (2) | 00 |
```

## Why the core sends the next address

Block RAM and SRAM answer one clock after they are given an address. If the cache were given the
PC, every fetch would take two cycles. So the core also outputs `imem_next_addr`, the value the
PC is about to take, and the cache reads its arrays with that. When the PC arrives there, the
answer is already on the outputs.

The cache still compares the address it read with the address now asked for. With this core the
two always agree outside reset and refills; the check keeps the cache correct with a core that
only guesses.

The cost is a longer path: a branch decided in EX now runs on into the RAM address.

## Miss

The line is marked invalid, 4 words are read in one AXI4 burst ([stage3.md](stage3.md)), then the
tag is written, the line is marked valid and one more cycle reads it back out.

## FENCE.I

A program that writes instructions must execute `FENCE.I`. The core raises `fencei`, which clears
every valid bit. A line being filled at that moment is finished (the memory handshake cannot be
dropped) but not marked valid, because it may hold old words.

## Results

The hit rate is 97 to 99 % on the loop programs and about 90 % over all programs, most of which
are short random ones. Cycles per instruction are in [stage5.md](stage5.md).

Synthesised alone (Yosys, 7-series): the data array becomes one block RAM, the tags distributed
RAM, the 128 valid bits flip-flops.

## Testing

`make test-icache` runs:

* `tb/tb_axi.v` ([stage3.md](stage3.md)).
* `tb/tb_icache.v`: cache, AXI master and slave, with random addresses, wrong `next_addr` guesses,
  delays, invalidations and fetches from unmapped addresses; every returned word is compared with
  memory.
* All programs with no cache, the 2 KiB cache, and a 4-line cache that replaces lines constantly.

## Not done

* Timing after place-and-route has not been measured with the cache.
* No critical-word-first: the core waits for the whole line.
* A redirect during a miss still finishes the wrong-path line.
