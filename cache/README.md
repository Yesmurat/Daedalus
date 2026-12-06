# Caches

The core's memories, made realistic: an instruction cache and a data cache
in front of a main memory that takes many cycles to answer. They plug into
the core's memory ports, which can stall (`IMemStall`, `DMemStall`; the
protocol is at the top of `rtl/riscv.sv`), with no change to the core.

```
            IMemAddr / RD_instr / IMemStall        DMem*E / RD_data / DMemStall
                       |                                     |
                  +---------+                        +---------------+
   core ----------| icache  |                        | dcache        |
                  |         |                        | write-back,   |
                  +---------+                        | or -through + |
                       |  line reads                 | write buffer  |
                       |                             +---------------+
                       |                  line reads |   | line or word writes
                  +-------------------------------------------+
                  | mem_arbiter: D misses > I fills > D writes |
                  +-------------------------------------------+
                                     |  one memory bus
                              +-------------+
                              |  mainmem    |  latency model
                              +-------------+
```

| File | |
|---|---|
| `icache.sv` | direct-mapped instruction cache |
| `dcache.sv` | direct-mapped data cache: write-back, or write-through with a write buffer |
| `mem_arbiter.sv` | shares the memory bus between the two |
| `mainmem.sv` | main memory: a latency model (simulation only) |
| `memsys.sv` | all four, wired to the core's memory ports |
| `cache_top.sv` | the core plus `memsys`: runs the test programs (`make cache-test`) |
| `cached_soc.sv` | the SoC with caches: runs CoreMark (`make -C bench cached`) |

## The caches

Both are direct-mapped, sized by parameters: `BYTES` (a power of two), in
lines of `LINE_BYTES` (8 or more). They keep the memories' timing: the
data, tag and valid arrays are read with the address the core gives a cycle
ahead, synchronously, and the tag is compared the next cycle - so the
arrays can be SRAM.

- **Instruction cache.** A miss stalls fetch and reads the line. If a
  mispredict redirects fetch meanwhile, the fill still completes, and the
  new address is looked up after.
- **Data cache.** A load miss freezes the pipeline and reads the line.
  Stores depend on `WRITE_BACK`:
  - **write-back** (the default): a store that hits writes the line and
    marks it dirty; one that misses reads the line first, like a load. A
    miss that would replace a dirty line first writes it back to memory -
    a line write - then reads the new one.
  - **write-through**: each store goes into the write buffer (`WB_DEPTH`
    entries), and into the line too if it's present - a store miss
    allocates nothing. Stores stall only when the buffer is full. The
    buffer drains whenever the bus is free; a line fill goes ahead of it,
    unless the buffer holds a write to that line - then the fill waits
    until it's written.

Each module's header comment has the cycle-level detail: the cycle after a
fill in which nothing is decided (an array read in the cycle of a write
sees the old contents), and the store kept for a cycle to be forwarded to a
load right behind it.

## The memory bus

One bus, one transaction at a time. A request:

| Signal | |
|---|---|
| `req_valid` | a request; held until taken, and may change until then |
| `req_ready` | the request is taken this cycle |
| `req_write` | a write (else a line read) |
| `req_line` | a write of a whole line (else of a word) |
| `req_addr` | the line's address (line reads and writes), the word's (word writes) |
| `req_wdata`, `req_be` | write data, in its byte lanes, and byte enables |

A read's response is the line, one word per cycle in address order, each
with `resp_valid` and `resp_data`. A line write's words follow the request
on `req_wdata`, one per cycle in address order, in the cycles right after
it's taken. A write has no response: once taken it's done, and anything
taken after it sees it. The arbiter adds `req_inst` on
the way to the memory, and routes each read's response back to whichever
cache asked.

## Main memory

`mainmem.sv` answers a read's first word `latency` cycles after taking it,
then streams the rest of the line a word per cycle; a word write keeps it
busy `write_cycles` cycles, and a line write as long as a read: its words,
then `write_cycles`. Both are run-time options (`+MEMLAT=`, `+MEMWRITE=`;
`+MEMJITTER=` adds a random delay per request). Instructions and data are
separate arrays, as in the single-cycle-memory systems: the programs are linked for
separate instruction and data memories, so `req_inst` picks the array.

## Tests

`make cache-test` runs the riscv-tests through the caches in eight
configurations, both data-cache policies - from 4 KB caches to 32-byte ones,
memory from 1 to 20 cycles with random delays - and then the memory system
alone under random traffic (`sim/cache/cache_main.cpp`): millions of
fetches, loads and stores, driven as the core drives them, each checked
against a model of memory. See [docs/verification.md](../docs/verification.md#caches).
