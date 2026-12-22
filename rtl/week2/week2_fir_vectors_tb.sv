`timescale 1ns / 1ps

module week2_fir_vectors_tb;

    reg clk = 0;
    reg resetn = 0;

    reg  [11:0] awaddr;
    reg  [2:0]  awprot;
    reg         awvalid;
    wire        awready;

    reg  [31:0] wdata;
    reg  [3:0]  wstrb;
    reg         wvalid;
    wire        wready;

    wire [1:0]  bresp;
    wire        bvalid;
    reg         bready;

    reg  [11:0] araddr;
    reg  [2:0]  arprot;
    reg         arvalid;
    wire        arready;

    wire [31:0] rdata;
    wire [1:0]  rresp;
    wire        rvalid;
    reg         rready;

    integer errors;
    integer i;
    integer j;
    integer block;
    integer seed;

    integer test_errors;

    reg signed [15:0] coeff [0:15];
    reg signed [15:0] input_samples [0:255];

    reg signed [63:0] golden_acc;
    reg signed [63:0] golden_scaled;
    reg signed [15:0] golden_output;

    reg [31:0] read_data;

    always #5 clk = ~clk;

    // ============================================================
    // DUT
    // ============================================================

    fir_accel DUT (
        .s00_axi_aclk(clk),
        .s00_axi_aresetn(resetn),

        .s00_axi_awaddr(awaddr),
        .s00_axi_awprot(awprot),
        .s00_axi_awvalid(awvalid),
        .s00_axi_awready(awready),

        .s00_axi_wdata(wdata),
        .s00_axi_wstrb(wstrb),
        .s00_axi_wvalid(wvalid),
        .s00_axi_wready(wready),

        .s00_axi_bresp(bresp),
        .s00_axi_bvalid(bvalid),
        .s00_axi_bready(bready),

        .s00_axi_araddr(araddr),
        .s00_axi_arprot(arprot),
        .s00_axi_arvalid(arvalid),
        .s00_axi_arready(arready),

        .s00_axi_rdata(rdata),
        .s00_axi_rresp(rresp),
        .s00_axi_rvalid(rvalid),
        .s00_axi_rready(rready)
    );

    // ============================================================
    // AXI WRITE
    // ============================================================

    task axi_write;
        input [11:0] address;
        input [31:0] data;

        begin
            @(posedge clk);

            awaddr  <= address;
            awvalid <= 1'b1;

            wdata   <= data;
            wstrb   <= 4'b1111;
            wvalid  <= 1'b1;

            while (!(awready && wready))
                @(posedge clk);

            @(posedge clk);

            awvalid <= 1'b0;
            wvalid  <= 1'b0;

            bready <= 1'b1;

            while (!bvalid)
                @(posedge clk);

            @(posedge clk);
            bready <= 1'b0;
        end
    endtask

    // ============================================================
    // AXI READ
    // ============================================================

    task axi_read;
        input  [11:0] address;
        output [31:0] data;

        begin
            @(posedge clk);

            araddr  <= address;
            arvalid <= 1'b1;
            rready  <= 1'b1;

            while (!arready)
                @(posedge clk);

            @(posedge clk);
            arvalid <= 1'b0;

            while (!rvalid)
                @(posedge clk);

            data = rdata;

            @(posedge clk);
            rready <= 1'b0;
        end
    endtask

    // ============================================================
    // CLEAR SOFTWARE ARRAYS
    // ============================================================

    task clear_vectors;
        begin
            for (i = 0; i < 16; i = i + 1)
                coeff[i] = 16'sd0;

            for (i = 0; i < 256; i = i + 1)
                input_samples[i] = 16'sd0;
        end
    endtask

    // ============================================================
    // GOLDEN FIR
    //
    // Same arithmetic frozen in Week 1:
    //
    // acc = sum(h[k] * x[n-k])
    // scaled = (acc + 16384) >>> 15
    // saturation to signed 16-bit
    // ============================================================

    task calculate_golden;
        input integer sample_number;

        begin
            golden_acc = 64'sd0;

            for (j = 0; j < 16; j = j + 1)
            begin
                if (sample_number >= j)
                begin
                    golden_acc =
                        golden_acc +
                        ($signed(input_samples[sample_number-j]) *
                         $signed(coeff[j]));
                end
            end

            golden_scaled =
                (golden_acc + 64'sd16384) >>> 15;

            if (golden_scaled > 64'sd32767)
                golden_output = 16'sh7FFF;

            else if (golden_scaled < -64'sd32768)
                golden_output = 16'sh8000;

            else
                golden_output = golden_scaled[15:0];
        end
    endtask

    // ============================================================
    // LOAD + RUN + CHECK ONE BLOCK
    // ============================================================

    task run_block;
        input integer length;

        begin
            // LEN
            axi_write(12'h004, length);

            // coefficients
            for (i = 0; i < 16; i = i + 1)
            begin
                axi_write(
                    12'h010 + (i * 4),
                    {{16{coeff[i][15]}}, coeff[i]}
                );
            end

            // input samples
            for (i = 0; i < length; i = i + 1)
            begin
                axi_write(
                    12'h400 + (i * 4),
                    {{16{input_samples[i][15]}},
                      input_samples[i]}
                );
            end

            // START
            axi_write(12'h000, 32'h0000_0001);

            // Poll DONE
            read_data = 32'd0;

            while (read_data[9] == 1'b0)
                axi_read(12'h000, read_data);

            // Check every output
            for (i = 0; i < length; i = i + 1)
            begin
                calculate_golden(i);

                axi_read(
                    12'h800 + (i * 4),
                    read_data
                );

                if ($signed(read_data[15:0]) !==
                    $signed(golden_output))
                begin
                    $display(
                        "ERROR sample=%0d expected=0x%04h actual=0x%04h",
                        i,
                        golden_output,
                        read_data[15:0]
                    );

                    errors = errors + 1;
                    test_errors = test_errors + 1;
                end
            end

            // Clear DONE (W1C)
            axi_write(12'h000, 32'h0000_0200);
        end
    endtask

    // ============================================================
    // MAIN TEST
    // ============================================================

    initial begin

        awaddr  = 0;
        awprot  = 0;
        awvalid = 0;

        wdata   = 0;
        wstrb   = 0;
        wvalid  = 0;
        bready  = 0;

        araddr  = 0;
        arprot  = 0;
        arvalid = 0;
        rready  = 0;

        errors = 0;

        // deterministic random seed
        seed = 32'h12345678;

        $display("");
        $display("============================================");
        $display(" WEEK-2 FIR COMPLETE VERIFICATION");
        $display("============================================");

        // Reset
        resetn = 0;

        repeat (10)
            @(posedge clk);

        resetn = 1;

        repeat (5)
            @(posedge clk);

        // ========================================================
        // TEST 1: ZEROS
        // ========================================================

        $display("");
        $display("TEST 1: ZEROS");

        test_errors = 0;
        clear_vectors();

        // non-zero coefficient ensures zero input is being tested
        coeff[0] = 16'sh4000;
        coeff[1] = 16'sh2000;
        coeff[2] = -16'sh1000;

        run_block(32);

        if (test_errors == 0)
            $display("TEST 1: ZEROS                 PASS");
        else
            $display("TEST 1: ZEROS                 FAIL");

        // ========================================================
        // TEST 2: IMPULSE
        // ========================================================

        $display("");
        $display("TEST 2: IMPULSE");

        test_errors = 0;
        clear_vectors();

        // Arbitrary signed Q1.15 coefficients
        coeff[0]  = 16'sh1000;
        coeff[1]  = 16'sh2000;
        coeff[2]  = 16'sh3000;
        coeff[3]  = 16'sh0800;
        coeff[4]  = -16'sh1000;
        coeff[5]  = 16'sh0400;
        coeff[6]  = -16'sh0800;
        coeff[7]  = 16'sh0200;

        coeff[8]  = 16'sh0100;
        coeff[9]  = -16'sh0100;
        coeff[10] = 16'sh0080;
        coeff[11] = 16'sh0040;
        coeff[12] = -16'sh0040;
        coeff[13] = 16'sh0020;
        coeff[14] = 16'sh0010;
        coeff[15] = -16'sh0010;

        // Q1.15 impulse = approximately +1
        input_samples[0] = 16'sh7FFF;

        run_block(32);

        if (test_errors == 0)
            $display("TEST 2: IMPULSE               PASS");
        else
            $display("TEST 2: IMPULSE               FAIL");

        // ========================================================
        // TEST 3: MAX SATURATION
        // ========================================================

        $display("");
        $display("TEST 3: MAX SATURATION");

        test_errors = 0;
        clear_vectors();

        // Deliberately force positive accumulator saturation.
        for (i = 0; i < 16; i = i + 1)
            coeff[i] = 16'sh7FFF;

        for (i = 0; i < 32; i = i + 1)
            input_samples[i] = 16'sh7FFF;

        run_block(32);

        if (test_errors == 0)
            $display("TEST 3: MAX SATURATION        PASS");
        else
            $display("TEST 3: MAX SATURATION        FAIL");

        // ========================================================
        // TEST 4: ALTERNATING MAX/MIN
        // ========================================================

        $display("");
        $display("TEST 4: ALTERNATING MAX/MIN");

        test_errors = 0;
        clear_vectors();

        for (i = 0; i < 16; i = i + 1)
        begin
            if ((i % 2) == 0)
                coeff[i] = 16'sh7FFF;
            else
                coeff[i] = 16'sh8000;
        end

        for (i = 0; i < 64; i = i + 1)
        begin
            if ((i % 2) == 0)
                input_samples[i] = 16'sh7FFF;
            else
                input_samples[i] = 16'sh8000;
        end

        run_block(64);

        if (test_errors == 0)
            $display("TEST 4: ALTERNATING MAX/MIN   PASS");
        else
            $display("TEST 4: ALTERNATING MAX/MIN   FAIL");

        // ========================================================
        // TEST 5: 100 RANDOM BLOCKS
        // ========================================================

        $display("");
        $display("TEST 5: 100 RANDOM BLOCKS");

        test_errors = 0;

        for (block = 0; block < 100; block = block + 1)
        begin
            clear_vectors();

            for (i = 0; i < 16; i = i + 1)
            begin
                coeff[i] = $random(seed);
            end

            for (i = 0; i < 256; i = i + 1)
            begin
                input_samples[i] = $random(seed);
            end

            run_block(256);

            if (((block + 1) % 10) == 0)
                $display(
                    "  Random blocks completed: %0d / 100",
                    block + 1
                );
        end

        if (test_errors == 0)
            $display("TEST 5: 100 RANDOM BLOCKS     PASS");
        else
            $display("TEST 5: 100 RANDOM BLOCKS     FAIL");

        // ========================================================
        // FINAL RESULT
        // ========================================================

        $display("");
        $display("============================================");

        if (errors == 0)
        begin
            $display("TOTAL ERRORS: 0");
            $display("WEEK-2 FIR VERIFICATION: PASS");
        end
        else
        begin
            $display("TOTAL ERRORS: %0d", errors);
            $display("WEEK-2 FIR VERIFICATION: FAIL");
        end

        $display("============================================");

        #100;
        $finish;

    end

endmodule`timescale 1ns / 1ps

