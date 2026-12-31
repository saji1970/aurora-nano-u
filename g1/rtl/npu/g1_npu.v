// Aurora-Nano NPU on the G1 bus.
//
// Same engine as the Aurora-Nano-U test chip (rtl/an_mv_engine.v, y = W x with
// INT8/INT4 weights), but the host is the SoC bus instead of SPI, so software
// on the G1 core (bare metal or Linux user space) drives it directly.
// The byte map is the one of the test chip, so drivers carry over:
//   0x000-0x3FF weights   0x800-0x83F x (INT8)   0xC00-0xC1F y (INT8)
//   0xD00-0xD7F y (INT32 accumulators)
//   0xF00 CTRL  bit0 START, bit1 INT4, bit2 ReLU     0xF01 ROWS   0xF02 CHUNKS
//   0xF03 SHIFT 0xF04 STATUS bit0 BUSY bit1 DONE     0xF05 WBASE
//   0xF08 IRQ_EN bit0                               0xF0F ID = 0xA5
// A 32-bit write to 0xF00 sets CTRL, ROWS, CHUNKS and SHIFT at once; START
// takes effect after the other fields (start is registered one cycle later).
//
// The production G1 NPU is a scaled-up version of this engine (see the spec):
// many engines, a DMA master on the AXI network and an SRAM tile per engine.
`default_nettype none

// Weights: 1 KB with one port, read data one clock after the address. With IHP_SRAM it is one of IHP's
// memory blocks (the smallest that fits has 256 words; the upper half stays unused).
module g1_npu_wmem #(
    parameter WAW = 7
) (
    input  wire           clk,
    input  wire           en,
    input  wire           we,
    input  wire [WAW-1:0] addr,
    input  wire [7:0]     be,
    input  wire [63:0]    din,
    output wire [63:0]    dout
);
`ifdef IHP_SRAM
    // test after manufacture, see g1/rev1/rtl/g1r1_selftest.sv
    wire ten, tmen, twen, tren; wire [7:0] taddr; wire [63:0] tdin;
    wire [7:0] a = {{(8-WAW){1'b0}}, addr};
    wire [63:0] bm = {{8{be[7]}}, {8{be[6]}}, {8{be[5]}}, {8{be[4]}}, {8{be[3]}}, {8{be[2]}}, {8{be[1]}}, {8{be[0]}}};
    g1r1_memtest_at #(.AW(8), .DW(64)) u_mt (.clk(clk), .en(ten), .men(tmen), .wen(twen), .ren(tren), .addr(taddr), .din(tdin), .dout(dout));
    RM_IHPSG13_1P_256x64_c2_bm_bist u (.A_CLK(clk), .A_MEN(en), .A_WEN(we), .A_REN(!we), .A_ADDR(a), .A_DIN(din),
        .A_DLY(1'b1), .A_DOUT(dout), .A_BM(bm), .A_BIST_CLK(clk), .A_BIST_EN(ten), .A_BIST_MEN(tmen),
        .A_BIST_WEN(twen), .A_BIST_REN(tren), .A_BIST_ADDR(taddr), .A_BIST_DIN(tdin), .A_BIST_BM(64'hFFFF_FFFF_FFFF_FFFF));
`else
    reg [63:0] mem [0:(1<<WAW)-1];
    reg [63:0] q;
    integer i;
    always @(posedge clk) if (en) begin
        if (we) begin for (i = 0; i < 8; i = i + 1) if (be[i]) mem[addr][8*i +: 8] <= din[8*i +: 8]; end
        else q <= mem[addr];
    end
    assign dout = q;
`endif
endmodule

module g1_npu #(
    parameter WAW = 7,
    parameter KW  = 3,
    parameter RW  = 5
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        req,
    input  wire [31:0] addr,
    input  wire        we,
    input  wire [3:0]  be,
    input  wire [31:0] wdata,
    output reg         ack,
    output wire [31:0] rdata,
    output wire        irq
);
    localparam NX = (8 << KW);
    localparam NR = (1 << RW);

    reg [7:0]  xmem [0:NX-1];
    reg [31:0] racc [0:NR-1];
    reg [7:0]  rq   [0:NR-1];

    reg            c_int4, c_relu, c_irq_en;
    reg [RW:0]     c_rows;
    reg [KW:0]     c_chunks;
    reg [4:0]      c_shift;
    reg [WAW-1:0]  c_wbase;
    reg            start_pulse;

    wire [WAW-1:0] e_waddr;
    wire [KW-1:0]  e_xchunk;
    wire           e_busy, e_done, e_res_we;
    wire [RW-1:0]  e_res_row;
    wire [31:0]    e_res_acc;
    wire [7:0]     e_res_q;
    wire [63:0]    e_xdata;

    genvar g;
    generate
        for (g = 0; g < 8; g = g + 1) begin : gx
            assign e_xdata[8*g +: 8] = xmem[{e_xchunk, g[2:0]}];
        end
    endgenerate

    wire [63:0] w_q;
    an_mv_engine #(.WAW(WAW), .KW(KW), .RW(RW), .WSYNC(1)) u_eng (
        .clk(clk), .rst_n(rst_n), .start(start_pulse),
        .int4(c_int4), .relu(c_relu), .rows(c_rows), .chunks(c_chunks),
        .shift(c_shift), .wbase(c_wbase),
        .w_addr(e_waddr), .w_data(w_q),
        .x_chunk(e_xchunk), .x_data(e_xdata),
        .busy(e_busy), .done(e_done),
        .res_we(e_res_we), .res_row(e_res_row), .res_acc(e_res_acc), .res_q(e_res_q)
    );

    assign irq = c_irq_en && e_done;

    wire [11:0] a    = addr[11:0];
    wire        in_w = (a < 12'h400);
    wire        in_x = (a[11:6] == 6'b1000_00);          // 0x800-0x83F
    wire        in_q = (a[11:5] == 7'b1100_000);         // 0xC00-0xC1F
    wire        in_a = (a[11:7] == 5'b1101_0);           // 0xD00-0xD7F
    wire        in_r = (a[11:8] == 4'hF);

    wire [WAW-1:0] wword = a[WAW+2:3];
    wire [5:0]     xb    = {a[5:2], 2'b00};
    wire [4:0]     qb    = {a[4:2], 2'b00};

    reg [31:0] rv;
    always @(*) begin
        rv = 32'd0;
        if (in_x)      rv = {xmem[xb+3], xmem[xb+2], xmem[xb+1], xmem[xb]};
        else if (in_q) rv = {rq[qb+3], rq[qb+2], rq[qb+1], rq[qb]};
        else if (in_a) rv = racc[a[RW+1:2]];
        else if (in_r) begin
            case (a[7:2])
                6'd0: rv = {3'd0, c_shift, {(7-KW){1'b0}}, c_chunks, {(7-RW){1'b0}}, c_rows, 5'd0, c_relu, c_int4, 1'b0};
                6'd1: rv = {{(24-WAW){1'b0}}, c_wbase, 6'd0, e_done, e_busy};
                6'd2: rv = {31'd0, c_irq_en};
                6'd3: rv = 32'hA500_0000;
                default: rv = 32'd0;
            endcase
        end
    end

    // While the engine runs it has the weights to itself: a read of them waits until it is done
    wire acc = req && !ack && !(in_w && !we && e_busy);
    reg [31:0] rdata_q;
    reg        from_w, from_hi;          // the answer comes out of the weight memory
    assign rdata = !from_w ? rdata_q : from_hi ? w_q[63:32] : w_q[31:0];
    g1_npu_wmem #(.WAW(WAW)) u_wmem (
        .clk(clk), .en(e_busy || (acc && in_w)), .we(acc && in_w && we && !e_busy), .addr(e_busy ? e_waddr : wword),
        .be(a[2] ? {be, 4'd0} : {4'd0, be}), .din({wdata, wdata}), .dout(w_q));
    integer i;
    always @(posedge clk) begin
        if (!rst_n) begin
            ack <= 1'b0; rdata_q <= 32'd0; from_w <= 1'b0; from_hi <= 1'b0;
            c_int4 <= 1'b0; c_relu <= 1'b0; c_irq_en <= 1'b0; c_rows <= 1; c_chunks <= 1;
            c_shift <= 5'd0; c_wbase <= 0; start_pulse <= 1'b0;
        end else begin
            ack <= acc;
            start_pulse <= 1'b0;
            if (acc) begin rdata_q <= rv; from_w <= in_w; from_hi <= a[2]; end
            // the interrupt enable may change at any time, the job only between runs
            if (acc && we && in_r && a[7:2] == 6'd2 && be[0]) c_irq_en <= wdata[0];
            if (acc && we && in_r && !e_busy) begin
                case (a[7:2])
                    6'd0: begin
                        if (be[0]) begin c_int4 <= wdata[1]; c_relu <= wdata[2]; start_pulse <= wdata[0]; end
                        if (be[1]) c_rows   <= wdata[8 +: RW+1];
                        if (be[2]) c_chunks <= wdata[16 +: KW+1];
                        if (be[3]) c_shift  <= wdata[28:24];
                    end
                    6'd1: if (be[1]) c_wbase <= wdata[8 +: WAW];
                    default: ;
                endcase
            end
        end
    end

    // storage writes (host writes blocked while the engine runs)
    always @(posedge clk) begin
        if (acc && we && !e_busy) begin
            if (in_x) begin
                for (i = 0; i < 4; i = i + 1)
                    if (be[i]) xmem[xb + i[5:0]] <= wdata[8*i +: 8];
            end
        end
        if (e_res_we) begin
            racc[e_res_row] <= e_res_acc;
            rq[e_res_row]   <= e_res_q;
        end
    end
endmodule

`default_nettype wire
