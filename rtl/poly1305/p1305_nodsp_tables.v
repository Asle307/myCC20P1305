`default_nettype none

(* use_dsp = "no" *)
module p1305_ram32m_table4 (
    input  wire         clk,
    input  wire         fill,
    input  wire [  4:0] wa,
    input  wire [129:0] wd,
    input  wire [ 19:0] addr,
    output wire [519:0] q
);
    // ADDRD supplies both the write address and the fourth read address.
    wire [4:0] d = fill ? wa : addr[19:15];
    genvar j;
    generate
        for (j = 0; j < 65; j = j + 1) begin : g_slice
            RAM32M u_ram (
                .WCLK  (clk),
                .WE    (fill),
                .ADDRD (d),
                .ADDRA (addr[4:0]),
                .ADDRB (addr[9:5]),
                .ADDRC (addr[14:10]),
                .DIA   (wd[2*j+:2]),
                .DIB   (wd[2*j+:2]),
                .DIC   (wd[2*j+:2]),
                .DID   (wd[2*j+:2]),
                .DOA   (q[2*j+:2]),
                .DOB   (q[130+2*j+:2]),
                .DOC   (q[260+2*j+:2]),
                .DOD   (q[390+2*j+:2])
            );
        end
    endgenerate
endmodule

`default_nettype wire
