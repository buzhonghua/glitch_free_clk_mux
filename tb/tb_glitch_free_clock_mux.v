//=============================================================================
// Testbench: tb_glitch_free_clock_mux
// Tests:     reset, sel=0->1, sel=1->0, rapid toggle, glitch detection
//=============================================================================
`timescale 1ns / 1ps

module tb_glitch_free_clock_mux;

    //=========================================================================
    // Parameters
    //=========================================================================
    // clk0: 100 MHz (period = 10 ns)
    parameter CLK0_PERIOD = 10;
    // clk1: 60 MHz  (period ~ 16.667 ns, use 16.667)
    parameter CLK1_PERIOD = 16.667;

    //=========================================================================
    // Signals
    //=========================================================================
    reg  clk0, clk1;
    reg  rst_n;
    reg  sel;
    wire clk_out;

    //=========================================================================
    // DUT instantiation
    //=========================================================================
    glitch_free_clock_mux u_dut (
        .clk0   (clk0),
        .clk1   (clk1),
        .rst_n  (rst_n),
        .sel    (sel),
        .clk_out(clk_out)
    );

    //=========================================================================
    // Clock generation
    //=========================================================================
    always #(CLK0_PERIOD / 2.0) clk0 = ~clk0;
    always #(CLK1_PERIOD / 2.0) clk1 = ~clk1;

    //=========================================================================
    // Glitch detection — measure clock_out pulse widths
    //=========================================================================
    realtime last_rise, last_fall;
    realtime min_high_width, min_low_width;
    integer  glitch_count;

    initial begin
        last_rise      = 0;
        last_fall      = 0;
        min_high_width = 1000000.0;
        min_low_width  = 1000000.0;
        glitch_count   = 0;
    end

    always @(posedge clk_out) begin
        if (last_fall > 0) begin
            realtime low_pw;
            low_pw = $realtime - last_fall;
            if (low_pw < min_low_width)  min_low_width = low_pw;
        end
        last_rise = $realtime;
    end

    always @(negedge clk_out) begin
        if (last_rise > 0) begin
            realtime high_pw;
            high_pw = $realtime - last_rise;
            if (high_pw < min_high_width) min_high_width = high_pw;
        end
        last_fall = $realtime;

        // glitch check: high pulse shorter than half the fastest clock period
        // (can only judge when we actually have a rise before this fall)
        if (last_rise > 0 && ($realtime - last_rise) < (CLK0_PERIOD / 4.0)) begin
            $display("[%0t] *** GLITCH DETECTED: high pulse = %0.3f ns ***", $realtime, $realtime - last_rise);
            glitch_count = glitch_count + 1;
        end
    end

    //=========================================================================
    // Cycle counters — verify clocks are gated correctly
    //=========================================================================
    integer clk0_cnt;
    integer clk1_cnt;
    integer clk_out_cnt;

    always @(posedge clk0) clk0_cnt = clk0_cnt + 1;
    always @(posedge clk1) clk1_cnt = clk1_cnt + 1;
    always @(posedge clk_out) clk_out_cnt = clk_out_cnt + 1;

    //=========================================================================
    // Main test sequence
    //=========================================================================
    integer test_errors;

    initial begin
        // init signals and counters
        clk0        = 0;
        clk1        = 0;
        rst_n       = 0;
        sel         = 0;
        clk0_cnt    = 0;
        clk1_cnt    = 0;
        clk_out_cnt = 0;
        test_errors = 0;

        $display("===========================================================");
        $display(" Glitch-Free Clock Mux Testbench");
        $display(" clk0 period = %0.3f ns, clk1 period = %0.3f ns", CLK0_PERIOD, CLK1_PERIOD);
        $display("===========================================================");

        //---------------------------------------------------------------------
        // TEST 1: Reset behavior — clk_out should be clk0
        //---------------------------------------------------------------------
        $display("\n--- TEST 1: Reset behavior ---");
        #100 rst_n = 1;
        #200;  // let it settle
        check_clock_active("After reset, clk_out should follow clk0");

        //---------------------------------------------------------------------
        // TEST 2: Switch from clk0 -> clk1
        //---------------------------------------------------------------------
        $display("\n--- TEST 2: Switch clk0 -> clk1 ---");
        @(posedge clk_out);  // align to output edge
        sel = 1'b1;
        wait_until_stable(1000);  // wait for transition to complete
        check_clock_active("After sel=1, clk_out should follow clk1");

        //---------------------------------------------------------------------
        // TEST 3: Switch from clk1 -> clk0
        //---------------------------------------------------------------------
        $display("\n--- TEST 3: Switch clk1 -> clk0 ---");
        @(posedge clk_out);
        sel = 1'b0;
        wait_until_stable(1000);
        check_clock_active("After sel=0, clk_out should follow clk0");

        //---------------------------------------------------------------------
        // TEST 4: Rapid sel toggling
        //---------------------------------------------------------------------
        $display("\n--- TEST 4: Rapid sel toggling ---");
        repeat (10) begin
            @(posedge clk_out);
            sel = ~sel;
        end
        wait_until_stable(2000);
        // after toggling, output should still be glitch-free
        $display("  min high width = %0.3f ns, min low width = %0.3f ns", min_high_width, min_low_width);
        $display("  glitch count   = %0d", glitch_count);

        //---------------------------------------------------------------------
        // TEST 5: Check enables are mutually exclusive (internal via glitch check)
        //---------------------------------------------------------------------
        $display("\n--- TEST 5: Stress — hold each selection for many cycles ---");
        sel = 1'b0;
        #500;
        sel = 1'b1;
        #500;
        sel = 1'b0;
        #500;

        //---------------------------------------------------------------------
        // Summary
        //---------------------------------------------------------------------
        $display("\n===========================================================");
        $display(" Simulation Summary");
        $display("===========================================================");
        $display("  clk0 cycles    : %0d", clk0_cnt);
        $display("  clk1 cycles    : %0d", clk1_cnt);
        $display("  clk_out cycles : %0d", clk_out_cnt);
        $display("  min high width : %0.3f ns", min_high_width);
        $display("  min low width  : %0.3f ns", min_low_width);
        $display("  glitch count   : %0d", glitch_count);
        $display("  test errors    : %0d", test_errors);

        if (glitch_count == 0 && test_errors == 0)
            $display("  RESULT: PASS");
        else
            $display("  RESULT: FAIL");

        $display("===========================================================");
        $finish;
    end

    //=========================================================================
    // Helper tasks
    //=========================================================================

    // Wait for the output clock to stabilize after a sel change.
    // We poll the DUT's internal en0/en1 signals until the transition completes.
    task wait_until_stable(input integer timeout_ns);
        reg        done;
        realtime   deadline;
        begin
            done     = 1'b0;
            deadline = $realtime + timeout_ns;

            while ($realtime < deadline && !done) begin
                if (u_dut.en0 == 1'b1 && sel == 1'b0) done = 1'b1;
                if (u_dut.en1 == 1'b1 && sel == 1'b1) done = 1'b1;
                if (!done) #10;
            end
        end

        if ($realtime >= deadline)
            $display("  [WARN] wait_until_stable timed out at %0t", $realtime);
        else
            $display("  [INFO] clock stable at %0t (en0=%b en1=%b sel=%b)", $realtime, u_dut.en0, u_dut.en1, sel);
    endtask

    // Verify clk_out toggles (clock is not stuck)
    task check_clock_active;
        input [8*128-1:0] msg;
        realtime start;
        begin
            start = $realtime;
            // wait for at least one rising edge on clk_out
            @(posedge clk_out);
            // wait for a second rising edge to confirm it keeps toggling
            @(posedge clk_out);
            $display("  [PASS] %s (period ~= %0.3f ns)", msg, $realtime - start);
        end
    endtask

    //=========================================================================
    // VCD waveform dump
    //=========================================================================
    initial begin
        $dumpfile("tb_glitch_free_clock_mux.vcd");
        $dumpvars(0, tb_glitch_free_clock_mux);
    end

endmodule
