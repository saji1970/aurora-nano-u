// Aurora G1 rev 1: RAM controller for two HyperBus RAM chips on one bus
// (Infineon S80KS5122, 64 MB each, two dies of 32 MB in a package).
//
// Bus clock = chip clock, data on both edges: 96 MB/s at 48 MHz. Requests go
// through a queue; neighbours in the queue become one burst of up to 256 bytes,
// which keeps CS# low for less than the 4 us the RAM allows for its refresh.
//
// Timing at the pins needs no fast clock and no PLL:
//   * DQ, RWDS and CS# change on the edges of clk. CK is clk, delayed by about a
//     quarter period, so it toggles in the middle of the data.
//   * Read data arrives with RWDS as its strobe. RWDS is delayed by a quarter
//     period too and clocks the data into a small FIFO, so the round trip through
//     pads and board does not matter.
//   Both delays may be off by a few ns: at 48 MHz half a period is 10.4 ns, and
//   the RAM needs 0.5 ns before and after its clock edge. A chain of delay cells is
//   more than twice as slow in a hot, slow chip as in a cold, fast one, so each delay has
//   32 settings. The boot ROM tries them all and takes the middle of those that work.
//
// After reset the controller waits for the RAM's power-up, sets the shortest
// latency it allows at this clock (3 clocks, always doubled) and reads the chips'
// identity. Requests wait until that is done.
//
//   0x00 STATUS  bit0 ready, bit1 a read got no answer (write 1 to clear)
//   0x04 CHIPS   identity register 0 of chip 0 [15:0] and chip 1 [31:16];
//                0 = no answer. S80KS5122: 0x0F86
//                STATUS write bit2: when all requests are done, take over DELAY and set
//                the RAM chips up again (ready is 0 until then)
//   0x08 ID      "HRM1"
//   0x0C DELAY   [4:0] for reading (RWDS), [12:8] for writing (CK), in delay cells
//   0x10 TRAINED for the boot ROM: zero after power-on, otherwise not used by the hardware
`default_nettype none

// About a quarter of a clock period. On a chip this is a delay cell, on an FPGA
// an I/O delay (or, for CK, a shifted clock). The simulation uses `phase`, the
// clock shifted by a quarter period.
module g1r1_quarter_delay #(
    parameter bit INPUT = 0
) (
    input  wire  clk,
    input  wire  phase,
    input  wire  [4:0] tap,                   // changes only while the RAM bus is quiet and i is low
    input  wire  i,
    output logic o
);
`ifdef AURORA_IHP130
    // 31 of IHP's SG13G2 delay cells in a row, and a tree of selectors that takes the signal
    // after `tap` of them. While `tap` changes, every point of the chain is low.
    wire [31:0] d;
    assign d[0] = i;
    for (genvar k = 0; k < 31; k++) begin : g_delay
        (* keep *) sg13g2_dlygate4sd3_1 u_d (.A(d[k]), .X(d[k+1]));
    end
    wire [62:0] m;                            // 32 inputs, then 16, 8, 4, 2 and 1 results
    assign m[31:0] = d;
    for (genvar l = 0; l < 5; l++) begin : g_delay_sel
        for (genvar k = 0; k < (16 >> l); k++) begin : g_n
            (* keep *) sg13g2_mux2_1 u_m (.A0(m[64 - (64 >> l) + 2*k]), .A1(m[64 - (64 >> l) + 2*k + 1]), .S(tap[l]), .X(m[64 - (32 >> l) + k]));
        end
    end
    assign o = m[62];
    wire unused = &{1'b0, clk, phase, INPUT};
`elsif SYNTHESIS
    assign o = i;                             // to be replaced by the delay cell
    wire unused = &{1'b0, clk, phase, tap, INPUT};
`else
    // Simulation: the settings from +ram_w_lo to +ram_w_hi (writing) or +ram_r_lo to +ram_r_hi
    // give a quarter period, all others a quarter or half a period more, which is wrong.
    int lo = 5, hi = 19;
    initial begin
        void'($value$plusargs(INPUT ? "ram_r_lo=%d" : "ram_w_lo=%d", lo));
        void'($value$plusargs(INPUT ? "ram_r_hi=%d" : "ram_w_hi=%d", hi));
    end
    wire  good = int'(tap) >= lo && int'(tap) <= hi;
    logic q;
    if (INPUT) begin : g_in
        logic q2, q3;                         // half a period more: takes the byte after the right one
        always @(posedge clk or negedge clk or posedge phase or negedge phase) begin {q3, q2, q} <= {q2, q, i}; o <= good ? i : q3; end
    end else begin : g_out
        always @(posedge phase or negedge phase) q <= i;
        always @(posedge clk or negedge clk or posedge phase or negedge phase) o <= (phase == clk) ? (good ? i : o) : (good ? o : q);
    end
`endif
endmodule

module g1r1_hyperram #(
    parameter int POWER_UP  = 8000,           // clocks from reset to the first access, at least 150 us
    parameter int MAX_BEATS = 32              // 64-bit words per burst
) (
    input  wire         clk,
    input  wire         rst_n,                // power-on reset
    input  wire         flush,                // the rest of the chip is in reset: forget all requests
    input  wire         phase,                // see g1r1_quarter_delay
    // registers
    input  wire         req,
    input  wire  [31:0] addr,
    input  wire         we,
    input  wire  [31:0] wdata,
    output logic        ack,
    output logic [31:0] rdata,
    // memory port, protocol as in g1r1_mem_arb.sv
    input  wire         m_req,
    input  wire  [31:0] m_addr,
    input  wire         m_we,
    input  wire  [7:0]  m_be,
    input  wire  [63:0] m_wdata,
    output wire         m_gnt,
    output logic        m_rvalid,
    output logic [63:0] m_rdata,
    // pins
    output logic        ram_rst_n,
    output logic [1:0]  ram_cs_n,
    output wire         ram_ck,
    output wire         ram_ck_n,
    output wire  [7:0]  ram_dq_o,
    output wire         ram_dq_oe,
    input  wire  [7:0]  ram_dq_i,
    output wire         ram_rwds_o,
    output wire         ram_rwds_oe,
    input  wire         ram_rwds_i
);
    localparam int          LAT = 3;          // clocks; the RAM always takes it twice
    localparam logic [15:0] CR0 = 16'h8FEF;   // 34 ohm, latency 3, fixed, 32-byte wrap (not used)

    // ------------------------------------------------ request queue
    localparam int QW = 4;
    logic [96:0]   q [0:(1<<QW)-1];           // we, address [26:3], byte enables, data
    logic [QW-1:0] qw, qr;
    logic [QW:0]   qn;
    logic          ready, drop, again;
    logic [4:0]    tap_r, tap_w, tap_r_next, tap_w_next;
    logic [31:0]   trained;
    wire           pop;
    wire [96:0]    h    = q[qr];
    wire           h_we = h[96];
    wire [23:0]    h_a  = h[95:72];
    wire [7:0]     h_be = h[71:64];
    wire [63:0]    h_d  = h[63:0];
    assign m_gnt = ready && !flush && !drop && (qn != (QW+1)'(1 << QW));
    wire   push  = m_req && m_gnt;
    always_ff @(posedge clk) begin
        if (push) q[qw] <= {m_we, m_addr[26:3], m_be, m_wdata};
        if (!rst_n || flush) begin qw <= '0; qr <= '0; qn <= '0; end
        else begin
            qw <= qw + QW'(push);
            qr <= qr + QW'(pop);
            qn <= qn + (QW+1)'(push) - (QW+1)'(pop);
        end
    end

    // ------------------------------------------------ bus sequencer, one step per bus clock
    typedef enum logic [3:0] {S_RESET, S_POWER, S_SETUP, S_IDLE, S_SELECT, S_CA, S_WAIT, S_DATA, S_ANSWER, S_CLOSE} state_t;
    state_t        st;
    logic [13:0]   timer;
    logic [2:0]    step;                      // set-up steps: 0..3 write CR0 (chip, die), 4..5 read identity
    logic          setup, chip, rd;
    logic [47:0]   ca;
    logic [1:0]    slice;                     // 16-bit part of the 64-bit word
    logic [5:0]    beats, got;                // words asked for and received in this burst
    logic [23:0]   next_a;
    // one clock of output, in register form: first and second byte
    logic [15:0]   o_dq;
    logic [1:0]    o_mask;
    logic          o_ck, o_dqoe, o_rwoe;
    logic [1:0]    o_cs;
    logic          rx_on;                     // RWDS may clock the receive FIFO

    // the word at the head of the queue continues this burst
    wire cont   = (qn != '0) && (h_we == !rd) && (h_a == next_a) && (next_a[21:0] != '0) && (beats != 6'(MAX_BEATS));
    // In S_DATA a word is taken from the queue with its last slice for writes. A
    // read is taken when its clocks start, and only counted.
    wire data_go = (st == S_DATA) && !setup;
    assign pop  = !flush && data_go && (rd ? (slice == 2'd0) : (slice == 2'd3));
    // After the last slice the next word is at the head one clock later than
    // needed, so the queue is looked at one entry ahead.
    wire [96:0] h2     = q[qr + QW'(1)];
    wire        cont_w = (qn > (QW+1)'(1)) && h2[96] && (h2[95:72] == h_a + 24'd1) && (h2[93:72] != '0) && (beats != 6'(MAX_BEATS));

    logic        rx_valid;
    logic [15:0] rx_word;
    logic [1:0]  rx_slice;
    logic [47:0] rx_sh;
    wire         rx_last = rx_valid && (setup || rx_slice == 2'd3);
    logic        timeout;
    logic [31:0] chips;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            st <= S_RESET; timer <= '0; step <= '0; setup <= 1'b1; chip <= 1'b0; rd <= 1'b0; ca <= '0;
            slice <= '0; beats <= '0; got <= '0; next_a <= '0; ready <= 1'b0; drop <= 1'b0; timeout <= 1'b0; chips <= '0;
            o_dq <= '0; o_mask <= '0; {o_ck, o_dqoe, o_rwoe, rx_on} <= '0; o_cs <= 2'b11; ram_rst_n <= 1'b0;
            m_rvalid <= 1'b0; m_rdata <= '0; rx_slice <= '0; rx_sh <= '0;
            ack <= 1'b0; rdata <= '0; again <= 1'b0; trained <= '0;
            tap_r <= 5'd12; tap_w <= 5'd12; tap_r_next <= 5'd12; tap_w_next <= 5'd12;
        end else begin
            timer <= timer + 14'd1;
            o_ck  <= 1'b0; o_mask <= '0;
            m_rvalid <= 1'b0;
            if (flush) drop <= ready;             // the burst under way ends, its answers are dropped

            // answers
            if (rx_valid) begin
                rx_sh <= {rx_word, rx_sh[47:16]}; rx_slice <= rx_slice + 2'd1;
                if (rx_last) begin
                    got <= got + 6'd1;
                    if (setup) begin if (chip) chips[31:16] <= {rx_word[7:0], rx_word[15:8]}; else chips[15:0] <= {rx_word[7:0], rx_word[15:8]}; end
                    else begin m_rvalid <= !drop && !flush; m_rdata <= {rx_word, rx_sh}; end
                end
            end

            case (st)
            S_RESET: if (timer == 14'd63) begin ram_rst_n <= 1'b1; timer <= '0; st <= S_POWER; end
            S_POWER: if (timer == 14'(POWER_UP)) st <= S_SETUP;
            S_SETUP: begin
                // CR0 of both dies of both chips, then the identity of both chips
                if (step == 3'd6) begin setup <= 1'b0; ready <= !again; st <= S_IDLE; end
                else begin
                    chip <= step[2] ? step[0] : step[1]; rd <= step[2];
                    ca   <= step[2] ? 48'hE000_0000_0000 : {8'h60, 2'b00, step[0], 5'd0, 32'h0100_0000};
                    step <= step + 3'd1; st <= S_SELECT;
                end
            end
            S_IDLE: begin
                if (!flush) drop <= 1'b0;
                if (again && !ready && qn == '0) begin
                    // Nothing is under way and both delay lines are low: new settings. The RAM
                    // chips are reset too, because with wrong settings they may have received anything
                    tap_r <= tap_r_next; tap_w <= tap_w_next; again <= 1'b0; ram_rst_n <= 1'b0;
                    setup <= 1'b1; step <= '0; chips <= '0; got <= '0; timer <= '0; st <= S_RESET;
                end else if (qn != '0 && !flush) begin
                    chip <= h_a[23]; rd <= !h_we;
                    // word address A = byte address / 2; CA[44:16] = A[31:3], CA[2:0] = A[2:0]
                    ca <= {!h_we, 1'b0, 1'b1, 7'd0, h_a[22:1], 13'd0, h_a[0], 2'b00};
                    next_a <= h_a; st <= S_SELECT;
                end
            end
            S_SELECT: begin
                o_cs <= chip ? 2'b01 : 2'b10; slice <= '0; beats <= '0; got <= '0; rx_slice <= '0;
                timer <= '0; st <= S_CA;
            end
            S_CA: begin
                o_ck <= 1'b1; o_dqoe <= 1'b1;
                o_dq <= {ca[39:32], ca[47:40]}; ca <= {ca[31:0], 16'd0};
                if (timer == 14'd2) begin timer <= '0; st <= (setup && !rd) ? S_DATA : S_WAIT; end
            end
            S_WAIT: begin
                // the latency count starts with the third clock of the address
                o_ck <= 1'b1; o_dqoe <= 1'b0; o_dq <= '0;
                if (timer == 14'(2*LAT-3)) begin o_rwoe <= !rd; rx_on <= rd; end
                if (timer == 14'(2*LAT-2)) st <= S_DATA;
            end
            S_DATA: begin
                o_ck <= 1'b1; timer <= '0;
                slice <= slice + 2'd1;
                if (!rd) begin
                    o_dqoe <= 1'b1;
                    o_dq   <= setup ? {CR0[7:0], CR0[15:8]} : h_d[16*slice +: 16];
                    o_mask <= setup ? 2'b00 : (flush || drop) ? 2'b11 : ~h_be[2*slice +: 2];
                    if (slice == 2'd0) beats <= beats + 6'd1;
                    if (setup || (slice == 2'd3 && (!cont_w || flush || drop))) st <= S_CLOSE;
                end else begin
                    if (slice == 2'd0) begin beats <= beats + 6'd1; next_a <= next_a + 24'd1; end
                    if (setup || (slice == 2'd3 && (!cont || flush || drop))) st <= S_ANSWER;
                end
            end
            S_ANSWER: begin
                // wait for the data still on its way
                if (got == beats) begin rx_on <= 1'b0; st <= S_CLOSE; end
                else if (timer[6]) begin
                    // no answer: give zeros, so that nothing hangs
                    timeout <= timeout || !setup;
                    got <= got + 6'd1; m_rvalid <= !setup && !drop && !flush; m_rdata <= '0;
                end
            end
            S_CLOSE: begin                    // CS# high for three clocks: recovery time 35 ns
                o_cs <= 2'b11; o_dqoe <= 1'b0; o_rwoe <= 1'b0; rx_on <= 1'b0;
                if (o_cs == 2'b11) st <= setup ? S_SETUP : S_IDLE;
            end
            default: st <= S_IDLE;
            endcase

            ack <= req && !ack;
            if (req && !ack) begin
                case (addr[3:2])
                    2'd0:    rdata <= {30'd0, timeout, ready};
                    2'd1:    rdata <= chips;
                    2'd2:    rdata <= 32'h4852_4D31;
                    default: rdata <= {19'd0, tap_w_next, 3'd0, tap_r_next};
                endcase
                if (addr[4]) rdata <= trained;
                if (we && addr[4:2] == 3'd0 && wdata[1]) timeout <= 1'b0;
                if (we && addr[4:2] == 3'd0 && wdata[2]) begin again <= 1'b1; ready <= 1'b0; end
                if (we && addr[4:2] == 3'd3) begin tap_w_next <= wdata[12:8]; tap_r_next <= wdata[4:0]; end
                if (we && addr[4:2] == 3'd4) trained <= wdata;
            end
        end
    end

    // ------------------------------------------------ output registers
    // The first byte goes out while clk is high, the second while it is low. Each register
    // changes half a clock before its byte is chosen, so only `clk` at the last gate decides
    // when a pin changes, the same way as for CK: they stay together whatever the registers do.
    // The pins are driven from half a clock before the first byte.
    logic [7:0] dq_h, dq_l;
    logic       rw_h, rw_l, ck_en, dqoe_p, dqoe_n, rwoe_p, rwoe_n;
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            dq_l <= '0; rw_l <= 1'b0; ram_cs_n <= 2'b11; dqoe_p <= 1'b0; rwoe_p <= 1'b0;
        end else begin
            dq_l <= o_dq[15:8]; rw_l <= o_mask[1];
            ram_cs_n <= o_cs; dqoe_p <= o_dqoe; rwoe_p <= o_rwoe;
        end
    end
    always_ff @(negedge clk) begin
        dq_h <= o_dq[7:0]; rw_h <= o_mask[0];
        dqoe_n <= rst_n && o_dqoe; rwoe_n <= rst_n && o_rwoe;
        ck_en <= rst_n && o_ck;               // changes while clk is low, so CK has no short pulses
    end
    assign ram_dq_oe   = dqoe_p | dqoe_n;
    assign ram_rwds_oe = rwoe_p | rwoe_n;
    assign ram_dq_o   = clk ? dq_h : dq_l;
    assign ram_rwds_o = clk ? rw_h : rw_l;
    wire   ck_raw     = clk & ck_en;
    g1r1_quarter_delay u_ck (.clk, .phase, .tap(tap_w), .i(ck_raw), .o(ram_ck));
    assign ram_ck_n   = ~ram_ck;

    // ------------------------------------------------ receiver, clocked by RWDS
    // RWDS is low when rx_on changes. The FIFO is empty again before each burst.
    wire rwds_d;
    g1r1_quarter_delay #(.INPUT(1)) u_rwds (.clk, .phase, .tap(tap_r), .i(ram_rwds_i), .o(rwds_d));
    logic       rx_en;
    wire        rx_ck = rwds_d & rx_en;
    logic [7:0] rx_h;
    logic [15:0] rx_mem [0:7];
    logic [3:0] rx_wp, rx_wg, rx_s1, rx_s2, rx_rp;
    wire  [3:0] rx_wn = rx_wp + 4'd1;
    wire  [3:0] rx_rg = rx_rp ^ (rx_rp >> 1);
    always_ff @(posedge clk) rx_en <= rst_n && rx_on;
    always_ff @(posedge rx_ck) rx_h <= ram_dq_i;
    always_ff @(negedge rx_ck) rx_mem[rx_wp[2:0]] <= {ram_dq_i, rx_h};
    always_ff @(negedge rx_ck or negedge rx_en)
        if (!rx_en) begin rx_wp <= '0; rx_wg <= '0; end
        else begin rx_wp <= rx_wn; rx_wg <= rx_wn ^ (rx_wn >> 1); end
    always_ff @(posedge clk) begin
        if (!rst_n || !rx_en) begin rx_s1 <= '0; rx_s2 <= '0; rx_rp <= '0; end
        else begin rx_s1 <= rx_wg; rx_s2 <= rx_s1; if (rx_valid) rx_rp <= rx_rp + 4'd1; end
    end
    assign rx_valid = rx_en && rx_on && (rx_s2 != rx_rg);
    assign rx_word  = rx_mem[rx_rp[2:0]];
endmodule

`default_nettype wire
