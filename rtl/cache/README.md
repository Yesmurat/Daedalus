# Caches

The core's L1 caches: an instruction cache and a data cache in front of a
main memory that takes many cycles to answer. They sit on the pipeline's
memory ports, which can stall (`IMemStall`, `DMemStall`; the protocol is at
the top of `rtl/core/riscv.sv`), with no change to the pipeline.
`rtl/core/core.sv` is the pipeline with its caches; main memory and the peripherals are
outside it.

![The cached memory system](../../docs/images/memory.svg)

| File | |
|---|---|
| `icache.sv` | set-associative instruction cache |
| `dcache.sv` | set-associative data cache: write-back, or write-through with a write buffer |
| `cache_lru.sv` | least-recently-used replacement, for both |
| `cache_ram.sv` | one way's data or tag array: a synchronous-read model, or a RAM macro (`CACHE_RAM_MACROS`) |
| `mem_arbiter.sv` | shares the memory bus between the two |
| `l1.sv` | both caches and the arbiter: the core's side of the memory bus |
| `../bus/axi4_master.sv` | the memory bus as an AXI4 master |
| `../core.sv` | the core: the pipeline (`riscv.sv`), `l1.sv`, the AXI4 master, and the uncached path to the peripherals (`../bus/io_port.sv`, AXI4-Lite) |

And for simulation, outside `rtl/`:

| File | |
|---|---|
| `sim/axi/axi_mem.sv` | main memory: an AXI4 slave, a latency model |
| `sim/axi/axi4_check.sv` | checks the AXI4 link every cycle |
| `sim/cache_top.sv` | the core, main memory and the peripherals: runs the test programs (`make cache-test`) |
| `soc/cached_soc.sv` | the SoC with caches: runs the benchmarks (`make -C bench cached`) |
| `sim/cache/memsys.sv` | `l1.sv`, the AXI4 master and main memory, for the randomized test |
| `sim/ram/` | each RAM macro's netlist against `cache_ram.sv`'s model |

## The caches

Both are set-associative, sized by parameters: `BYTES` (a power of two),
in lines of `LINE_BYTES` (8 or more), in `WAYS` ways (1, 2 or 4; 1 is
direct-mapped). The SoC's are 4 KB, the instruction cache 4-way and the
data cache 2-way (`ICACHE_WAYS`, `DCACHE_WAYS`); the chip's in SKY130
(`soc/chip.sv`) are 1 KB each. They keep the memories' timing: every way's
data, tag and valid arrays are read with the address the core gives a cycle
ahead, synchronously, and the tags are compared the next cycle, the hits
selecting their way's word (one-hot) - so the arrays can be RAM. Each way's
data and tags are a `cache_ram.sv`: a model with that timing, or with
`CACHE_RAM_MACROS` defined, a RAM macro of its shape - in the chip
(docs/asic.md, The chip); the valid and dirty bits stay
flip-flops.

Memory is below 2^`PABITS` (32 bits, 4 GB, from `rtl/core/core.sv`), so the tags
hold the address bits below that alone: 24 and 23 bits in the chip's 1 KB
caches, where full 64-bit addresses took 56 and 55. An access above is
refused, in the cycle it's looked up: the data cache answers a load or
store with `DMemFault` and no miss, fill or write; the instruction cache
answers a fetch with `IMemFault` as if it hit, and fetches nothing. The
pipeline traps (an access fault). The check reads the registered address,
so it runs beside the arrays' read, and only its last gate is on the hit
path.

A miss fills the least recently used way (`cache_lru.sv`), or an invalid
one if the set has one. Each set ranks its ways, 0 the most recent; a hit,
or a fill completing, makes its way rank 0 and ages the ways that were more
recent. The data cache picks the victim when it sees the miss and keeps it
(`way_q`) through the write-back and the fill.

- **Instruction cache.** A miss stalls fetch and reads the line, the
  missed word first: the bus read wraps around the line. Fetch goes on as
  words arrive (early restart): a word is served from the array once it's
  been written, or from a register holding the one just arrived; the line
  in fill counts as a hit for the words it has, and the victim's old line
  stops hitting at once. A miss elsewhere waits for the fill to end. If a
  mispredict redirects fetch meanwhile, the fill still completes, and the
  new address is looked up after. `EARLY_RESTART=0` waits for the whole
  line. `PREFETCH=1` adds a next-line prefetcher (a one-line buffer, behind
  every other request, not across 4 KB, emptied by `fence.i`); it's off,
  as it measured slower with one bus transaction at a time.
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

## fence.i

The pipeline gives `fence.i` to the data cache like an access
(`DMemFenceIE`); it stalls while it walks its sets - two cycles a set, and
a write-back for each dirty line, through the eviction's own states - or,
write-through, while its write buffer drains. Then it asks the instruction
cache to drop every line (`ic_inval`), which it does in a cycle no fill is
under way (`inv_ack`): a fill begun before the write-backs may hold old
code, and is dropped with the rest; one begun after reads the new.

## AXI4

`../bus/axi4_master.sv` turns the bus into AXI4: line fills and
write-backs as incrementing bursts, word writes as single beats, one
transaction at a time. It takes a request whenever idle and registers it;
the request's channel goes up the next cycle and holds until the
handshake (the bus may change its request before it's taken, AXI4 may
not). Every AXI4 output comes from a flip-flop, so the caches' RAMs and
hit logic don't reach the chip's pins in one cycle; that costs a cycle per
request. A line write's words, which follow the request a cycle apart
whatever the memory does, are buffered, and W sends them from the buffer. A write ends with its B response, so whatever the bus
takes next sees it. See [docs/integration.md](../../docs/integration.md).

## Main memory

`sim/axi/axi_mem.sv` answers a read's first word `latency` cycles after taking
its address, then streams the rest of the line a beat a cycle; a write's
response comes `write_cycles` - 1 cycles after its last beat, so the
master is free when the memory is. Both are run-time options (`+MEMLAT=`, `+MEMWRITE=`).
`+MEMJITTER=` adds a random delay per transaction, and then also holds the
READYs low in a quarter of the cycles and pauses between read beats, so
the master's waiting is exercised. Instructions and data are one array,
one address map from RAM's base.

## Tests

`make cache-test` runs the riscv-tests through the caches in fifteen
configurations, both data-cache policies - from 4 KB caches to 32-byte
ones, direct-mapped to 4-way, memory from 1 to 20 cycles with random delays
- and then the memory system alone under random traffic
(`sim/cache/cache_main.cpp`): millions of fetches, loads and stores, and
hundreds of `fence.i` after stores to the code just ahead of fetch, driven
as the core drives them, each checked against a model of memory, with the
AXI4 checker on the link and, with jitter, the memory pushing back. Last,
the replacement policy alone against a model of LRU
(`sim/cache/lru_main.cpp`), since a wrong victim only makes a cache slower,
never wrong. See [docs/verification.md](../../docs/verification.md#caches).
