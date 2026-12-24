`timescale 1ns/1ps

module week3_fir_1000_random_tb;

    localparam integer N      = 256;
    localparam integer BLOCKS = 1000;

    reg clk = 0;
    reg rstn = 0;

    always #5 clk = ~clk;   // 100 MHz

    // Unused AXI signals
    reg  [11:0] awaddr = 0;
    reg  [2:0]  awprot = 0;
    reg         awvalid = 0;
    wire        awready;

    reg  [31:0] wdata = 0;
    reg  [3:0]  wstrb = 0;
    reg         wvalid = 0;
    wire        wready;

    wire [1:0]  bresp;
    wire        bvalid;
    reg         bready = 0;

    reg  [11:0] araddr = 0;
    reg  [2:0]  arprot = 0;
    reg         arvalid = 0;
    wire        arready;

    wire [31:0] rdata;
    wire [1:0]  rresp;
    wire        rvalid;
    reg         rready = 0;

    fir_accel DUT (
        .s00_axi_aclk(clk),
        .s00_axi_aresetn(rstn),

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

    logic signed [15:0] sample [0:N-1];
    logic signed [15:0] golden [0:N-1];

    integer b;
    integer i;
    integer k;
    integer errors;
    integer block_errors;
    integer passed;

    longint signed acc;
    longint signed shifted;

    // Same fixed coefficient set used for the AXI VIP campaign.
    task load_coefficients;
        begin
            DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.coeff[0]  =  16'sd4096;
            DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.coeff[1]  =  16'sd3072;
            DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.coeff[2]  =  16'sd2048;
            DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.coeff[3]  =  16'sd1024;
            DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.coeff[4]  =  16'sd512;
            DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.coeff[5]  = -16'sd512;
            DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.coeff[6]  = -16'sd1024;
            DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.coeff[7]  = -16'sd2048;
            DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.coeff[8]  = -16'sd1024;
            DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.coeff[9]  = -16'sd512;
            DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.coeff[10] =  16'sd512;
            DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.coeff[11] =  16'sd1024;
            DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.coeff[12] =  16'sd2048;
            DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.coeff[13] =  16'sd1024;
            DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.coeff[14] =  16'sd512;
            DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.coeff[15] =  16'sd256;
        end
    endtask

    task calculate_golden;
        begin
            for (i = 0; i < N; i = i + 1) begin
                acc = 0;

                for (k = 0; k < 16; k = k + 1)
                    if (i >= k)
                        acc = acc +
                              ($signed(sample[i-k]) *
                               $signed(DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.coeff[k]));

                shifted = (acc + 64'sd16384) >>> 15;

                if (shifted > 32767)
                    golden[i] = 16'sh7fff;
                else if (shifted < -32768)
                    golden[i] = 16'sh8000;
                else
                    golden[i] = shifted[15:0];
            end
        end
    endtask

    task run_block;
        begin
            block_errors = 0;

            // Load the actual RTL input RAM directly.
            for (i = 0; i < N; i = i + 1) begin
                DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.din_eng[i] = sample[i];
                DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.din_axi[i] = sample[i];
            end

            calculate_golden();

            // Configure length.
            DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.len_reg = 9'd256;

            // Start by emulating the RTL start state.
            @(negedge clk);

            DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.busy       = 1'b1;
            DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.done       = 1'b0;
            DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.vld        = 9'd0;
            DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.rd_index   = 9'd0;
            DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.wr_index   = 9'd0;
            DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.active_len = 9'd256;
            DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.run_count  = 32'd0;

            // Clear FIR delay line exactly as START does.
            for (i = 0; i < 16; i = i + 1)
                DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.x[i] = 16'sd0;

            // Wait for actual RTL completion.
            wait (DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.done === 1'b1);

            @(posedge clk);

            for (i = 0; i < N; i = i + 1) begin
                if ($signed(DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.dout_mem[i])
                    !== $signed(golden[i])) begin

                    block_errors = block_errors + 1;
                    errors = errors + 1;

                    if (block_errors <= 5)
                        $display(
                            "MISMATCH block=%0d sample=%0d HW=%0d GOLD=%0d",
                            b, i,
                            $signed(DUT.fir_accel_slave_lite_v1_0_S00_AXI_inst.dout_mem[i]),
                            $signed(golden[i])
                        );
                end
            end

            if (block_errors == 0)
                passed = passed + 1;
        end
    endtask

    initial begin

        errors = 0;
        passed = 0;

        $display("==============================================");
        $display(" WEEK-3 FIR 1000-BLOCK DIRECT RTL REGRESSION");
        $display("==============================================");

        repeat (10) @(posedge clk);
        rstn = 1;

        repeat (5) @(posedge clk);

        load_coefficients();

        for (b = 1; b <= BLOCKS; b = b + 1) begin

            for (i = 0; i < N; i = i + 1)
                sample[i] = $signed($urandom);

            run_block();

            if ((b % 100) == 0)
                $display(
                    "Random blocks completed: %0d / %0d  passed=%0d",
                    b, BLOCKS, passed
                );
        end

        $display("");
        $display("==============================================");
        $display(" FINAL RESULT");
        $display("==============================================");
        $display("Random blocks completed : %0d / %0d", BLOCKS, BLOCKS);
        $display("Bit-exact blocks passed : %0d / %0d", passed, BLOCKS);
        $display("TOTAL ERRORS            : %0d", errors);

        if ((passed == BLOCKS) && (errors == 0))
            $display("WEEK-3 1000-BLOCK RTL REGRESSION: PASS");
        else
            $display("WEEK-3 1000-BLOCK RTL REGRESSION: FAIL");

        $display("==============================================");

        $finish;
    end

endmodule
