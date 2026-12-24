// Aurora G1-5G modem subsystem, revision 0.
//
//   transceiver I/Q --> capture ring (2048 samples) --> CFO rotator + 256-pt FFT --> R1 firmware
//                  \--> PSS detector (finds the cell, freezes the ring)        SSS search <--/
//
//   baseband slot: control window and mailbox for the licensed RedCap baseband.
//
// What is ours and works: cell search and the broadcast channel, with firmware in sw/modem
// (PCI, carrier offset, MIB). What is not here: data channels, uplink, HARQ, scheduling, LTE,
// and the protocol stack. Those come with the licensed baseband.
//
// 64 KB window (all accesses 32 bits wide):
//   0x0000 ID        "MDM5" (0x354D444D)
//   0x0004 CAPS      [0] cell-search receiver  [1] licensed baseband present
//   0x0008 CTRL      write 1: [0] start search  [1] start FFT  [2] start SSS search
//   0x000C STATUS    [0] searching [1] cell found [2] capture frozen [3] FFT busy [4] SSS busy
//   0x0010 EVENT     sticky, write 1 to clear: [0] capture frozen [1] FFT done [2] SSS done
//   0x0014 IRQEN     same bits
//   0x0018 THRESH    PSS metric / energy ratio, 8 bits (reset 24)
//   0x001C SAMPLES   running input sample counter
//   0x0020 PSS_NID2  0x0024 PSS_POS   0x0028 PSS_METRIC (metric / 1024)
//   0x0030 A_I  0x0034 A_Q  0x0038 B_I  0x003C B_Q   half correlations
//   0x0040 NCO_INC   0x0044 NCO_PHASE   0x0048 FFT_ADDR (first sample, low 11 bits of the counter)
//   0x0050 SSS_NID1  0x0054 SSS_BEST  0x0058 SSS_SECOND
//   0x2000 capture ring, 2048 x {4'b0, q[11:0], 4'b0, i[11:0]}, read only, readable once frozen
//   0x4000 FFT result, 256 x {q[15:0], i[15:0]}, bin order (0 = carrier), read only
//   0x5000 SSS soft values, 127 x signed 16 bits, write only
//   0x8000 baseband slot (g1_baseband_slot.v)
`default_nettype none

module g1_modem_ss (
    input  wire               clk,
    input  wire               rst_n,
    // bus slave
    input  wire               req,
    input  wire        [31:0] addr,
    input  wire               we,
    input  wire        [3:0]  be,
    input  wire        [31:0] wdata,
    output reg                ack,
    output reg         [31:0] rdata,
    output wire               irq,
    // receive samples from the RF transceiver, 7.68 Msps, synchronous to clk
    input  wire               rf_valid,
    input  wire signed [11:0] rf_i,
    input  wire signed [11:0] rf_q,
    // baseband slot power control
    output wire               bb_pwr_req,
    input  wire               bb_pwr_good,
    output wire               bb_clk_en,
    output wire               bb_rst_n,
    output wire               bb_iso
);
    // samples kept after the PSS peak: the rest of the 4-symbol SS/PBCH block plus margin
    localparam [31:0] TAIL = 32'd900;

    reg [1:0]  bst;                          // bus: 0 idle, 1 wait for memories, 2 answer
    wire       access = req && !ack && (bst == 2'd0);
    wire       wr     = access && we;
    wire [3:0] page   = addr[15:12];
    wire       wr_reg = wr && (page == 4'h0);

    // ------------------------------------------------ registers
    reg [2:0]  event_r, irqen;
    reg [7:0]  thresh;
    reg [31:0] nco_inc, nco_phase;
    reg [10:0] fft_addr;
    wire go_search = wr_reg && addr[11:2] == 10'h002 && wdata[0];
    wire go_fft    = wr_reg && addr[11:2] == 10'h002 && wdata[1];
    wire go_sss    = wr_reg && addr[11:2] == 10'h002 && wdata[2];

    // ------------------------------------------------ PSS detector
    reg  [31:0] count;
    wire        searching, found;
    wire [1:0]  nid2;
    wire [31:0] pos;
    wire [41:0] metric;
    wire signed [19:0] a_i, a_q, b_i, b_q;
    g1_nr_pss u_pss (
        .clk(clk), .rst_n(rst_n), .start(go_search),
        .iq_valid(rf_valid), .iq_i(rf_i), .iq_q(rf_q), .iq_count(count), .thresh(thresh),
        .searching(searching), .found(found), .nid2(nid2), .pos(pos), .metric(metric),
        .a_i(a_i), .a_q(a_q), .b_i(b_i), .b_q(b_q)
    );

    // ------------------------------------------------ capture ring
    reg  [23:0] ring [0:2047];
    reg  [23:0] ring_q;
    reg         frozen;
    wire [10:0] fft_cap_addr;
    wire        fft_busy, fft_done;
    wire [10:0] ring_ra = fft_busy ? fft_cap_addr : addr[12:2];
    wire        ring_full = found && !frozen && (count - pos >= TAIL);
    always @(posedge clk) begin
        if (rf_valid && !frozen) ring[count[10:0]] <= {rf_q, rf_i};
        ring_q <= ring[ring_ra];
    end
    always @(posedge clk) begin
        if (!rst_n) begin count <= 32'd0; frozen <= 1'b0; end
        else begin
            if (rf_valid) count <= count + 32'd1;
            if (go_search)      frozen <= 1'b0;
            else if (ring_full) frozen <= 1'b1;
        end
    end

    // ------------------------------------------------ rotator + FFT
    wire [31:0] fft_q;
    g1_nr_fft u_fft (
        .clk(clk), .rst_n(rst_n), .start(go_fft && !fft_busy), .start_addr(fft_addr),
        .nco_phase(nco_phase), .nco_inc(nco_inc), .busy(fft_busy), .done(fft_done),
        .cap_addr(fft_cap_addr), .cap_data(ring_q), .rd_addr(addr[9:2]), .rd_data(fft_q)
    );

    // ------------------------------------------------ SSS search
    wire        sss_busy, sss_done;
    wire [8:0]  nid1;
    wire signed [23:0] sss_best, sss_second;
    g1_nr_sss u_sss (
        .clk(clk), .rst_n(rst_n), .wr_en(wr && page == 4'h5), .wr_addr(addr[8:2]), .wr_data(wdata[15:0]),
        .start(go_sss && !sss_busy), .nid2(nid2), .busy(sss_busy), .done(sss_done),
        .nid1(nid1), .best(sss_best), .second(sss_second)
    );

    // ------------------------------------------------ baseband slot
    wire [31:0] slot_q;
    wire        slot_irq;
    g1_baseband_slot u_slot (
        .clk(clk), .rst_n(rst_n), .req(access && page == 4'h8), .addr(addr[4:0]), .we(we), .wdata(wdata),
        .rdata(slot_q), .irq(slot_irq), .bb_pwr_req(bb_pwr_req), .bb_pwr_good(bb_pwr_good),
        .bb_clk_en(bb_clk_en), .bb_rst_n(bb_rst_n), .bb_iso(bb_iso)
    );

    // ------------------------------------------------ bus side
    assign irq = |(event_r & irqen) | slot_irq;

    reg [31:0] reg_q;
    always @(*) begin
        case (addr[7:2])
            6'h00: reg_q = 32'h354D_444D;
            6'h01: reg_q = 32'd1;
            6'h03: reg_q = {27'd0, sss_busy, fft_busy, frozen, found, searching};
            6'h04: reg_q = {29'd0, event_r};
            6'h05: reg_q = {29'd0, irqen};
            6'h06: reg_q = {24'd0, thresh};
            6'h07: reg_q = count;
            6'h08: reg_q = {30'd0, nid2};
            6'h09: reg_q = pos;
            6'h0A: reg_q = metric[41:10];
            6'h0C: reg_q = {{12{a_i[19]}}, a_i};
            6'h0D: reg_q = {{12{a_q[19]}}, a_q};
            6'h0E: reg_q = {{12{b_i[19]}}, b_i};
            6'h0F: reg_q = {{12{b_q[19]}}, b_q};
            6'h10: reg_q = nco_inc;
            6'h11: reg_q = nco_phase;
            6'h12: reg_q = {21'd0, fft_addr};
            6'h14: reg_q = {23'd0, nid1};
            6'h15: reg_q = {{8{sss_best[23]}}, sss_best};
            6'h16: reg_q = {{8{sss_second[23]}}, sss_second};
            default: reg_q = 32'd0;
        endcase
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            bst <= 2'd0; ack <= 1'b0; rdata <= 32'd0;
            event_r <= 3'd0; irqen <= 3'd0; thresh <= 8'd24;
            nco_inc <= 32'd0; nco_phase <= 32'd0; fft_addr <= 11'd0;
        end else begin
            // events set by hardware win over a clear in the same clock
            event_r <= (event_r & ~((wr_reg && addr[11:2] == 10'h004) ? wdata[2:0] : 3'd0))
                       | {sss_done, fft_done, ring_full};
            if (wr_reg) case (addr[11:2])
                10'h005: irqen     <= wdata[2:0];
                10'h006: thresh    <= wdata[7:0];
                10'h010: nco_inc   <= wdata;
                10'h011: nco_phase <= wdata;
                10'h012: fft_addr  <= wdata[10:0];
                default: ;
            endcase
            // memories and the slot answer one clock after the access
            ack <= 1'b0;
            case (bst)
                2'd0: if (access) bst <= 2'd1;
                default: begin
                    bst <= 2'd0; ack <= 1'b1;
                    case (page)
                        4'h0:       rdata <= (addr[11:8] == 4'd0) ? reg_q : 32'd0;
                        4'h2, 4'h3: rdata <= {4'd0, ring_q[23:12], 4'd0, ring_q[11:0]};
                        4'h4:       rdata <= fft_q;
                        4'h8:       rdata <= slot_q;
                        default:    rdata <= 32'd0;
                    endcase
                end
            endcase
        end
    end
    wire unused = |be | |addr[31:16];
endmodule

`default_nettype wire
