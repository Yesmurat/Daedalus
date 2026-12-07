# Caches

The core's L1 caches: an instruction cache and a data cache in front of a
main memory that takes many cycles to answer. They sit on the pipeline's
memory ports, which can stall (`IMemStall`, `DMemStall`; the protocol is at
the top of `rtl/riscv.sv`), with no change to the pipeline. `rtl/core.sv`
is the pipeline with its caches; main memory and the peripherals are
outside it.

![The cached memory system](../docs/memory.svg)

| File | |
|---|---|
| `icache.sv` | set-associative instruction cache |
| `dcache.sv` | set-associative data cache: write-back, or write-through with a write buffer |
| `cache_lru.sv` | least-recently-used replacement, for both |
| `mem_arbiter.sv` | shares the memory bus between the two |
| `l1.sv` | both caches and the arbiter: the core's side of the memory bus |
| `../core.sv` | the core: the pipeline (`riscv.sv`), `l1.sv`, and the uncached path to the peripherals |

And for simulation, outside `rtl/`:

| File | |
|---|---|
| `sim/mainmem.sv` | main memory: a latency model |
| `sim/cache_top.sv` | the core, main memory and the peripherals: runs the test programs (`make cache-test`) |
| `soc/cached_soc.sv` | the SoC with caches: runs CoreMark (`make -C bench cached`) |
| `sim/cache/memsys.sv` | `l1.sv` and main memory, for the randomized test |

## The caches

Both are set-associative, sized by parameters: `BYTES` (a power of two),
in lines of `LINE_BYTES` (8 or more), in `WAYS` ways (1, 2 or 4; 1 is
direct-mapped). The SoC's are 4 KB, the instruction cache 4-way and the
data cache 2-way (`ICACHE_WAYS`, `DCACHE_WAYS`). They keep the memories'
timing: every way's data, tag and valid arrays are read with the address
the core gives a cycle ahead, synchronously, and the tags are compared the
next cycle, the hit selecting its way's word - so the arrays can be SRAM.

A miss fills the least recently used way (`cache_lru.sv`), or an invalid
one if the set has one. Each set ranks its ways, 0 the most recent; a hit,
or a fill completing, makes its way rank 0 and ages the ways that were more
recent. The data cache picks the victim when it sees the miss and keeps it
(`way_q`) through the write-back and the fill.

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

Two cycle-level details: an array read in the cycle of a write sees the
old contents, so a fill is followed by a cycle in which nothing is decided
(`SETTLE`, `DONE`), and a store is kept for a cycle (`fwd_*`) to be
forwarded to the access right behind it.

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

`make cache-test` runs the riscv-tests through the caches in fifteen
configurations, both data-cache policies - from 4 KB caches to 32-byte
ones, direct-mapped to 4-way, memory from 1 to 20 cycles with random delays
- and then the memory system alone under random traffic
(`sim/cache/cache_main.cpp`): millions of fetches, loads and stores, driven
as the core drives them, each checked against a model of memory. Last, the
replacement policy alone against a model of LRU (`sim/cache/lru_main.cpp`),
since a wrong victim only makes a cache slower, never wrong. See
[docs/verification.md](../docs/verification.md#caches).
