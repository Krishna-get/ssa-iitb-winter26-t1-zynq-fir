`timescale 1ns / 1ps

module week2_fir_basic_tb;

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

    reg [31:0] read_data;

    // 100 MHz clock
    always #5 clk = ~clk;

    // ------------------------------------------------------------
    // DUT
    // ------------------------------------------------------------

    fir_accel DUT (
        .s00_axi_aclk    (clk),
        .s00_axi_aresetn (resetn),

        .s00_axi_awaddr  (awaddr),
        .s00_axi_awprot  (awprot),
        .s00_axi_awvalid (awvalid),
        .s00_axi_awready (awready),

        .s00_axi_wdata   (wdata),
        .s00_axi_wstrb   (wstrb),
        .s00_axi_wvalid  (wvalid),
        .s00_axi_wready  (wready),

        .s00_axi_bresp   (bresp),
        .s00_axi_bvalid  (bvalid),
        .s00_axi_bready  (bready),

        .s00_axi_araddr  (araddr),
        .s00_axi_arprot  (arprot),
        .s00_axi_arvalid (arvalid),
        .s00_axi_arready (arready),

        .s00_axi_rdata   (rdata),
        .s00_axi_rresp   (rresp),
        .s00_axi_rvalid  (rvalid),
        .s00_axi_rready  (rready)
    );

    // ------------------------------------------------------------
    // AXI WRITE
    // ------------------------------------------------------------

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

    // ------------------------------------------------------------
    // AXI READ
    // ------------------------------------------------------------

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

    // ------------------------------------------------------------
    // TEST
    // ------------------------------------------------------------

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

        $display("========================================");
        $display(" WEEK-2 BASIC FIR FUNCTIONAL TEST");
        $display("========================================");

        // Reset
        resetn = 0;
        repeat (10) @(posedge clk);

        resetn = 1;
        repeat (5) @(posedge clk);

        // --------------------------------------------------------
        // LEN = 2
        // --------------------------------------------------------

        axi_write(12'h004, 32'd2);

        // --------------------------------------------------------
        // h[0] = 0.5 = 0x4000
        // remaining coefficients already reset to zero
        // --------------------------------------------------------

        axi_write(12'h010, 32'h0000_4000);

        // --------------------------------------------------------
        // x[0] = 0.5
        // x[1] = 0.25
        // --------------------------------------------------------

        axi_write(12'h400, 32'h0000_4000);
        axi_write(12'h404, 32'h0000_2000);

        // --------------------------------------------------------
        // START
        // --------------------------------------------------------

        axi_write(12'h000, 32'h0000_0001);

        // Give FIR enough time to finish.
        repeat (20) @(posedge clk);

        // --------------------------------------------------------
        // CTRL
        // --------------------------------------------------------

        axi_read(12'h000, read_data);

        $display("CTRL    = 0x%08h", read_data);

        if ((read_data[8] == 1'b0) &&
            (read_data[9] == 1'b1))
            $display("PASS: BUSY=0 DONE=1");
        else
            $display("FAIL: CTRL expected BUSY=0 DONE=1");

        // --------------------------------------------------------
        // DOUT[0]
        // --------------------------------------------------------

        axi_read(12'h800, read_data);

        $display("DOUT[0] = 0x%08h", read_data);

        if (read_data == 32'h0000_2000)
            $display("PASS: DOUT[0] = 0.25");
        else
            $display("FAIL: DOUT[0] expected 0x00002000");

        // --------------------------------------------------------
        // DOUT[1]
        // --------------------------------------------------------

        axi_read(12'h804, read_data);

        $display("DOUT[1] = 0x%08h", read_data);

        if (read_data == 32'h0000_1000)
            $display("PASS: DOUT[1] = 0.125");
        else
            $display("FAIL: DOUT[1] expected 0x00001000");

        // --------------------------------------------------------
        // STATUS
        // --------------------------------------------------------

        axi_read(12'h008, read_data);

        $display("STATUS  = 0x%08h", read_data);

        $display("========================================");
        $display(" WEEK-2 BASIC FIR TEST COMPLETE");
        $display("========================================");

        #100;
        $finish;
    end

endmodule