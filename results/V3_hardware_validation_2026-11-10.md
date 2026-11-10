# V3 FPGA Test — 10 November 2026

**Board:** Digilent Cmod S7-25  
**Clock:** 100 MHz  
**Graph:** 1,440 vertices, 15,232 directed edges

## What I did

- Got V3 running on the real FPGA using Vivado.
- Used VIO to start calculations and check distances.
- Checked five distances each for sources 0 and 1439. All 10 matched the software results.
- Checked that sources 360, 720, and 1080 returned 0 for their own vertices.
- Ran calculations one after another without resetting the board.
- Added a cycle counter and measured all five test sources.

## Results

| Source | Cycles | Time |
|---:|---:|---:|
| 0 | 1,499,130 | 14.99130 ms |
| 360 | 1,365,746 | 13.65746 ms |
| 720 | 1,165,670 | 11.65670 ms |
| 1080 | 1,332,400 | 13.32400 ms |
| 1439 | 1,499,130 | 14.99130 ms |
| **Average** | **1,372,415** | **13.72415 ms** |

All five cycle counts matched our RTL simulation.

## Final implementation timing

- **Setup WNS:** +0.666 ns
- **Hold WHS:** +0.085 ns
- **Pulse-width slack:** +3.750 ns
- **Negative slack:** 0 ns; no failing endpoints

The final design, including the VIO and cycle counter, meets timing at 100 MHz.

## Final implementation resources

| Resource | Used | Available | Utilization |
|---|---:|---:|---:|
| LUTs | 951 | 14,600 | 6.51% |
| Registers | 1,414 | 29,200 | 4.84% |
| Slices | 428 | 3,650 | 11.73% |
| BRAM tiles | 15 | 45 | 33.33% |

The shortest-path engine itself uses 155 LUTs, 52 registers, 56 slices, and all 15 BRAM tiles. The remaining logic is mainly the VIO and Vivado debug infrastructure.