module week2_fir_vectors_tb;

    reg clk = 0;
    reg resetn = 0;

    reg  [11:0] awaddr;
    reg  [2:0]  awprot;
    reg         awvalid;
    wire        awready;

    reg  [31:0] wdata;
    reg  [3:0]  wstrb;
    reg         wvalid;
    wire        wready;

    wire [1:0]  bresp;
    wire        bvalid;
    reg         bready;

    reg  [11:0] araddr;
    reg  [2:0]  arprot;
    reg         arvalid;
    wire        arready;

    wire [31:0] rdata;
    wire [1:0]  rresp;
    wire        rvalid;
    reg         rready;

    integer errors;
    integer i;
    integer j;
    integer block;
    integer seed;

    integer test_errors;

    reg signed [15:0] coeff [0:15];
    reg signed [15:0] input_samples [0:255];

    reg signed [63:0] golden_acc;
    reg signed [63:0] golden_scaled;
    reg signed [15:0] golden_output;

    reg [31:0] read_data;

    always #5 clk = ~clk;

    // ============================================================
    // DUT
    // ============================================================

    fir_accel DUT (
        .s00_axi_aclk(clk),
        .s00_axi_aresetn(resetn),

        .s00_axi_awaddr(awaddr),
        .s00_axi_awprot(awprot),
        .s00_axi_awvalid(awvalid),
        .s00_axi_awready(awready),

        .s00_axi_wdata(wdata),
        .s00_axi_wstrb(wstrb),
        .s00_axi_wvalid(wvalid),
        .s00_axi_wready(wready),

        .s00_axi_bresp(bresp),
        .s00_axi_bvalid(bvalid),
        .s00_axi_bready(bready),

        .s00_axi_araddr(araddr),
        .s00_axi_arprot(arprot),
        .s00_axi_arvalid(arvalid),
        .s00_axi_arready(arready),

        .s00_axi_rdata(rdata),
        .s00_axi_rresp(rresp),
        .s00_axi_rvalid(rvalid),
        .s00_axi_rready(rready)
    );

    // ============================================================
    // AXI WRITE
    // ============================================================

    task axi_write;
        input [11:0] address;
        input [31:0] data;

        begin
            @(posedge clk);

            awaddr  <= address;
            awvalid <= 1'b1;

            wdata   <= data;
            wstrb   <= 4'b1111;
            wvalid  <= 1'b1;

            while (!(awready && wready))
                @(posedge clk);

            @(posedge clk);

            awvalid <= 1'b0;
            wvalid  <= 1'b0;

            bready <= 1'b1;

            while (!bvalid)
                @(posedge clk);

            @(posedge clk);
            bready <= 1'b0;
        end
    endtask

    // ============================================================
    // AXI READ
    // ============================================================

    task axi_read;
        input  [11:0] address;
        output [31:0] data;

        begin
            @(posedge clk);

            araddr  <= address;
            arvalid <= 1'b1;
            rready  <= 1'b1;

            while (!arready)
                @(posedge clk);

            @(posedge clk);
            arvalid <= 1'b0;

            while (!rvalid)
                @(posedge clk);

            data = rdata;

            @(posedge clk);
            rready <= 1'b0;
        end
    endtask

    // ============================================================
    // CLEAR SOFTWARE ARRAYS
    // ============================================================

    task clear_vectors;
        begin
            for (i = 0; i < 16; i = i + 1)
                coeff[i] = 16'sd0;

            for (i = 0; i < 256; i = i + 1)
                input_samples[i] = 16'sd0;
        end
    endtask

    // ============================================================
    // GOLDEN FIR
    //
    // Same arithmetic frozen in Week 1:
    //
    // acc = sum(h[k] * x[n-k])
    // scaled = (acc + 16384) >>> 15
    // saturation to signed 16-bit
    // ============================================================

    task calculate_golden;
        input integer sample_number;

        begin
            golden_acc = 64'sd0;

            for (j = 0; j < 16; j = j + 1)
            begin
                if (sample_number >= j)
                begin
                    golden_acc =
                        golden_acc +
                        ($signed(input_samples[sample_number-j]) *
                         $signed(coeff[j]));
                end
            end

            golden_scaled =
                (golden_acc + 64'sd16384) >>> 15;

            if (golden_scaled > 64'sd32767)
                golden_output = 16'sh7FFF;

            else if (golden_scaled < -64'sd32768)
                golden_output = 16'sh8000;

            else
                golden_output = golden_scaled[15:0];
        end
    endtask

    // ============================================================
    // LOAD + RUN + CHECK ONE BLOCK
    // ============================================================

    task run_block;
        input integer length;

        begin
            // LEN
            axi_write(12'h004, length);

            // coefficients
            for (i = 0; i < 16; i = i + 1)
            begin
                axi_write(
                    12'h010 + (i * 4),
                    {{16{coeff[i][15]}}, coeff[i]}
                );
            end

            // input samples
            for (i = 0; i < length; i = i + 1)
            begin
                axi_write(
                    12'h400 + (i * 4),
                    {{16{input_samples[i][15]}},
                      input_samples[i]}
                );
            end

            // START
            axi_write(12'h000, 32'h0000_0001);

            // Poll DONE
            read_data = 32'd0;

            while (read_data[9] == 1'b0)
                axi_read(12'h000, read_data);

            // Check every output
            for (i = 0; i < length; i = i + 1)
            begin
                calculate_golden(i);

                axi_read(
                    12'h800 + (i * 4),
                    read_data
                );

                if ($signed(read_data[15:0]) !==
                    $signed(golden_output))
                begin
                    $display(
                        "ERROR sample=%0d expected=0x%04h actual=0x%04h",
                        i,
                        golden_output,
                        read_data[15:0]
                    );

                    errors = errors + 1;
                    test_errors = test_errors + 1;
                end
            end

            // Clear DONE (W1C)
            axi_write(12'h000, 32'h0000_0200);
        end
    endtask

    // ============================================================
    // MAIN TEST
    // ============================================================

    initial begin

        awaddr  = 0;
        awprot  = 0;
        awvalid = 0;

        wdata   = 0;
        wstrb   = 0;
        wvalid  = 0;
        bready  = 0;

        araddr  = 0;
        arprot  = 0;
        arvalid = 0;
        rready  = 0;

        errors = 0;

        // deterministic random seed
        seed = 32'h12345678;

        $display("");
        $display("============================================");
        $display(" WEEK-2 FIR COMPLETE VERIFICATION");
        $display("============================================");

        // Reset
        resetn = 0;

        repeat (10)
            @(posedge clk);

        resetn = 1;

        repeat (5)
            @(posedge clk);

        // ========================================================
        // TEST 1: ZEROS
        // ========================================================

        $display("");
        $display("TEST 1: ZEROS");

        test_errors = 0;
        clear_vectors();

        // non-zero coefficient ensures zero input is being tested
        coeff[0] = 16'sh4000;
        coeff[1] = 16'sh2000;
        coeff[2] = -16'sh1000;

        run_block(32);

        if (test_errors == 0)
            $display("TEST 1: ZEROS                 PASS");
        else
            $display("TEST 1: ZEROS                 FAIL");

        // ========================================================
        // TEST 2: IMPULSE
        // ========================================================

        $display("");
        $display("TEST 2: IMPULSE");

        test_errors = 0;
        clear_vectors();

        // Arbitrary signed Q1.15 coefficients
        coeff[0]  = 16'sh1000;
        coeff[1]  = 16'sh2000;
        coeff[2]  = 16'sh3000;
        coeff[3]  = 16'sh0800;
        coeff[4]  = -16'sh1000;
        coeff[5]  = 16'sh0400;
        coeff[6]  = -16'sh0800;
        coeff[7]  = 16'sh0200;

        coeff[8]  = 16'sh0100;
        coeff[9]  = -16'sh0100;
        coeff[10] = 16'sh0080;
        coeff[11] = 16'sh0040;
        coeff[12] = -16'sh0040;
        coeff[13] = 16'sh0020;
        coeff[14] = 16'sh0010;
        coeff[15] = -16'sh0010;

        // Q1.15 impulse = approximately +1
        input_samples[0] = 16'sh7FFF;

        run_block(32);

        if (test_errors == 0)
            $display("TEST 2: IMPULSE               PASS");
        else
            $display("TEST 2: IMPULSE               FAIL");

        // ========================================================
        // TEST 3: MAX SATURATION
        // ========================================================

        $display("");
        $display("TEST 3: MAX SATURATION");

        test_errors = 0;
        clear_vectors();

        // Deliberately force positive accumulator saturation.
        for (i = 0; i < 16; i = i + 1)
            coeff[i] = 16'sh7FFF;

        for (i = 0; i < 32; i = i + 1)
            input_samples[i] = 16'sh7FFF;

        run_block(32);

        if (test_errors == 0)
            $display("TEST 3: MAX SATURATION        PASS");
        else
            $display("TEST 3: MAX SATURATION        FAIL");

        // ========================================================
        // TEST 4: ALTERNATING MAX/MIN
        // ========================================================

        $display("");
        $display("TEST 4: ALTERNATING MAX/MIN");

        test_errors = 0;
        clear_vectors();

        for (i = 0; i < 16; i = i + 1)
        begin
            if ((i % 2) == 0)
                coeff[i] = 16'sh7FFF;
            else
                coeff[i] = 16'sh8000;
        end

        for (i = 0; i < 64; i = i + 1)
        begin
            if ((i % 2) == 0)
                input_samples[i] = 16'sh7FFF;
            else
                input_samples[i] = 16'sh8000;
        end

        run_block(64);

        if (test_errors == 0)
            $display("TEST 4: ALTERNATING MAX/MIN   PASS");
        else
            $display("TEST 4: ALTERNATING MAX/MIN   FAIL");

        // ========================================================
        // TEST 5: 100 RANDOM BLOCKS
        // ========================================================

        $display("");
        $display("TEST 5: 100 RANDOM BLOCKS");

        test_errors = 0;

        for (block = 0; block < 100; block = block + 1)
        begin
            clear_vectors();

            for (i = 0; i < 16; i = i + 1)
            begin
                coeff[i] = $random(seed);
            end

            for (i = 0; i < 256; i = i + 1)
            begin
                input_samples[i] = $random(seed);
            end

            run_block(256);

            if (((block + 1) % 10) == 0)
                $display(
                    "  Random blocks completed: %0d / 100",
                    block + 1
                );
        end

        if (test_errors == 0)
            $display("TEST 5: 100 RANDOM BLOCKS     PASS");
        else
            $display("TEST 5: 100 RANDOM BLOCKS     FAIL");

        // ========================================================
        // FINAL RESULT
        // ========================================================

        $display("");
        $display("============================================");

        if (errors == 0)
        begin
            $display("TOTAL ERRORS: 0");
            $display("WEEK-2 FIR VERIFICATION: PASS");
        end
        else
        begin
            $display("TOTAL ERRORS: %0d", errors);
            $display("WEEK-2 FIR VERIFICATION: FAIL");
        end

        $display("============================================");

        #100;
        $finish;

    end

endmodule