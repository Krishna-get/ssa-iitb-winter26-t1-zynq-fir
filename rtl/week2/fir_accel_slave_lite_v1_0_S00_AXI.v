`timescale 1 ns / 1 ps

module fir_accel_slave_lite_v1_0_S00_AXI #
(
    // Users to add parameters here

    // User parameters ends
    // Do not modify the parameters beyond this line

    // Width of S_AXI data bus
    parameter integer C_S_AXI_DATA_WIDTH = 32,
    // Width of S_AXI address bus
    parameter integer C_S_AXI_ADDR_WIDTH = 12
)
(
    // Users to add ports here

    // User ports ends
    // Do not modify the ports beyond this line

    // Global Clock Signal
    input wire S_AXI_ACLK,
    // Global Reset Signal. This Signal is Active LOW
    input wire S_AXI_ARESETN,

    // Write address
    input wire [C_S_AXI_ADDR_WIDTH-1:0] S_AXI_AWADDR,
    input wire [2:0] S_AXI_AWPROT,
    input wire S_AXI_AWVALID,
    output wire S_AXI_AWREADY,

    // Write data
    input wire [C_S_AXI_DATA_WIDTH-1:0] S_AXI_WDATA,
    input wire [(C_S_AXI_DATA_WIDTH/8)-1:0] S_AXI_WSTRB,
    input wire S_AXI_WVALID,
    output wire S_AXI_WREADY,

    // Write response
    output wire [1:0] S_AXI_BRESP,
    output wire S_AXI_BVALID,
    input wire S_AXI_BREADY,

    // Read address
    input wire [C_S_AXI_ADDR_WIDTH-1:0] S_AXI_ARADDR,
    input wire [2:0] S_AXI_ARPROT,
    input wire S_AXI_ARVALID,
    output wire S_AXI_ARREADY,

    // Read data
    output wire [C_S_AXI_DATA_WIDTH-1:0] S_AXI_RDATA,
    output wire [1:0] S_AXI_RRESP,
    output wire S_AXI_RVALID,
    input wire S_AXI_RREADY
);

    // ------------------------------------------------------------
    // AXI4-Lite signals
    // ------------------------------------------------------------

    reg [C_S_AXI_ADDR_WIDTH-1:0] axi_awaddr;
    reg axi_awready;
    reg axi_wready;
    reg [1:0] axi_bresp;
    reg axi_bvalid;

    reg [C_S_AXI_ADDR_WIDTH-1:0] axi_araddr;
    reg axi_arready;
    reg [1:0] axi_rresp;
    reg axi_rvalid;

    assign S_AXI_AWREADY = axi_awready;
    assign S_AXI_WREADY  = axi_wready;
    assign S_AXI_BRESP   = axi_bresp;
    assign S_AXI_BVALID  = axi_bvalid;

    assign S_AXI_ARREADY = axi_arready;
    assign S_AXI_RRESP   = axi_rresp;
    assign S_AXI_RVALID  = axi_rvalid;

    // ------------------------------------------------------------
    // Register map
    // ------------------------------------------------------------

    // 0x000 CTRL
    // bit 0 : START       (write-one pulse)
    // bit 1 : SOFT_RESET  (write-one pulse)
    // bit 8 : BUSY        (read only)
    // bit 9 : DONE        (read only / write-one-clear)

    // 0x004 LEN
    // 0x008 STATUS / CYCLE_COUNT
    // 0x00C ID_VER

    reg [31:0] slv_reg0;
    reg [31:0] slv_reg1;
    reg [31:0] slv_reg2;
    reg [31:0] slv_reg3;

    // ------------------------------------------------------------
    // FIR memories
    // ------------------------------------------------------------

    reg signed [15:0] coeff_mem [0:15];
    reg signed [15:0] din_mem   [0:255];
    reg signed [15:0] dout_mem  [0:255];

    // ------------------------------------------------------------
    // FIR engine
    // ------------------------------------------------------------

    localparam FIR_IDLE = 1'b0;
    localparam FIR_RUN  = 1'b1;

    reg fir_state;

    reg [8:0] sample_index;
    reg [8:0] active_len;

    reg [31:0] cycle_count;

    reg signed [35:0] accumulator;
    reg signed [35:0] scaled_value;

    integer tap_index;
    integer byte_index;
    integer mem_index;
    integer reset_index;

    reg start_request;
    reg soft_reset_request;

    // ------------------------------------------------------------
    // AXI write state machine
    // ------------------------------------------------------------

    reg [1:0] state_write;

    localparam Idle  = 2'b00;
    localparam Waddr = 2'b10;
    localparam Wdata = 2'b11;

    always @(posedge S_AXI_ACLK)
    begin
        if (!S_AXI_ARESETN)
        begin
            axi_awready <= 1'b0;
            axi_wready  <= 1'b0;
            axi_bvalid  <= 1'b0;
            axi_bresp   <= 2'b00;
            axi_awaddr  <= {C_S_AXI_ADDR_WIDTH{1'b0}};
            state_write <= Idle;
        end
        else
        begin
            case (state_write)

                Idle:
                begin
                    axi_awready <= 1'b1;
                    axi_wready  <= 1'b1;
                    state_write <= Waddr;
                end

                Waddr:
                begin
                    if (S_AXI_AWVALID && S_AXI_AWREADY)
                    begin
                        axi_awaddr <= S_AXI_AWADDR;

                        if (S_AXI_WVALID)
                        begin
                            axi_awready <= 1'b1;
                            state_write <= Waddr;
                            axi_bvalid  <= 1'b1;
                        end
                        else
                        begin
                            axi_awready <= 1'b0;
                            state_write <= Wdata;

                            if (S_AXI_BREADY && axi_bvalid)
                                axi_bvalid <= 1'b0;
                        end
                    end
                    else
                    begin
                        if (S_AXI_BREADY && axi_bvalid)
                            axi_bvalid <= 1'b0;
                    end
                end

                Wdata:
                begin
                    if (S_AXI_WVALID)
                    begin
                        state_write <= Waddr;
                        axi_bvalid  <= 1'b1;
                        axi_awready <= 1'b1;
                    end
                    else
                    begin
                        if (S_AXI_BREADY && axi_bvalid)
                            axi_bvalid <= 1'b0;
                    end
                end

                default:
                    state_write <= Idle;

            endcase
        end
    end

    // ------------------------------------------------------------
    // Register writes + FIR engine
    // ------------------------------------------------------------

    always @(posedge S_AXI_ACLK)
    begin
        if (!S_AXI_ARESETN)
        begin
            slv_reg0 <= 32'h0000_0000;
            slv_reg1 <= 32'h0000_0100;
            slv_reg2 <= 32'h0000_0000;
            slv_reg3 <= 32'h5431_0100;

            fir_state   <= FIR_IDLE;
            sample_index <= 9'd0;
            active_len   <= 9'd256;
            cycle_count  <= 32'd0;

            accumulator <= 36'sd0;
            scaled_value <= 36'sd0;

            start_request      <= 1'b0;
            soft_reset_request <= 1'b0;

            for (reset_index = 0;
                 reset_index < 16;
                 reset_index = reset_index + 1)
            begin
                coeff_mem[reset_index] <= 16'sd0;
            end

            for (reset_index = 0;
                 reset_index < 256;
                 reset_index = reset_index + 1)
            begin
                din_mem[reset_index]  <= 16'sd0;
                dout_mem[reset_index] <= 16'sd0;
            end
        end
        else
        begin
            // START and SOFT_RESET are pulses.
            start_request      <= 1'b0;
            soft_reset_request <= 1'b0;

            // ----------------------------------------------------
            // AXI writes
            // ----------------------------------------------------

            if (S_AXI_WVALID)
            begin
                // CTRL - 0x000
                if (((S_AXI_AWVALID) ?
                     S_AXI_AWADDR : axi_awaddr) == 12'h000)
                begin

                    // START
                    if (S_AXI_WSTRB[0] &&
                        S_AXI_WDATA[0] &&
                        (fir_state == FIR_IDLE))
                    begin
                        start_request <= 1'b1;
                    end

                    // SOFT_RESET
                    if (S_AXI_WSTRB[0] &&
                        S_AXI_WDATA[1])
                    begin
                        soft_reset_request <= 1'b1;
                    end

                    // DONE write-one-clear
                    if (S_AXI_WSTRB[1] &&
                        S_AXI_WDATA[9])
                    begin
                        slv_reg0[9] <= 1'b0;
                    end
                end

                // LEN - 0x004
                else if (((S_AXI_AWVALID) ?
                          S_AXI_AWADDR : axi_awaddr) == 12'h004)
                begin
                    if (fir_state == FIR_IDLE)
                    begin
                        if (S_AXI_WDATA[8:0] == 9'd0)
                            slv_reg1 <= 32'h0000_0100;
                        else if (S_AXI_WDATA[8:0] > 9'd256)
                            slv_reg1 <= 32'h0000_0100;
                        else
                            slv_reg1 <=
                                {23'd0, S_AXI_WDATA[8:0]};
                    end
                end

                // COEFF[0..15] - 0x010 to 0x04C
                else if ((((S_AXI_AWVALID) ?
                           S_AXI_AWADDR : axi_awaddr) >= 12'h010) &&
                         (((S_AXI_AWVALID) ?
                           S_AXI_AWADDR : axi_awaddr) <= 12'h04C))
                begin
                    if (fir_state == FIR_IDLE)
                    begin
                        mem_index =
                            (((S_AXI_AWVALID) ?
                              S_AXI_AWADDR : axi_awaddr)
                              - 12'h010) >> 2;

                        if (S_AXI_WSTRB[0])
                            coeff_mem[mem_index][7:0]
                                <= S_AXI_WDATA[7:0];

                        if (S_AXI_WSTRB[1])
                            coeff_mem[mem_index][15:8]
                                <= S_AXI_WDATA[15:8];
                    end
                end

                // DIN[0..255] - 0x400 to 0x7FC
                else if ((((S_AXI_AWVALID) ?
                           S_AXI_AWADDR : axi_awaddr) >= 12'h400) &&
                         (((S_AXI_AWVALID) ?
                           S_AXI_AWADDR : axi_awaddr) <= 12'h7FC))
                begin
                    if (fir_state == FIR_IDLE)
                    begin
                        mem_index =
                            (((S_AXI_AWVALID) ?
                              S_AXI_AWADDR : axi_awaddr)
                              - 12'h400) >> 2;

                        if (S_AXI_WSTRB[0])
                            din_mem[mem_index][7:0]
                                <= S_AXI_WDATA[7:0];

                        if (S_AXI_WSTRB[1])
                            din_mem[mem_index][15:8]
                                <= S_AXI_WDATA[15:8];
                    end
                end
            end

            // ----------------------------------------------------
            // SOFT RESET
            // ----------------------------------------------------

            if (soft_reset_request)
            begin
                fir_state    <= FIR_IDLE;
                sample_index <= 9'd0;
                cycle_count  <= 32'd0;

                slv_reg0[8] <= 1'b0; // BUSY
                slv_reg0[9] <= 1'b0; // DONE
                slv_reg2    <= 32'd0;
            end

            // ----------------------------------------------------
            // START FIR
            // ----------------------------------------------------

            else if (start_request)
            begin
                fir_state    <= FIR_RUN;
                sample_index <= 9'd0;
                cycle_count  <= 32'd0;

                if ((slv_reg1[8:0] == 9'd0) ||
                    (slv_reg1[8:0] > 9'd256))
                    active_len <= 9'd256;
                else
                    active_len <= slv_reg1[8:0];

                slv_reg0[8] <= 1'b1; // BUSY
                slv_reg0[9] <= 1'b0; // DONE

                slv_reg2 <= 32'd0;
            end

            // ----------------------------------------------------
            // FIR computation
            // ----------------------------------------------------

            else if (fir_state == FIR_RUN)
            begin
                accumulator = 36'sd0;

                for (tap_index = 0;
                     tap_index < 16;
                     tap_index = tap_index + 1)
                begin
                    if (sample_index >= tap_index)
                    begin
                        accumulator =
                            accumulator +
                            ($signed(din_mem[
                                sample_index - tap_index
                            ]) *
                             $signed(coeff_mem[tap_index]));
                    end
                end

                // Q2.30 -> Q1.15
                // Frozen Week-1 rule:
                // scaled = (acc + 16384) >>> 15
                scaled_value =
                    (accumulator + 36'sd16384) >>> 15;

                // Saturate to signed 16-bit range
                if (scaled_value > 36'sd32767)
                    dout_mem[sample_index] <= 16'sh7FFF;

                else if (scaled_value < -36'sd32768)
                    dout_mem[sample_index] <= 16'sh8000;

                else
                    dout_mem[sample_index]
                        <= scaled_value[15:0];

                cycle_count <= cycle_count + 1'b1;

                // Last sample
                if (sample_index == (active_len - 1'b1))
                begin
                    fir_state <= FIR_IDLE;

                    slv_reg0[8] <= 1'b0; // BUSY
                    slv_reg0[9] <= 1'b1; // DONE

                    slv_reg2 <= cycle_count + 1'b1;

                    sample_index <= 9'd0;
                end
                else
                begin
                    sample_index <= sample_index + 1'b1;
                end
            end
        end
    end

    // ------------------------------------------------------------
    // AXI read state machine
    // ------------------------------------------------------------

    reg [1:0] state_read;

    localparam Raddr = 2'b10;
    localparam Rdata = 2'b11;

    always @(posedge S_AXI_ACLK)
    begin
        if (!S_AXI_ARESETN)
        begin
            axi_arready <= 1'b0;
            axi_rvalid  <= 1'b0;
            axi_rresp   <= 2'b00;
            axi_araddr  <= {C_S_AXI_ADDR_WIDTH{1'b0}};
            state_read  <= Idle;
        end
        else
        begin
            case (state_read)

                Idle:
                begin
                    axi_arready <= 1'b1;
                    state_read  <= Raddr;
                end

                Raddr:
                begin
                    if (S_AXI_ARVALID && S_AXI_ARREADY)
                    begin
                        state_read  <= Rdata;
                        axi_araddr  <= S_AXI_ARADDR;
                        axi_rvalid  <= 1'b1;
                        axi_arready <= 1'b0;
                    end
                end

                Rdata:
                begin
                    if (S_AXI_RVALID && S_AXI_RREADY)
                    begin
                        axi_rvalid  <= 1'b0;
                        axi_arready <= 1'b1;
                        state_read  <= Raddr;
                    end
                end

                default:
                    state_read <= Idle;

            endcase
        end
    end

    // ------------------------------------------------------------
    // AXI read decode
    // ------------------------------------------------------------

    assign S_AXI_RDATA =

        (axi_araddr == 12'h000) ?
            slv_reg0 :

        (axi_araddr == 12'h004) ?
            slv_reg1 :

        (axi_araddr == 12'h008) ?
            slv_reg2 :

        (axi_araddr == 12'h00C) ?
            slv_reg3 :

        ((axi_araddr >= 12'h010) &&
         (axi_araddr <= 12'h04C)) ?

            {{16{
                coeff_mem[
                    (axi_araddr - 12'h010) >> 2
                ][15]
            }},
            coeff_mem[
                (axi_araddr - 12'h010) >> 2
            ]} :

        ((axi_araddr >= 12'h400) &&
         (axi_araddr <= 12'h7FC)) ?

            {{16{
                din_mem[
                    (axi_araddr - 12'h400) >> 2
                ][15]
            }},
            din_mem[
                (axi_araddr - 12'h400) >> 2
            ]} :

        ((axi_araddr >= 12'h800) &&
         (axi_araddr <= 12'hBFC)) ?

            {{16{
                dout_mem[
                    (axi_araddr - 12'h800) >> 2
                ][15]
            }},
            dout_mem[
                (axi_araddr - 12'h800) >> 2
            ]} :

        32'h0000_0000;

    // Add user logic here

    // User logic ends

endmodule