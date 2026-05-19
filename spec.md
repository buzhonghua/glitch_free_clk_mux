# Glitch-Free Clock Multiplexer Specification

## 1. Overview

The `glitch_free_clock_mux` is a 2-to-1 clock multiplexer that switches between two independent clock sources without introducing glitches at the output.

A "glitch" in this context is defined as a truncated clock pulse — a high or low phase whose width is shorter than the minimum pulse width of either input clock. Such glitches can violate setup/hold timing of downstream registers, causing metastability or functional failure.

## 2. Interface

| Port    | Direction | Width | Description                    |
|---------|-----------|-------|--------------------------------|
| `clk0`  | input     | 1     | Clock source 0                 |
| `clk1`  | input     | 1     | Clock source 1                 |
| `rst_n` | input     | 1     | Asynchronous reset, active low |
| `sel`   | input     | 1     | Clock select: `0` = clk0, `1` = clk1 |
| `clk_out` | output | 1     | Selected clock output          |

## 3. Functional Behavior

### 3.1 Reset

When `rst_n` is asserted (low), the module asynchronously forces `clk0` as the default active clock:

- `en0` = 1, `en1` = 0
- `clk_out` = `clk0`
- All internal synchronizer state is cleared

After `rst_n` de-asserts, the module begins normal operation on the next clock edge.

### 3.2 Clock Switching Protocol

The module implements a **break-before-make** protocol:

1. **Break**: The currently active clock enable is de-asserted
2. **Synchronize**: The de-assertion propagates through a 2-flip-flop synchronizer into the opposite clock domain
3. **Make**: Once the de-assertion is confirmed (synchronized), the new clock enable is asserted

This guarantees that `en0` and `en1` are never simultaneously high, and that neither enable changes while its corresponding clock is high.

### 3.3 Truth Table

| sel | en0 | en1 | clk_out  |
|-----|-----|-----|----------|
| 0   | 1   | 0   | `clk0`   |
| 1   | 0   | 1   | `clk1`   |
| 0→1 | 1→0 | 0→1 | `clk0` → dead → `clk1` |
| 1→0 | 0→1 | 1→0 | `clk1` → dead → `clk0` |

During transitions, a brief "dead time" where `clk_out` = 0 is expected and safe.

## 4. Architecture

### 4.1 Block Diagram

```
          ┌──────────────────────────────────────────────┐
          │                                              │
  sel ────┼────────────┬────────────────────┬────────────┤
          │            │                    │            │
          │   ┌────────▼────────┐  ┌───────▼─────────┐  │
          │   │ en1→clk0 sync   │  │ en0→clk1 sync   │  │
          │   │ (posedge clk0)  │  │ (posedge clk1)  │  │
          │   │ 2-FF chain      │  │ 2-FF chain      │  │
          │   └────────┬────────┘  └───────┬─────────┘  │
          │            │                    │            │
          │   ┌────────▼────────┐  ┌───────▼─────────┐  │
          │   │ en0 register    │  │ en1 register    │  │
          │   │ (negedge clk0)  │  │ (negedge clk1)  │  │
          │   │                 │  │                 │  │
          │   │ <= ~sel &       │  │ <= sel &        │  │
          │   │     ~en1_sync2  │  │     ~en0_sync2  │  │
          │   └────────┬────────┘  └───────┬─────────┘  │
          │            │                    │            │
          │            └────────┬───────────┘            │
          │                     ▼                        │
          │   clk0 ──┬────► ( & )                       │
          │          │        │                          │
          │   clk1 ──┼──► ( & )                         │
          │          │     │  │                          │
          │          │     └──┼──► clk_out               │
          │          │        │                          │
          └──────────┴────────┴──────────────────────────┘
```

### 4.2 Clock Domain Partitioning

| Domain | Components | Trigger Edge |
|--------|-----------|--------------|
| clk0   | `en0` register, `en1_sync[1:2]` synchronizer | negedge (en0), posedge (sync) |
| clk1   | `en1` register, `en0_sync[1:2]` synchronizer | negedge (en1), posedge (sync) |

### 4.3 Design Rationale

