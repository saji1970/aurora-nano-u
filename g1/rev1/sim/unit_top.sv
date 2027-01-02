// The small new blocks alone, for sim/unit_tb.cpp: power-on reset, SHA-256, and the memory
// self test with its JTAG port on four memories, one of which can be broken in several ways.
`default_nettype none
module unit_top (
    input  wire clk,
    // reset
    input  wire pin_n, input wire hold, output wire rst_n, output wire alive,
    // hash
    input  wire srst_n, input wire req, input wire [31:0] addr, input wire we, input wire [31:0] wdata, output wire ack, output wire [31:0] rdata,
    output wire m_req, output wire [31:0] m_addr, input wire m_gnt, input wire m_rvalid, input wire [63:0] m_rdata, output wire debug_open,
    // self test
    input  wire talive, input wire tck, input wire tms, input wire tdi, input wire trst_n, output wire tdo, output wire mine,
    output wire thold, output wire scan, input wire [3:0] fault
);
    g1r1_reset  u_reset  (.clk, .pin_n, .hold, .rst_n, .alive);
    g1r1_secure u_secure (.clk, .rst_n(srst_n), .por_n(srst_n), .req, .addr, .we, .wdata, .ack, .rdata, .m_req, .m_addr, .m_gnt, .m_rvalid, .m_rdata, .sample(1'b0), .debug_open);

    wire [15:0] t; wire [3:0] fail;
    g1r1_selftest #(.NMEM(4)) u_test (.clk, .alive(talive), .tck, .tms, .tdi, .trst_n, .tdo, .tdo_mine(mine), .hold(thold), .scan_mode(scan), .test(t), .fail);
    bad_ram #(11, 64) u0 (.clk, .t, .fail(fail[0]), .fault(4'd0));
    bad_ram #(9, 64)  u1 (.clk, .t, .fail(fail[1]), .fault);
    bad_ram #(8, 48)  u2 (.clk, .t, .fail(fail[2]), .fault(4'd0));
    bad_ram #(6, 64)  u3 (.clk, .t, .fail(fail[3]), .fault(4'd0));
endmodule

module bad_ram #(parameter int AW = 9, DW = 64) (input wire clk, input wire [15:0] t, input wire [3:0] fault, output wire fail);
    wire en, men, wen, ren; wire [AW-1:0] addr; wire [DW-1:0] din;
    logic [DW-1:0] mem [0:(1<<AW)-1]; logic [DW-1:0] q;
    g1r1_memtest #(.AW(AW), .DW(DW)) u (.clk, .test(t), .en, .men, .wen, .ren, .addr, .din, .dout(q), .fail);
    wire [AW-1:0] a = (fault == 4'd3) ? (addr & ~AW'(4)) : (fault == 4'd4) ? (addr | AW'(1 << (AW - 1))) : addr;    // an address bit stuck
    always_ff @(posedge clk) if (en && men) begin
        if (wen && !(fault == 4'd5 && addr == 5)) begin
            mem[a] <= din;
            if (fault == 4'd6 && addr == 7) mem[8][3] <= din[3];               // writing 7 also writes a bit of 8
            if (fault == 4'd7 && addr == 8) mem[7][3] <= din[3];               // and the other way round
            if (fault == 4'd8) mem[a][21] <= din[20];                          // two data lines touch
        end
        if (ren) begin
            q <= mem[a];
            if (fault == 4'd1 && addr == 9) q[17] <= 1'b0;                     // a cell that is always 0
            if (fault == 4'd2 && addr == 300) q[63] <= 1'b1;                   // or always 1
        end
    end
endmodule
`default_nettype wire
