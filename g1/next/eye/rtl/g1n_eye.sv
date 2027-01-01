// The eye of the next Aurora chip: camera, person detector and picture gate behind
// one wall. The rest of the chip, software included, can learn two things only:
//   * the map: one bit for each of the 300 cells of 16 x 16 pixels, "a person is here",
//     at a time fixed by the camera, not by the detector. 300 bits per picture at most.
//   * a recorded photo, through g1n_gate: lamp on, hash of every byte, people covered.
//     People are uncovered in one photo only if software asks for it and the wearer holds the switch on the
//     glasses (`allow_key`) as the picture starts. Software cannot do it alone, and the photo's statement says so.
// The camera's pixels have no other way out: formal/cone.py checks this on the netlist.
// If the detector is late or fails, every cell counts as a person.
//
// The AI engine is g1/npu2, unchanged. Its memory port ends in here: commands, weights
// and the pictures between the layers are in the eye's own memory, the camera's rows
// come from a small ring. External RAM is not used and can sleep.
//
// Registers, 32 bit:
//   0x00 CTRL    bit0 see, bit1 record the next picture, bit2 with people uncovered (both clear themselves), [11:8] a picture is
//                looked at every n camera pictures, [15:12] the map comes after n of them
//   0x04 STATUS  bit0 new map with a person, bit1 photo complete (write 1 to clear);
//                bit2 locked, bit3 lamp, bit4 RAM was too slow for the photo, bit5 interrupt enable (write with bit 7),
//                bit6 this photo shows people
//   0x08 LOAD_LO, 0x0C LOAD_HI   next word of commands and weights, only before LOCK
//   0x10 LOCK    ends loading until the next reset: [16:0] word address of the scores, [31:24] threshold
//   0x14 PHOTO   where the photo goes in RAM (128 bytes of statement, then the pixels)
//   0x18 COUNT   camera pictures since reset          0x1C ID "EYE1"
//   0x20..0x3C   SHA-256 of all loaded words and LOCK    0x40..0x5C  SHA-256 of the photo with its statement
//   0x80..0xA4   the map, first row in the lowest bits
`default_nettype none
// one port, answer one clock later; on a chip these become SRAM macros
module g1n_ram #(parameter int WORDS = 2048) (
    input wire clk, input wire en, input wire we, input wire [$clog2(WORDS)-1:0] addr, input wire [63:0] din, output logic [63:0] dout
);
    logic [63:0] data [0:WORDS - 1];
    always_ff @(posedge clk) if (en) begin if (we) data[addr] <= din; else dout <= data[addr]; end
endmodule

module g1n_eye #(
    parameter int WORDS = 90112,              // the eye's memory, 8 bytes each
    parameter int RING  = 11                  // camera ring, 2^RING words of four pixels
) (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         req,
    input  wire  [31:0] addr,
    input  wire         we,
    input  wire  [31:0] wdata,
    output logic        ack,
    output logic [31:0] rdata,
    output wire         irq,
    output wire         lamp,
    input  wire         allow_key,            // the wearer's switch, synchronous to clk, wired to the pin and nothing else
    // camera, RGB565, at least 4 clocks per pixel
    input  wire         cam_sof,
    input  wire         cam_valid,
    input  wire  [15:0] cam_pixel,
    // photos into RAM: writes only, there is no way to read
    output wire         p_req,
    output wire  [31:0] p_addr,
    output wire  [63:0] p_wdata,
    input  wire         p_gnt
);
    localparam int N = 300;

    // ------------------------------------------------ control, all from the bus and the camera's timing
    logic        see, rec, bare, locked, st_map, st_photo, slow, ie, hashed;
    logic [3:0]  every, after, cnt;
    logic [31:0] cfg, count, photo_at;
    logic [N-1:0] map;
    logic [255:0] net_hash;
    wire  [255:0] sha_hash;
    wire         open;
    wire         sha_ready, sha_done;
    logic [31:0] lo;
    logic [16:0] load_a;
    logic        running;                     // a picture is being looked at or waits for its release
    wire         begin_look = cam_sof && see && hashed && cnt == 4'd0;
    wire         release_m  = cam_sof && running && (cnt == after || (cnt == 4'd0 && after == every));
    assign irq = ie && (st_map || st_photo);

    wire acc   = req && !ack;
    wire wr    = acc && we;
    wire load  = wr && addr[7:2] == 6'd3 && !locked;
    wire lock  = wr && addr[7:2] == 6'd4 && !locked;
    wire loadh = load || lock;                // both wait until the hash takes the word

    // ------------------------------------------------ the AI engine and its reset for each picture
    logic [2:0]  kick;
    logic        e_clr;
    wire         e_ack, e_irq, m_req, m_we;
    wire  [31:0] m_addr;
    wire  [63:0] m_wdata;
    logic        m_rvalid, r_ring;
    wire         m_gnt;
    wire  [63:0] m_rdata;
    g1_npu2 u_npu (.clk, .rst_n(rst_n && !e_clr), .req(kick == 3'd4), .addr(32'd0), .we(1'b1), .wdata(32'd3), .ack(e_ack), .rdata(), .irq(e_irq),
        .m_req, .m_addr, .m_we, .m_be(), .m_wdata, .m_gnt, .m_rvalid, .m_rdata);

    // ------------------------------------------------ camera ring
    logic [47:0] sh;
    logic [1:0]  px;
    logic [15:0] wcnt;                        // words of this picture that have arrived
    logic        taking;
    wire  [63:0] ring_q;
    wire         ring_we = taking && cam_valid && px == 2'd3;
    wire         win  = m_addr[20];
    wire  [14:0] wa   = m_addr[17:3];
    wire         here = {1'b0, wa} < wcnt;
    wire         ring_re = m_req && !m_we && win && here && !ring_we;
    logic        overrun;                     // the engine came too late for a row
    g1n_ram #(.WORDS(1 << RING)) u_ring (.clk, .en(ring_we || ring_re), .we(ring_we), .addr(ring_we ? wcnt[RING-1:0] : wa[RING-1:0]), .din({cam_pixel, sh}), .dout(ring_q));

    // ------------------------------------------------ the eye's memory: filled from the bus before LOCK, afterwards the engine's alone
    wire  [63:0] mem_q;
    wire  [16:0] ma     = m_addr[19:3];
    wire         e_mem  = locked && m_req && !win;
    wire         mem_we = locked ? e_mem && m_we && ma >= cfg[16:0] : load && sha_ready;    // commands and weights stay as loaded
    wire         mem_en = locked ? e_mem : mem_we;
    wire  [16:0] mem_a  = locked ? ma : load_a;
    wire  [63:0] mem_d  = locked ? m_wdata : {wdata, lo};
    g1n_ram #(.WORDS(WORDS)) u_mem (.clk, .en(mem_en && int'(mem_a) < WORDS), .we(mem_we), .addr(mem_a), .din(mem_d), .dout(mem_q));
    assign m_gnt   = locked && (win ? !m_we && here && !ring_we : 1'b1);
    assign m_rdata = r_ring ? ring_q : mem_q;

    // ------------------------------------------------ scores become the map
    logic [N-1:0] found;
    logic         r_done;                     // the engine has finished, further writes do not count
    logic [8:0]   got;
    wire  [16:0]  cell_n = ma - cfg[16:0];
    wire          score  = e_mem && m_we && ma >= cfg[16:0] && cell_n < 17'(N) && !r_done;
    wire          good   = e_irq && got == 9'(N) && !overrun;

    // the only step from what the camera saw to the rest of the chip
    logic [N-1:0] map_next;
    assign map_next = good ? found : '1;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            {see, rec, bare, locked, st_map, ie, hashed} <= '0; every <= 4'd1; after <= 4'd1; cnt <= '0;
            cfg <= '0; count <= '0; photo_at <= '0; map <= '1; net_hash <= '0; lo <= '0; load_a <= '0; running <= 1'b0;
            kick <= '0; e_clr <= 1'b1; m_rvalid <= 1'b0; r_ring <= 1'b0; px <= '0; wcnt <= '0; taking <= 1'b0; overrun <= 1'b0;
            found <= '0; got <= '0; r_done <= 1'b0; ack <= 1'b0; rdata <= '0; sh <= '0;
        end else begin
            // -------------------------------- registers
            ack <= acc && (!loadh || sha_ready);
            if (acc) begin
                casez (addr[7:2])
                    6'd0:    rdata <= {16'd0, after, every, 5'd0, bare, rec, see};
                    6'd1:    rdata <= {25'd0, open, ie, slow, lamp, locked, st_photo, st_map};
                    6'd5:    rdata <= photo_at;
                    6'd6:    rdata <= count;
                    6'd7:    rdata <= 32'h4559_4531;
                    6'b001???: rdata <= net_hash[32*addr[4:2] +: 32];
                    6'b010???: rdata <= st_photo ? sha_hash[32*addr[4:2] +: 32] : 32'd0;
                    6'b10????: rdata <= addr[5:2] < 4'd10 ? 32'({20'd0, map} >> (32 * addr[5:2])) : 32'd0;
                    default: rdata <= 32'd0;
                endcase
            end
            if (wr) case (addr[7:2])
                6'd0: begin see <= wdata[0]; if (wdata[1]) begin rec <= 1'b1; bare <= wdata[2]; end if (|wdata[11:8]) every <= wdata[11:8]; if (|wdata[15:12]) after <= wdata[15:12]; end
                6'd1: begin if (wdata[0]) st_map <= 1'b0; if (wdata[7]) ie <= wdata[5]; end
                6'd2: lo <= wdata;
                6'd5: if (!lamp) photo_at <= {wdata[31:3], 3'd0};
                default: ;
            endcase
            if (load && sha_ready) load_a <= load_a + 17'd1;
            if (lock && sha_ready) begin locked <= 1'b1; cfg <= wdata; end
            if (locked && !hashed && sha_done) begin hashed <= 1'b1; net_hash <= sha_hash; end

            // -------------------------------- when to look, when to tell
            if (cam_sof) begin
                count <= count + 32'd1; rec <= 1'b0; bare <= 1'b0;
                if (!see || !hashed) begin cnt <= '0; map <= '1; running <= 1'b0; end
                else cnt <= cnt + 4'd1 >= every ? 4'd0 : cnt + 4'd1;
                if (begin_look) running <= 1'b1; else if (release_m) running <= 1'b0;
            end
            if (release_m && see) begin map <= map_next; if (|map_next) st_map <= 1'b1; end
            e_clr <= begin_look;
            kick  <= begin_look ? 3'd1 : kick == 3'd4 ? (e_ack ? 3'd0 : 3'd4) : kick != 3'd0 ? kick + 3'd1 : 3'd0;

            // -------------------------------- camera rows
            if (begin_look) begin taking <= 1'b1; px <= '0; wcnt <= '0; overrun <= 1'b0; found <= '0; got <= '0; r_done <= 1'b0; end
            else if (!e_clr) begin                  // in the clock of its reset the engine may still show the last picture's end
                if (cam_sof) taking <= 1'b0;
                if (taking && cam_valid) begin
                    px <= px + 2'd1; sh <= {cam_pixel, sh[47:16]};
                    if (ring_we) begin wcnt <= wcnt + 16'd1; if (wcnt == 16'd19199) taking <= 1'b0; end
                end
                if (ring_re && {1'b0, wa} + (16'd1 << RING) < wcnt + 16'd1) overrun <= 1'b1;
                if (score) begin found[cell_n[8:0]] <= signed'(m_wdata[7:0]) >= signed'(cfg[31:24]); got <= got + 9'd1; end
                if (e_irq) r_done <= 1'b1;
            end
            m_rvalid <= m_req && m_gnt && !m_we; r_ring <= win;
        end
    end

    // ------------------------------------------------ photos
    wire         g_valid, g_last;
    wire  [15:0] g_pixel;
    g1n_gate u_gate (.clk, .rst_n, .request(rec && hashed), .allow(bare && allow_key), .map, .sof(cam_sof), .valid(cam_valid), .pixel(cam_pixel),
                     .lamp, .open, .out_valid(g_valid), .out_pixel(g_pixel), .out_last(g_last));

    // statement in front of the pixels: what, which picture, what was covered, which detector decided
    logic [4:0]  hd;
    logic        sof_d;
    logic [1:0]  gp;
    logic [47:0] gs;
    logic [63:0] ff [0:31];
    logic [5:0]  fw, fr;
    logic        last_in, fin, wait_hash;
    logic [31:0] pa;
    wire         hd_on = hd != 5'd16;
    wire  [1023:0] statement = {255'd0, open, net_hash, 20'd0, map, cfg, count,
                                  64'h6f74_6f68_7020_3145, 64'h5945_4152_4f52_5541}     /* "AURORAEYE1 photo" */;
    wire         g_word = g_valid && gp == 2'd3;
    wire         f_have = fw != fr;
    wire         f_pop  = f_have && sha_ready && hashed && p_gnt;
    wire  [63:0] f_out  = ff[fr[4:0]];
    assign p_req = f_have && sha_ready && hashed; assign p_addr = pa; assign p_wdata = f_out;
    wire         sha_start = hashed && sof_d && lamp;
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            hd <= 5'd16; sof_d <= 1'b0; gp <= '0; gs <= '0; fw <= '0; fr <= '0; last_in <= 1'b0; fin <= 1'b0; pa <= '0; slow <= 1'b0;
        end else begin
            sof_d <= cam_sof; fin <= 1'b0;
            if (cam_sof) begin gp <= '0; fw <= '0; fr <= '0; last_in <= 1'b0; end
            else begin
                if (sof_d && lamp) begin hd <= '0; pa <= photo_at; slow <= 1'b0; end
                if (hd_on) begin ff[fw[4:0]] <= statement[64*hd[3:0] +: 64]; fw <= fw + 6'd1; hd <= hd + 5'd1; end
                if (g_valid) begin gp <= gp + 2'd1; gs <= {g_pixel, gs[47:16]}; end
                if (g_word) begin
                    ff[fw[4:0]] <= {g_pixel, gs}; fw <= fw + 6'd1; if (g_last) last_in <= 1'b1;
                    if (6'(fw - fr) >= 6'd32 || hd_on) slow <= 1'b1;
                end
                if (f_pop) begin fr <= fr + 6'd1; pa <= pa + 32'd8; end
                if (last_in && !f_have && sha_ready && !fin) begin fin <= 1'b1; last_in <= 1'b0; wait_hash <= 1'b1; end
            end
            if (wait_hash && sha_done) wait_hash <= 1'b0;
            if (sof_d && lamp) wait_hash <= 1'b0;
        end
        if (!rst_n) begin st_photo <= 1'b0; wait_hash <= 1'b0; end
        else if (wait_hash && sha_done) st_photo <= 1'b1;
        else if (sof_d && lamp) st_photo <= 1'b0;
        else if (wr && addr[7:2] == 6'd1 && wdata[1]) st_photo <= 1'b0;
    end

    logic fin_lock;                           // the loaded words are complete; held until the hash can take it
    always_ff @(posedge clk) if (!rst_n) fin_lock <= 1'b0; else if (lock && sha_ready) fin_lock <= 1'b1; else if (sha_ready) fin_lock <= 1'b0;
    g1n_sha256 u_sha (.clk, .rst_n, .start(sha_start), .valid(hashed ? f_pop : loadh), .ready(sha_ready),
        .data(hashed ? f_out : lock ? {32'd0, wdata} : {wdata, lo}), .finish(fin || fin_lock), .done(sha_done), .hash(sha_hash));
endmodule
`default_nettype wire
