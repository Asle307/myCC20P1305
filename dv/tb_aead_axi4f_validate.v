`timescale 1ns / 1ps
module tb_aead_axi4f_validate;
    reg [63:0] aad_addr, src_addr, dst_addr, aad_len, payload_len;
    wire valid;
    integer checks = 0;

    aead_axi4f_validate dut (
        .i_aad_addr(aad_addr), .i_src_addr(src_addr), .i_dst_addr(dst_addr),
        .i_aad_len(aad_len), .i_payload_len(payload_len), .o_valid(valid)
    );

    task check;
        input expected;
        input [1023:0] message;
        begin
            #1;
            checks = checks + 1;
            if (valid !== expected) begin
                $display("FAIL DMA range: %0s", message);
                $finish;
            end
        end
    endtask

    initial begin
        aad_addr = 64'h1000; src_addr = 64'h2000; dst_addr = 64'h3000;
        aad_len = 12; payload_len = 16;
        check(1, "normal");
        aad_addr = 64'h10000000000;
        check(0, "high address bits");
        aad_addr = 64'h1000;
        src_addr = 64'h000000007ffffffc; payload_len = 4;
        check(1, "DDR_LOW exclusive end");
        src_addr = 64'h0000000080000000;
        check(0, "gap between KV260 DDR apertures");
        src_addr = 64'h000000087ffffffc;
        check(1, "DDR_HIGH exclusive end");
        payload_len = 5;
        check(0, "padded end beyond DDR_HIGH aperture");
        src_addr = 64'hfffffffffffffffc;
        check(0, "full 64-bit arithmetic overflow");
        src_addr = 64'h2000; dst_addr = 64'h2004;
        payload_len = 5;
        check(0, "padded overlap");
        dst_addr = 64'h2008;
        check(1, "touching padded ranges");
        aad_addr = 64'h2004; aad_len = 1;
        check(0, "AAD and source overlap");
        aad_addr = 64'h2008;
        check(0, "AAD and destination overlap");
        aad_len = 0; aad_addr = 64'hffffffffffffffff;
        payload_len = 0; src_addr = 64'hffffffffffffffff;
        dst_addr = 64'hffffffffffffffff;
        check(1, "empty sections do not access addresses");
        aad_addr = 64'h1000; aad_len = 64'h1000001;
        check(0, "AAD maximum");
        aad_len = 0; src_addr = 64'h2000; dst_addr = 64'h2000000;
        payload_len = 64'h1000001;
        check(0, "payload maximum");
        $display("PASS DMA range validator: %0d checks", checks);
        $finish;
    end
endmodule
