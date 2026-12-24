`timescale 1ns / 1ps

import axi_vip_pkg::*;
import design_1_axi_vip_0_0_pkg::*;

module week1_fir_axi_tb;

    design_1_axi_vip_0_0_mst_t master_agent;

    xil_axi_resp_t resp;
    bit [31:0] data;

    design_1_wrapper DUT();

    initial begin

        $display("==========================================");
        $display(" WEEK-1 FIR AXI REGISTER MAP VERIFICATION");
        $display("==========================================");

        master_agent = new(
            "AXI VIP Master",
            DUT.design_1_i.axi_vip_0.inst.IF
        );

        master_agent.start_master();

        #1000;

        // ------------------------------------------------
        // ID_VER
        // ------------------------------------------------
        master_agent.AXI4LITE_READ_BURST(
            32'h43C0_000C,
            3'b000,
            data,
            resp
        );

        $display("ID_VER      = 0x%08h", data);

        if ((data == 32'h5431_0100) &&
            (resp == XIL_AXI_RESP_OKAY))
            $display("PASS: ID_VER");
        else
            $display("FAIL: ID_VER");


        // ------------------------------------------------
        // LEN
        // ------------------------------------------------
        master_agent.AXI4LITE_WRITE_BURST(
            32'h43C0_0004,
            3'b000,
            32'h0000_0080,
            resp
        );

        master_agent.AXI4LITE_READ_BURST(
            32'h43C0_0004,
            3'b000,
            data,
            resp
        );

        $display("LEN         = 0x%08h", data);

        if (data == 32'h0000_0080)
            $display("PASS: LEN");
        else
            $display("FAIL: LEN");


        // ------------------------------------------------
        // COEFF[0]
        // Corrected offset = 0x010
        // ------------------------------------------------
        master_agent.AXI4LITE_WRITE_BURST(
            32'h43C0_0010,
            3'b000,
            32'h0000_1234,
            resp
        );

        master_agent.AXI4LITE_READ_BURST(
            32'h43C0_0010,
            3'b000,
            data,
            resp
        );

        $display("COEFF[0]    = 0x%08h", data);

        if (data == 32'h0000_1234)
            $display("PASS: COEFF[0] @ 0x010");
        else
            $display("FAIL: COEFF[0]");


        // ------------------------------------------------
        // COEFF[15]
        // Corrected offset = 0x04C
        // ------------------------------------------------
        master_agent.AXI4LITE_WRITE_BURST(
            32'h43C0_004C,
            3'b000,
            32'h0000_5678,
            resp
        );

        master_agent.AXI4LITE_READ_BURST(
            32'h43C0_004C,
            3'b000,
            data,
            resp
        );

        $display("COEFF[15]   = 0x%08h", data);

        if (data == 32'h0000_5678)
            $display("PASS: COEFF[15] @ 0x04C");
        else
            $display("FAIL: COEFF[15]");


        // ------------------------------------------------
        // DIN[0]
        // ------------------------------------------------
        master_agent.AXI4LITE_WRITE_BURST(
            32'h43C0_0400,
            3'b000,
            32'h0000_1111,
            resp
        );

        master_agent.AXI4LITE_READ_BURST(
            32'h43C0_0400,
            3'b000,
            data,
            resp
        );

        $display("DIN[0]      = 0x%08h", data);

        if (data == 32'h0000_1111)
            $display("PASS: DIN[0]");
        else
            $display("FAIL: DIN[0]");


        // ------------------------------------------------
        // DOUT[0]
        // FIR engine not implemented yet -> expected zero
        // ------------------------------------------------
        master_agent.AXI4LITE_READ_BURST(
            32'h43C0_0800,
            3'b000,
            data,
            resp
        );

        $display("DOUT[0]     = 0x%08h", data);

        if (data == 32'h0000_0000)
            $display("PASS: DOUT[0] reset value");
        else
            $display("FAIL: DOUT[0]");


        $display("==========================================");
        $display(" WEEK-1 REGISTER MAP TEST COMPLETE");
        $display("==========================================");

        #100;
        $finish;

    end

endmodule