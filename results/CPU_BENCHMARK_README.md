# MinorMiner CPU Benchmark

## Method

I benchmarked MinorMiner's `compute_distances_from_chain` search on four CPUs using the same query as FPGA V4.

- Workload: `v3-varied-cost-query.txt`, 1,440 vertices, 7,616 undirected edges and nine seeds.
- Configuration: search call 106, random seed 10, one thread and one embedding attempt.
- Initially I thought I had beaten the i7 but after researching it on the internet I saw that the execution can switch between P Cores and E cores in a newer Intel CPU.
- I repeated the benchmarks using `taskset -c <cpu_id>` to run the search on a specific CPU core. I wanted to see how much the results would change between P cores and E cores on the newer Intel CPUs. I also repeated the test on the Xeon, even though it does not have P cores and E cores.

## Results

All CPU medians are in µs. Trace verification passed in every run.

| CPU | Machine | Unpinned median | Pinned medians (logical CPU ID) |
|---|---|---:|---|
| AMD Ryzen 5 7600 | My PC | 72.688 | Not tested |
| Intel Core Ultra 7 265K | Workstation 1 | 119.050 | 0: 75.210, 7: 75.160, 8: 94.694, 12: 94.491 |
| Intel Core i7-14700K | Workstation 2 | 132.305 | 8: 109.880, 10: 109.357, 16: 111.728 |
| Intel Xeon Platinum 8360Y | Server | 128.793 | 4: 128.782, 20: 129.918, 40: 125.612 |

The original Xeon benchmark measured 139.615 µs (1.112x FPGA speedup).

## FPGA comparison

The final V4 design completed the same query in 11,924 cycles at 95 MHz (125.52 µs) on the physical Cmod S7-25. All 1,440 vertex distances were validated, and the cycle count was identical in three board runs.

| CPU | FPGA speedup (unpinned) | FPGA speedup (fastest pinned) |
|---|---:|---:|
| Ryzen 5 7600 | 0.579x | — |
| Core Ultra 7 265K | 0.948x | 0.599x |
| Core i7-14700K | 1.054x | 0.871x |
| Xeon Platinum 8360Y | 1.026x | 1.001x |

The FPGA was faster than the unpinned i7 and Xeon measurements. With CPU taskset, the i7 and Ultra 7 were faster, while the Xeon and FPGA had the same latency.
