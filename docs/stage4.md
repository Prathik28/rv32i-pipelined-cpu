# Data cache

`rtl/dcache.v`, built in with `-DDCACHE`: 2-way set associative, write-back, write-allocate,
least-recently-used replacement; 64 sets of two 4-word lines (2 KiB).

```
core <-> dcache <-> AXI4 (see stage5.md) <-> data RAM and slow RAM
core <-> devices (0x1000_0000) and instruction RAM (0x3000_0000), uncached
```

## Choices

**The core did not change its access protocol.** It already asks for one word at a time and waits
for `ready`, splitting misaligned accesses and atomics into several such words. So the cache
needs nothing special for them. The one new signal is `dmem_next_addr`, which lets the arrays be
read on the clock edge as in the instruction cache.

**Device registers are never cached.** A read must see the device and a write must reach it.

**The instruction RAM is not cached on the data side.** Instruction and data memory are separate,
and code is changed only through `0x3000_0000`. Such writes go straight to memory, so `FENCE.I`
only has to empty the instruction cache; there is no dirty data to write back.

**A store that hits changes only the cache** and marks the line dirty. The line goes to memory
when it is replaced. A store that misses first fetches the line.

**After a store, the arrays are read again** before the next access, which costs one cycle when
two accesses follow each other. Forwarding the written word would remove it, at the price of more
logic on the read path.

## Miss

1. Pick a way: an empty one, else the least recently used.
2. If it is dirty, read its 4 words out and write them back as one burst; wait for the response.
3. Read the new line as one burst, write tag and valid.
4. Look up again; the access now hits.

## Results

The data hit rate over all test programs is 77.5 %. Cycles per instruction with and without the
two caches are in [stage5.md](stage5.md).

## Testing

`make test-dcache` runs:

* `tb/tb_dcache.v`: cache, AXI master and slave with delays on all five channels. Ten scripted
  accesses check replacement order and write-back count, then random loads and byte stores are
  compared with a reference memory, and memory plus dirty lines must match it at the end.
* All programs with the data cache, with a 64-byte data cache, and with both caches. The
  testbench adds the dirty lines to the memory it compares.

## Not done

* Bus errors on the data side are not reported to the core. Only mapped addresses are cached, so
  the memory here cannot return one; a different memory system would need this.
* The slow RAM's `WAITCFG` delay does not apply behind the data cache.
* No write-through mode, store buffer or cache flush instruction.
* Timing after place-and-route has not been measured.