- **Synchronizers on posedge**: Minimizes latency — data is sampled as soon as the destination clock rises
- **Enables on negedge**: Guarantees the clock is low when the enable changes, preventing the AND gate from producing truncated pulses
- **2-FF synchronizer depth**: Standard metastability hardening for single-bit control signals crossing unrelated clock domains

## 5. Timing

### 5.1 Switching Latency

The worst-case delay from `sel` change to `clk_out` stabilization:

$$T_{switch} = T_{sync\_deassert} + T_{sync\_assert}$$

Where each synchronization step requires 2–3 destination clock cycles:
- De-assertion sync: ~2 cycles of the *old* clock
- Assertion (after break): ~2 cycles of the *new* clock

Typical total: **4–6 cycles** of the slower clock.

### 5.2 Output Clock Quality

| Parameter | Value | Note |
|-----------|-------|------|
| Min high pulse width | ≥ min(T_clk0_high, T_clk1_high) | No shortening |
| Max dead time during switch | ~2 cycles of new clock | Output stays low |
| Duty cycle during steady state | Matches active clock | Pass-through |

### 5.3 Constraints

- `clk0` and `clk1` are independent; no phase or frequency relationship is assumed
- `sel` is asynchronous to both clocks; glitch-free operation is guaranteed regardless of `sel` timing
- The output `clk_out` is a gated clock. It must **not** be used directly as a register clock input on FPGA fabric without a dedicated clock buffer (e.g., BUFGMUX on Xilinx, ALTCLKCTRL on Intel)

## 6. Verification

### 6.1 Test Scenarios

| # | Scenario | Expected Result |
|---|----------|----------------|
| 1 | Reset assertion | `clk_out` = `clk0` |
| 2 | `sel` 0→1, steady clocks | clk_out transitions from clk0 to clk1 after dead time |
| 3 | `sel` 1→0, steady clocks | clk_out transitions from clk1 to clk0 after dead time |
| 4 | Rapid `sel` toggling (10x) | No glitches; output eventually stabilizes to final selection |
| 5 | Extended stable selection | Output matches selected clock with no degradation |

### 6.2 Glitch Detection Criteria

A glitch is defined as any `clk_out` high pulse whose width satisfies:

$$t_{pulse} < \min\left(\frac{T_{clk0}}{4}, \frac{T_{clk1}}{4}\right)$$

In the reference testbench: clk0 = 100 MHz (5 ns high), clk1 = 60 MHz (~8.3 ns high), threshold = 2.5 ns.

## 7. Usage Example

```verilog
glitch_free_clock_mux u_clock_mux (
    .clk0   (clk_100mhz),
    .clk1   (clk_50mhz),
    .rst_n  (sys_rst_n),
    .sel    (clk_select),
    .clk_out(system_clk)
);
```

### 7.1 FPGA Integration Notes

For FPGA implementations, the `clk_out` signal should drive a dedicated clock buffer:

```verilog
// Xilinx 7-series
BUFGMUX u_bufg (
    .O  (system_clk_buf),
    .I0 (clk_100mhz),
    .I1 (clk_50mhz),
    .S  (clk_select)
);
```

In this case, the `glitch_free_clock_mux` provides the safe `sel` signal to the BUFGMUX rather than gating clocks directly.

## 8. Limitations

- **2 clocks only**: The module supports exactly two clock sources
- **Clock gating, not clock generation**: `clk_out` is a gated version of the input clocks; it does not buffer or clean the input clocks
- **Dead time**: A brief period of 0 output during switching is inherent to the break-before-make protocol. If continuous clock output is required, a different architecture (e.g., PLL-based glitchless switching) is needed
- **No frequency detection**: The module does not detect whether the selected clock is actually running

## 9. References

- RTL source: [rtl/glitch_free_clock_mux.v](rtl/glitch_free_clock_mux.v)
- Testbench: [tb/tb_glitch_free_clock_mux.v](tb/tb_glitch_free_clock_mux.v)
- Rafey, M. *"Techniques to Make Clock Switching Glitch Free"*, EE Times, 2003
- Cummings, C.E. *"Clock Domain Crossing (CDC) Design & Verification Techniques Using SystemVerilog"*, SNUG 2008
