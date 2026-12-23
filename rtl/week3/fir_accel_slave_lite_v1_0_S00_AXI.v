`timescale 1 ns / 1 ps

// 16-tap FIR accelerator, AXI4-Lite slave, pipelined (1 sample per clock).
//
// 0x000 CTRL   [0] START(W1P) [1] SOFT_RESET(W1P) [8] BUSY(RO) [9] DONE(W1C)
// 0x004 LEN    1..256
// 0x008 CYCLE_COUNT (busy clocks of the last run)
// 0x00C ID_VER
// 0x010-0x04C COEFF[0..15]   0x400-0x7FC DIN[0..255]   0x800-0xBFC DOUT[0..255]

module fir_accel_slave_lite_v1_0_S00_AXI #
(
    parameter integer C_S_AXI_DATA_WIDTH = 32,
    parameter integer C_S_AXI_ADDR_WIDTH = 12
)
(
    input  wire S_AXI_ACLK,
    input  wire S_AXI_ARESETN,

    input  wire [C_S_AXI_ADDR_WIDTH-1:0] S_AXI_AWADDR,
    input  wire [2:0] S_AXI_AWPROT,
    input  wire S_AXI_AWVALID,
    output wire S_AXI_AWREADY,

    input  wire [C_S_AXI_DATA_WIDTH-1:0] S_AXI_WDATA,
    input  wire [(C_S_AXI_DATA_WIDTH/8)-1:0] S_AXI_WSTRB,
    input  wire S_AXI_WVALID,
    output wire S_AXI_WREADY,

    output wire [1:0] S_AXI_BRESP,
    output wire S_AXI_BVALID,
    input  wire S_AXI_BREADY,

    input  wire [C_S_AXI_ADDR_WIDTH-1:0] S_AXI_ARADDR,
    input  wire [2:0] S_AXI_ARPROT,
    input  wire S_AXI_ARVALID,
    output wire S_AXI_ARREADY,

    output wire [C_S_AXI_DATA_WIDTH-1:0] S_AXI_RDATA,
    output wire [1:0] S_AXI_RRESP,
    output wire S_AXI_RVALID,
    input  wire S_AXI_RREADY
);

    localparam [31:0] ID_VER = 32'h5431_0100;
    localparam integer STAGES = 9;

    integer i;

    // ------------------------------------------------------------
    // Engine control signals
    // ------------------------------------------------------------
    reg        busy;
    reg        done;
    reg [8:0]  len_reg;
    reg [8:0]  active_len;
    reg [8:0]  rd_index;
    reg [8:0]  wr_index;
    reg [31:0] run_count;
    reg [31:0] cycle_count;
    reg [STAGES:1] vld;

    // ------------------------------------------------------------
    // AXI write: address and data accepted together
    // ------------------------------------------------------------
    reg awready;
    reg bvalid;

    assign S_AXI_AWREADY = awready;
    assign S_AXI_WREADY  = awready;
    assign S_AXI_BVALID  = bvalid;
    assign S_AXI_BRESP   = 2'b00;

    wire wr_fire = awready && S_AXI_AWVALID && S_AXI_WVALID;

    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            awready <= 1'b0;
            bvalid  <= 1'b0;
        end else begin
            awready <= !awready && !bvalid && S_AXI_AWVALID && S_AXI_WVALID;
            if (wr_fire)
                bvalid <= 1'b1;
            else if (S_AXI_BREADY)
                bvalid <= 1'b0;
        end
    end

    // ------------------------------------------------------------
    // Write decode (word address)
    // ------------------------------------------------------------
    wire [9:0] waddr = S_AXI_AWADDR[11:2];

    wire sel_ctrl  = (waddr == 10'h000);
    wire sel_len   = (waddr == 10'h001);
    wire sel_coeff = (waddr >= 10'h004) && (waddr <= 10'h013);
    wire sel_din   = (waddr[9:8] == 2'b01);

    wire soft_reset = wr_fire && sel_ctrl && S_AXI_WSTRB[0] && S_AXI_WDATA[1];
    wire start      = wr_fire && sel_ctrl && S_AXI_WSTRB[0] && S_AXI_WDATA[0]
                      && !busy && !soft_reset;
    wire clear_done = wr_fire && sel_ctrl && S_AXI_WSTRB[1] && S_AXI_WDATA[9];

    wire [1:0] din_we = (wr_fire && sel_din && !busy) ? S_AXI_WSTRB[1:0] : 2'b00;

    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN)
            len_reg <= 9'd256;
        else if (wr_fire && sel_len && !busy) begin
            if (S_AXI_WDATA[8:0] == 9'd0 || S_AXI_WDATA[8:0] > 9'd256)
                len_reg <= 9'd256;
            else
                len_reg <= S_AXI_WDATA[8:0];
        end
    end

    // Coefficients stay in flip-flops: all 16 are needed every clock
    reg signed [15:0] coeff [0:15];
    wire [3:0] coeff_windex = waddr[3:0] - 4'd4;

    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            for (i = 0; i < 16; i = i + 1)
                coeff[i] <= 16'sd0;
        end else if (wr_fire && sel_coeff && !busy) begin
            if (S_AXI_WSTRB[0]) coeff[coeff_windex][7:0]  <= S_AXI_WDATA[7:0];
            if (S_AXI_WSTRB[1]) coeff[coeff_windex][15:8] <= S_AXI_WDATA[15:8];
        end
    end

    // ------------------------------------------------------------
    // AXI read: ACCEPT -> FETCH (block RAM) -> RESPOND
    // ------------------------------------------------------------
    reg        arready;
    reg        rfetch;
    reg        rvalid;
    reg [9:0]  raddr;
    reg [31:0] rdata;

    assign S_AXI_ARREADY = arready;
    assign S_AXI_RVALID  = rvalid;
    assign S_AXI_RDATA   = rdata;
    assign S_AXI_RRESP   = 2'b00;

    wire rd_fire = arready && S_AXI_ARVALID;

    // One wait clock after the address handshake for the block RAM read
    reg raddr_wait;
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN)
            raddr_wait <= 1'b0;
        else
            raddr_wait <= rd_fire;
    end

    // ------------------------------------------------------------
    // Block RAMs (not cleared by reset)
    // din is duplicated: one copy for the engine, one for AXI readback
    // ------------------------------------------------------------
    (* ram_style = "block" *) reg [15:0] din_eng [0:255];
    (* ram_style = "block" *) reg [15:0] din_axi [0:255];
    (* ram_style = "block" *) reg [15:0] dout_mem [0:255];

    reg [15:0] din_q;
    reg [15:0] din_rq;
    reg [15:0] dout_rq;

    initial begin
        for (i = 0; i < 256; i = i + 1) begin
            din_eng[i]  = 16'd0;
            din_axi[i]  = 16'd0;
            dout_mem[i] = 16'd0;
        end
    end

    always @(posedge S_AXI_ACLK) begin
        if (din_we[0]) din_eng[waddr[7:0]][7:0]  <= S_AXI_WDATA[7:0];
        if (din_we[1]) din_eng[waddr[7:0]][15:8] <= S_AXI_WDATA[15:8];
        din_q <= din_eng[rd_index[7:0]];
    end

    always @(posedge S_AXI_ACLK) begin
        if (din_we[0]) din_axi[waddr[7:0]][7:0]  <= S_AXI_WDATA[7:0];
        if (din_we[1]) din_axi[waddr[7:0]][15:8] <= S_AXI_WDATA[15:8];
        din_rq <= din_axi[raddr[7:0]];
    end

    // ------------------------------------------------------------
    // FIR datapath
    // ------------------------------------------------------------
    reg signed [15:0] x [0:15];              // delay line
    (* use_dsp = "yes" *) reg signed [31:0] mult [0:15];
    reg signed [31:0] prod [0:15];
    reg signed [32:0] sum1 [0:7];
    reg signed [33:0] sum2 [0:3];
    reg signed [34:0] sum3 [0:1];
    reg signed [35:0] sum4;
    reg signed [35:0] rounded;

    always @(posedge S_AXI_ACLK) begin
        if (start) begin
            for (i = 0; i < 16; i = i + 1)
                x[i] <= 16'sd0;
        end else if (vld[1]) begin
            x[0] <= din_q;
            for (i = 1; i < 16; i = i + 1)
                x[i] <= x[i-1];
        end

        for (i = 0; i < 16; i = i + 1) begin
            mult[i] <= x[i] * coeff[i];
            prod[i] <= mult[i];
        end

        for (i = 0; i < 8; i = i + 1)
            sum1[i] <= prod[2*i] + prod[2*i+1];
        for (i = 0; i < 4; i = i + 1)
            sum2[i] <= sum1[2*i] + sum1[2*i+1];
        for (i = 0; i < 2; i = i + 1)
            sum3[i] <= sum2[2*i] + sum2[2*i+1];

        sum4    <= sum3[0] + sum3[1];
        rounded <= sum4 + 36'sd16384;
    end

    // Q2.30 -> Q1.15 with saturation: result is rounded[35:15].
    // It fits in 16 bits only if bits [35:30] are all equal.
    wire fits = (rounded[35:30] == 6'b000000) || (rounded[35:30] == 6'b111111);
    wire [15:0] result = fits ? rounded[30:15] :
                         rounded[35] ? 16'h8000 : 16'h7FFF;

    wire dout_we = vld[STAGES];

    always @(posedge S_AXI_ACLK) begin
        if (dout_we)
            dout_mem[wr_index[7:0]] <= result;
        dout_rq <= dout_mem[raddr[7:0]];
    end

    // ------------------------------------------------------------
    // Engine control
    // ------------------------------------------------------------
    wire issue = busy && (rd_index < active_len);
    wire last  = dout_we && (wr_index == active_len - 1'b1);

    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            busy        <= 1'b0;
            done        <= 1'b0;
            vld         <= {STAGES{1'b0}};
            rd_index    <= 9'd0;
            wr_index    <= 9'd0;
            active_len  <= 9'd256;
            run_count   <= 32'd0;
            cycle_count <= 32'd0;
        end else if (soft_reset) begin
            busy        <= 1'b0;
            done        <= 1'b0;
            vld         <= {STAGES{1'b0}};
            rd_index    <= 9'd0;
            wr_index    <= 9'd0;
            run_count   <= 32'd0;
            cycle_count <= 32'd0;
        end else if (start) begin
            busy        <= 1'b1;
            done        <= 1'b0;
            vld         <= {STAGES{1'b0}};
            rd_index    <= 9'd0;
            wr_index    <= 9'd0;
            active_len  <= len_reg;
            run_count   <= 32'd0;
            cycle_count <= 32'd0;
        end else begin
            vld <= {vld[STAGES-1:1], issue};

            if (clear_done) done      <= 1'b0;
            if (busy)       run_count <= run_count + 1'b1;
            if (issue)      rd_index  <= rd_index + 1'b1;
            if (dout_we)    wr_index  <= wr_index + 1'b1;

            if (last) begin
                busy        <= 1'b0;
                done        <= 1'b1;
                cycle_count <= run_count + 1'b1;
            end
        end
    end

    // ------------------------------------------------------------
    // Read FSM and registered read mux
    // ------------------------------------------------------------
    wire [3:0] coeff_rindex = raddr[3:0] - 4'd4;

    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            arready <= 1'b0;
            rfetch  <= 1'b0;
            rvalid  <= 1'b0;
            raddr   <= 10'd0;
            rdata   <= 32'd0;
        end else begin
            arready <= !arready && !rfetch && !rvalid && !raddr_wait && S_AXI_ARVALID;

            if (rd_fire)
                raddr <= S_AXI_ARADDR[11:2];

            rfetch <= raddr_wait;

            if (rfetch) begin
                rvalid <= 1'b1;
                if (raddr == 10'h000)
                    rdata <= {22'd0, done, busy, 8'd0};
                else if (raddr == 10'h001)
                    rdata <= {23'd0, len_reg};
                else if (raddr == 10'h002)
                    rdata <= cycle_count;
                else if (raddr == 10'h003)
                    rdata <= ID_VER;
                else if (raddr >= 10'h004 && raddr <= 10'h013)
                    rdata <= {{16{coeff[coeff_rindex][15]}}, coeff[coeff_rindex]};
                else if (raddr[9:8] == 2'b01)
                    rdata <= {{16{din_rq[15]}}, din_rq};
                else if (raddr[9:8] == 2'b10)
                    rdata <= {{16{dout_rq[15]}}, dout_rq};
                else
                    rdata <= 32'd0;
            end else if (S_AXI_RREADY) begin
                rvalid <= 1'b0;
            end
        end
    end

endmodule
