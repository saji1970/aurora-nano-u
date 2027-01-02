// Aurora G1 rev 1 on an FPGA board: our 64-bit memory port (g1r1_mem_arb.sv) to a
// LiteDRAM "native" port of 256 bits, which runs on the memory's own clock.
//
// Every request becomes one command, with a byte mask for writes: our port asks for at most
// 48 million words a second and LiteDRAM takes up to 100 million commands. LiteDRAM keeps the
// order of commands to the same address and answers reads in order, so nothing else is needed.
//
// The answer queue never overflows: the arbiter has at most 16 reads on the way (READS).
// When software restarts the chip (`restart`) the arbiter forgets its reads, but their answers still
// come. They are counted and thrown away.
`default_nettype none

// queue between two clocks; DEPTH = 2^AW, dout is valid while !empty
module g1r1_afifo #(parameter int AW = 4, parameter int DW = 8) (
    input  wire           wclk, input wire wrst_n, input wire push, input wire [DW-1:0] din, output wire full,
    input  wire           rclk, input wire rrst_n, input wire pop,  output wire [DW-1:0] dout, output wire empty
);
    (* ram_style = "distributed" *) logic [DW-1:0] mem [0:(1<<AW)-1];
    logic [AW:0] wb, wg, rb, rg;              // binary and Gray pointers
    (* ASYNC_REG = "TRUE", keep *) logic [AW:0] wg_r1, wg_r2, rg_w1, rg_w2;
    wire  [AW:0] wb1 = wb + 1'b1, rb1 = rb + 1'b1;
    assign full  = wg == {~rg_w2[AW:AW-1], rg_w2[AW-2:0]};
    assign empty = rg == wg_r2;
    assign dout  = mem[rb[AW-1:0]];
    always_ff @(posedge wclk) if (push && !full) mem[wb[AW-1:0]] <= din;
    always_ff @(posedge wclk)
        if (!wrst_n) begin wb <= '0; wg <= '0; rg_w1 <= '0; rg_w2 <= '0; end
        else begin
            rg_w1 <= rg; rg_w2 <= rg_w1;
            if (push && !full) begin wb <= wb1; wg <= wb1 ^ (wb1 >> 1); end
        end
    always_ff @(posedge rclk)
        if (!rrst_n) begin rb <= '0; rg <= '0; wg_r1 <= '0; wg_r2 <= '0; end
        else begin
            wg_r1 <= wg; wg_r2 <= wg_r1;
            if (pop && !empty) begin rb <= rb1; rg <= rb1 ^ (rb1 >> 1); end
        end
endmodule

module g1r1_litedram #(
    parameter int AW = 25                     // address bits of the 256-bit port: 25 = 1 GB
) (
    // chip side
    input  wire          clk,
    input  wire          rst_n,               // both sides start together, once
    input  wire          restart,
    input  wire          req,
    input  wire  [31:0]  addr,
    input  wire          we,
    input  wire  [7:0]   be,
    input  wire  [63:0]  wdata,
    output wire          gnt,
    output logic         rvalid,
    output logic [63:0]  rdata,
    // LiteDRAM side
    input  wire          uclk,
    input  wire          urst_n,
    output wire          cmd_valid,
    input  wire          cmd_ready,
    output wire          cmd_we,
    output wire [AW-1:0] cmd_addr,
    output wire          wdata_valid,
    input  wire          wdata_ready,
    output wire [31:0]   wdata_we,
    output wire [255:0]  wdata_data,
    input  wire          rdata_valid,
    output wire          rdata_ready,
    input  wire [255:0]  rdata_data
);
    // ------------------------------------------------ requests
    wire          q_full, q_empty, h_we, take;
    wire [AW-1:0] h_addr;
    wire [1:0]    h_lane;
    wire [7:0]    h_be;
    wire [63:0]   h_data;
    assign gnt = !q_full;
    g1r1_afifo #(.AW(4), .DW(AW + 75)) u_q (
        .wclk(clk), .wrst_n(rst_n), .push(req), .din({we, addr[AW+4:3], be, wdata}), .full(q_full),
        .rclk(uclk), .rrst_n(urst_n), .pop(take), .dout({h_we, h_addr, h_lane, h_be, h_data}), .empty(q_empty));

    // Write data waits here until LiteDRAM fetches it; reads leave the number of their word.
    logic [73:0] wq [0:15];
    logic [1:0]  lq [0:31];
    logic [4:0]  ww, wr;
    logic [4:0]  lw, lr;
    wire         w_full = ww == {~wr[4], wr[3:0]};
    assign cmd_valid = !q_empty && !(h_we && w_full);
    assign cmd_we    = h_we;
    assign cmd_addr  = h_addr;
    assign take      = cmd_valid && cmd_ready;
    wire [1:0]  w_lane; wire [7:0] w_be; wire [63:0] w_data;
    assign {w_lane, w_be, w_data} = wq[wr[3:0]];
    assign wdata_valid = ww != wr;
    assign wdata_data  = {4{w_data}};
    assign wdata_we    = 32'(w_be) << {w_lane, 3'b000};
    always_ff @(posedge uclk) begin
        if (take && h_we)  wq[ww[3:0]] <= {h_lane, h_be, h_data};
        if (take && !h_we) lq[lw] <= h_lane;
        if (!urst_n) begin ww <= '0; wr <= '0; lw <= '0; lr <= '0; end
        else begin
            if (take && h_we)               ww <= ww + 5'd1;
            if (take && !h_we)              lw <= lw + 5'd1;
            if (wdata_valid && wdata_ready) wr <= wr + 5'd1;
            if (rdata_valid)                lr <= lr + 5'd1;
        end
    end

    // ------------------------------------------------ answers
    assign rdata_ready = 1'b1;
    logic        a_v;
    logic [63:0] a_d;
    always_ff @(posedge uclk) begin
        a_v <= urst_n && rdata_valid;
        a_d <= rdata_data[{lq[lr], 6'd0} +: 64];
    end
    wire        a_empty;
    wire [63:0] a_out;
    g1r1_afifo #(.AW(5), .DW(64)) u_a (
        .wclk(uclk), .wrst_n(urst_n), .push(a_v), .din(a_d), .full(),
        .rclk(clk), .rrst_n(rst_n), .pop(1'b1), .dout(a_out), .empty(a_empty));

    logic [5:0] busy, drop;                   // reads on the way, and how many of them nobody wants any more
    logic [1:0] rs;
    wire  [5:0] busy_n = busy + 6'(req && gnt && !we) - 6'(!a_empty);
    always_ff @(posedge clk)
        if (!rst_n) begin busy <= '0; drop <= '0; rs <= '0; rvalid <= 1'b0; end
        else begin
            busy   <= busy_n;
            rs     <= {rs[0], restart};       // the chip's blocks stop one clock after `restart`
            rvalid <= !a_empty && drop == '0 && !restart && rs == '0;
            if (restart || rs != '0)       drop <= busy_n;
            else if (!a_empty && drop != '0) drop <= drop - 6'd1;
        end
    always_ff @(posedge clk) rdata <= a_out;
endmodule
`default_nettype wire
