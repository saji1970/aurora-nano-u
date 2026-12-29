// Aurora G1 rev 1: finding bad chips after they are made.
//
// Two tests, both started over the JTAG pins, neither needs the CPU to work:
//
//   * Memories. All 40 SRAM blocks are written and read at the same time through the test
//     inputs that IHP builds into them ("March C-", with solid and with checkered data: finds
//     stuck cells, cells that disturb each other and wrong addressing). 2 ms. One result bit
//     per block.
//   * Logic. The chip's flip-flops become eight long shift registers (scan chains): a tester
//     shifts a pattern in, gives one clock, shifts the result out and compares it.
//     layout/scan.tcl connects them after synthesis; there is nothing to see of it in the RTL.
//
// JTAG instruction 0x18 selects the register below; the debug module's own instructions stay as
// they are. The register is NMEM + 8 bits long, the lowest bit goes first.
//   write  bit0 hold the chip in reset, bit1 run the memory test (needs bit0), bit2 scan mode
//   read   bits 2:0 as written, bit3 memory test finished, bits 7:4 = 0x5,
//          bit 8+i: memory block i failed (build/layout/memories.txt has their names)
//
// Scan mode uses these pins: CLK48 the clock, RST_N resets the flip-flops, CAM_VSYNC high =
// shift, CAM_D0..7 the chains' inputs, and as outputs MODEM_DTR_N, MODEM_PWRKEY, MODEM_RESET,
// SPK_EN, CAM_PWR_EN, CAM_RST_N, DISP_RST_N, CON_TX (chains 0..7).
//
// This is no way around the locks: the chip holds no secrets, entering or leaving a test
// resets everything inside it, and it starts again with the boot ROM.
`default_nettype none

// Wires between the test controller and the SRAM blocks deep inside the design. In the
// layout, layout/scan.tcl joins the inputs of the `test_in` buffers to the controller and the
// controller's `test_res` buffers to the results. Everywhere else the test is simply off.
module g1r1_test_in #(parameter int W = 1) (output wire [W-1:0] t);
`ifdef AURORA_IHP130
    for (genvar i = 0; i < W; i++) begin : g_test_in
        (* keep *) sg13g2_buf_1 test_in (.A(1'b0), .X(t[i]));
    end
`else
    assign t = '0;
`endif
endmodule
module g1r1_test_out #(parameter int W = 1) (input wire [W-1:0] t);
`ifdef AURORA_IHP130
    for (genvar i = 0; i < W; i++) begin : g_test_out
        (* keep *) sg13g2_buf_1 test_out (.A(t[i]), .X());
    end
`else
    wire unused = &{1'b0, t};
`endif
endmodule

// At each SRAM block: makes its test inputs from the common ones, and checks what comes out.
// test = {on, active, write, inverted data, checkered, address}
module g1r1_memtest #(parameter int AW = 9, DW = 64) (
    input  wire            clk,
    input  wire  [15:0]    test,
    output wire            en, men, wen, ren,
    output wire  [AW-1:0]  addr,
    output wire  [DW-1:0]  din,
    input  wire  [DW-1:0]  dout,
    output logic           fail
);
    wire          mine = (test[10:0] >> AW) == '0;
    wire [1:0]    d    = {test[12] ^ (test[11] & ~test[0]), test[12] ^ (test[11] & test[0])};
    logic         check;
    logic [1:0]   want;
    assign en = test[15], men = test[14] && mine, wen = test[13], ren = !test[13], addr = test[AW-1:0], din = {(DW/2){d}};
    always_ff @(posedge clk) begin
        check <= en && men && ren; want <= d;
        fail  <= en && (fail || (check && dout != {(DW/2){want}}));
    end
endmodule
// the same with its connections to the controller, for use at an SRAM block
module g1r1_memtest_at #(parameter int AW = 9, DW = 64) (
    input  wire            clk,
    output wire            en, men, wen, ren,
    output wire  [AW-1:0]  addr,
    output wire  [DW-1:0]  din,
    input  wire  [DW-1:0]  dout
);
    wire [15:0] test; wire fail;
    g1r1_test_in  #(16) u_in (.t(test));
    g1r1_memtest  #(.AW(AW), .DW(DW)) u_test (.clk, .test, .en, .men, .wen, .ren, .addr, .din, .dout, .fail);
    g1r1_test_out #(1) u_out (.t(fail));
endmodule

module g1r1_selftest #(parameter int NMEM = 40) (
    input  wire             clk,
    input  wire             alive,            // from the power-on reset
    input  wire             tck, tms, tdi, trst_n,
    output logic            tdo,
    output wire             tdo_mine,         // this register is selected: use this tdo
    output wire             hold,             // keep the chip in reset
    output wire             scan_mode,
    output logic  [15:0]    test,             // to the SRAM blocks, see g1r1_memtest
    input  wire  [NMEM-1:0] fail
);
    // ------------------------------------------------ a small JTAG port beside the debug module's
    typedef enum logic [3:0] {RESET, IDLE, SEL_DR, CAP_DR, SH_DR, EX1_DR, PA_DR, EX2_DR, UP_DR, SEL_IR, CAP_IR, SH_IR, EX1_IR, PA_IR, EX2_IR, UP_IR} tap_t;
    localparam logic [4:0] MINE = 5'h18;
    wire               rst_n = trst_n && alive;
    tap_t              tap;
    logic [4:0]        ir, ir_sh;
    logic [NMEM+7:0]   dr;
    logic [2:0]        ctl;
    logic              done;
    always_ff @(posedge tck or negedge rst_n)
        if (!rst_n) begin tap <= RESET; ir_sh <= '0; dr <= '0; end
        else begin
            case (tap)
                RESET:  tap <= tms ? RESET  : IDLE;
                IDLE:   tap <= tms ? SEL_DR : IDLE;
                SEL_DR: tap <= tms ? SEL_IR : CAP_DR;
                CAP_DR: tap <= tms ? EX1_DR : SH_DR;
                SH_DR:  tap <= tms ? EX1_DR : SH_DR;
                EX1_DR: tap <= tms ? UP_DR  : PA_DR;
                PA_DR:  tap <= tms ? EX2_DR : PA_DR;
                EX2_DR: tap <= tms ? UP_DR  : SH_DR;
                UP_DR:  tap <= tms ? SEL_DR : IDLE;
                SEL_IR: tap <= tms ? RESET  : CAP_IR;
                CAP_IR: tap <= tms ? EX1_IR : SH_IR;
                SH_IR:  tap <= tms ? EX1_IR : SH_IR;
                EX1_IR: tap <= tms ? UP_IR  : PA_IR;
                PA_IR:  tap <= tms ? EX2_IR : PA_IR;
                EX2_IR: tap <= tms ? UP_IR  : SH_IR;
                UP_IR:  tap <= tms ? SEL_DR : IDLE;
            endcase
            if (tap == CAP_IR) ir_sh <= 5'b00101; else if (tap == SH_IR) ir_sh <= {tdi, ir_sh[4:1]};
            // the results stand still when "finished" is seen: the test does not go on after it
            if (tap == CAP_DR) dr <= {fail, 4'h5, done, ctl}; else if (tap == SH_DR) dr <= {tdi, dr[NMEM+7:1]};
        end
    always_ff @(negedge tck or negedge rst_n)
        if (!rst_n) begin ir <= 5'd1; ctl <= '0; tdo <= 1'b0; end
        else begin
            if (tap == RESET) ir <= 5'd1; else if (tap == UP_IR) ir <= ir_sh;
            if (tap == RESET) ctl <= '0; else if (tap == UP_DR && ir == MINE) ctl <= dr[2:0];
            tdo <= dr[0];
        end
    assign tdo_mine  = (ir == MINE);
    assign hold      = |ctl;
    assign scan_mode = ctl[2];

    // ------------------------------------------------ March C-: up w0, up r0 w1, up r1 w0, down r0 w1, down r1 w0, up r0
    logic [1:0]  go, scan_s;
    logic [2:0]  part;
    logic        checkered, second, active;   // second: the write after the read
    logic [10:0] a;
    logic [2:0]  rest;
    wire         down  = (part == 3'd3) || (part == 3'd4);
    wire         both  = (part != 3'd0) && (part != 3'd5);
    wire         write = (part == 3'd0) || second;
    wire         inv   = write ? (part == 3'd1 || part == 3'd3) : (part == 3'd2 || part == 3'd4);
    wire         last  = (a == (down ? 11'd0 : 11'h7FF)) && (second || !both);
    always_ff @(posedge clk) begin
        go <= {go[0], ctl[1] && ctl[0] && !ctl[2]}; scan_s <= {scan_s[0], ctl[2]};
        if (!alive || !go[1]) begin
            part <= '0; checkered <= 1'b0; second <= 1'b0; a <= '0; active <= 1'b1; rest <= '0; done <= 1'b0;
        end else if (active) begin
            if (both) second <= !second;
            if (!both || second) a <= down ? a - 11'd1 : a + 11'd1;
            if (last) begin
                part <= part + 3'd1;
                a    <= (part == 3'd2 || part == 3'd3) ? 11'h7FF : 11'd0;
                if (part == 3'd5) begin part <= '0; checkered <= 1'b1; active <= !checkered; end
            end
        end else begin rest <= rest + 3'(!rest[2]); done <= rest[2]; end
        test <= go[1] ? {1'b1, active, write, inv, checkered, a} : {scan_s[1], 15'd0};
    end
    // In scan mode the blocks stay in test mode without being used, so their outputs hold the
    // last word read, zeros and ones in turn: run the memory test before the scan test.
endmodule

`default_nettype wire
