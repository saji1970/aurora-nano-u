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
    output reg  [31:0] rdata,
    output wire        irq
);
    localparam NW = (1 << WAW);
    localparam NX = (8 << KW);
    localparam NR = (1 << RW);

    reg [63:0] wmem [0:NW-1];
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

    an_mv_engine #(.WAW(WAW), .KW(KW), .RW(RW)) u_eng (
        .clk(clk), .rst_n(rst_n), .start(start_pulse),
        .int4(c_int4), .relu(c_relu), .rows(c_rows), .chunks(c_chunks),
        .shift(c_shift), .wbase(c_wbase),
        .w_addr(e_waddr), .w_data(wmem[e_waddr]),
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
    wire [63:0]    wrd   = wmem[wword];
    wire [5:0]     xb    = {a[5:2], 2'b00};
    wire [4:0]     qb    = {a[4:2], 2'b00};

    reg [31:0] rv;
    always @(*) begin
        rv = 32'd0;
        if (in_w)      rv = a[2] ? wrd[63:32] : wrd[31:0];
        else if (in_x) rv = {xmem[xb+3], xmem[xb+2], xmem[xb+1], xmem[xb]};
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

    wire acc = req && !ack;
    integer i;
    always @(posedge clk) begin
        if (!rst_n) begin
            ack <= 1'b0; rdata <= 32'd0;
            c_int4 <= 1'b0; c_relu <= 1'b0; c_irq_en <= 1'b0; c_rows <= 1; c_chunks <= 1;
            c_shift <= 5'd0; c_wbase <= 0; start_pulse <= 1'b0;
        end else begin
            ack <= acc;
            start_pulse <= 1'b0;
            if (acc) rdata <= rv;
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
            if (in_w) begin
                for (i = 0; i < 4; i = i + 1)
                    if (be[i]) wmem[wword][32*a[2] + 8*i +: 8] <= wdata[8*i +: 8];
            end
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
