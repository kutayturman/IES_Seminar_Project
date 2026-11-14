# IES Seminar FPGA findings since V3 using Bellman-Ford

V3 ran a shortest path search on the FPGA. Since then, I recorded real searches from MinorMiner and tested a design. The Python model on the latest search, the CPU took **139.615 µs**, and the model estimates **123.600 µs at 100 MHz** with the inputs already on the FPGA. 

## 1. Why the search changed

V3 Bellman-Ford starts at one vertex and finds the cheapest distance to each other vertex. It repeatedly scans the graph’s connections. The graph has **1,440 vertices and 7,616 undirected connections**, stored in both directions as **15,232 records**. On the physical Cmod S7-25 at 100 MHz, V3 averaged **13.724 ms** across five starting points. These results are too slow and the added benefit that comes from parallelism is not enough to justify using Bellman-Ford over a modified Dijkstra algorithm.

The topology from V3 is reused. MinorMiner supplies the starting points, entry costs and rules for which vertices the search may enter. The proposed FPGA block returns the distances and previous vertices. MinorMiner uses those results to choose where the new chain should start and to reconstruct the paths that form it. The **13.724 ms** V3 timing and the **123.600 µs** new estimate describe different searches.

## 2. What I did after V3

1. **Captured real searches on the 1,440-vertex graph.** Each trace records the starting vertices, entry costs, allowed vertices, adjacency lists, and MinorMiner’s distances and previous vertices. The first trace used one entry cost outside the starting chain. The second introduced a second cost. The third started at nine vertices and had three costs, with 103 of the 1,431 reachable non starting vertices costing more than 1 to enter.
2. **Replayed those searches in Python.** The model calculates the answers from the inputs and compares them with MinorMiner’s. It also counts the clock cycles that the proposed FPGA design would spend on work such as reading memory and checking neighbors. The resulting time is a circuit estimate based on those counts.
3. **Timed the corresponding MinorMiner searches.** For the latest benchmark, the script first reproduced the recorded search exactly, then collected 13 timings and took the median of the final 11.

## 3. How the proposed search works

The new design uses **Dijkstra’s algorithm with one waiting list per entry cost**. It always takes the vertex with the lowest **total path cost**. Within each waiting list, entries are already in order. If entering vertices in that list costs 4, the design adds 4 to the cost of each path used to discover them. Each path it works from costs at least as much as the previous one, so it only needs to compare the first item in each waiting list to find the next vertex to process. FIFOs are used as the waiting lists.

The entry cost for a vertex is the same regardless of which neighbor you enter from. The first neighbor that discovers that vertex already has the cheapest cost to reach it among the possible preceding neighbors. A later neighbor can offer an equally good path at best. This lets the design add each vertex to the waiting lists once. The previous vertex can differ from MinorMiner’s when paths tie. Both paths are valid if they reach a starting vertex and add up to the same minimum cost.

### Why the circuit needs two lanes, four banks and Prefetch

The full searches each checked **15,232 neighbor entries**. At 100 MHz, checking one neighbor per clock tick would take **152.32 µs** for those checks alone. The latest CPU search finished all its work in **139.615 µs**.

- **Two lanes** let two units check neighboring vertices in the same clock tick when the required data are available.
- **Four memory banks** split the vertex state across four independently accessible memories. Both lanes can read in parallel when they need different banks. If they need the same bank, one waits. On the first trace, changing the two lane model from two banks to four reduced these waits from **1,711 to 521 cycles** and brought the total from **16,752 to 15,203 cycles**.
- **Prefetch** starts loading the likely next vertex’s neighbors while the current vertex is finishing. The design checks the waiting lists again once the current work is complete. If a cheaper vertex has appeared, it discards the early read and processes the cheaper one first.

## 4. Results

All three full recordings matched **1,440 out of 1,440 distances** in the Python model, and every reachable vertex had a valid path. FPGA estimates below use **two lanes, four banks and 100 MHz**.

| MinorMiner recording | Starting vertices | Entry costs outside the starting chain | CPU median | FPGA model without Prefetch | FPGA model with Prefetch |
| --- | ---: | ---: | ---: | ---: | ---: |
| `v3-query.txt` | 2 | 1 | 133.944 µs | 152.030 µs | **124.630 µs** |
| `v3-mixed-query.txt` | 2 | 2 | 145.257 µs | 150.610 µs | **123.490 µs** |
| `v3-varied-cost-query.txt` | 9 | 3 | 139.615 µs | 150.700 µs | **123.600 µs** |

Prefetch put the model under the measured CPU time on all three recordings. On the latest one, it saved **2,710 modeled cycles**, taking the estimate from **15,070 to 12,360 cycles**. At 100 MHz that is **27.100 µs** saved, with an estimated **11.5% lower search latency** than the CPU.

Every Prefetch attempt was successful on the three recorded searches, including **1,355 out of 1,355** on the latest.