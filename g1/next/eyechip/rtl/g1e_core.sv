// The eye chip behind its pins: camera, person detector and picture gate behind one wall. The processor beside
// it, and all of its software, can learn two things only:
//   * the map: one bit for each of the 300 cells of 32 x 32 camera pixels, "a person is here", at a time fixed by the
//     camera. If the detector is late or fails, or the picture has a wrong shape, every cell counts as a person.
//   * a recorded photo through g1e_gate: lamp burning, people grey, SHA-256 of every byte.
// Nothing happens at all before the loaded detector, its threshold and the camera's settings have the fingerprint that
// is burnt into the chip. The core of g1/next/eye, with the camera's raw format, the lamp's check, and no RAM port.
//
// Registers (number: meaning), 32 bit, over SPI:
//    0 CTRL    bit0 see, bit1 record the next picture, bit2 with people uncovered (bits 1, 2 clear themselves)
//    1 STATUS  bit0 new map with a person, bit1 photo complete, bit2 photo spoilt (write 1 to clear), bit3 interrupt enable
//              (write with bit 7), bit4 ready, bit5 detector refused, bit6 camera does not answer, bit8 lamp, bit9 lamp's check is
//              all right, bit10 this photo shows people
//    2, 3 LOAD  low and high half of the next word, before LOCK      4 LOCK  ends loading; the word is {register 2, this one}:
//              [16:0] address of the scores, [18:17] where red is, [19] vsync low during the picture, [31:24] threshold,
//              [39:32] gain of red, [47:40] of blue, [51:48] look at every n-th picture, [55:52] the map comes after n,
//              [60:56] a photo uses the map for at most n pictures, then everything is covered
//    6 COUNT   camera pictures since reset      7 ID "EYE2"      8..15 burnt-in fingerprint      16..23 SHA-256 of the photo
//   32..41 the map, first row in the lowest bits      64..95 the 128 bytes of statement that were hashed in front of the photo
`default_nettype none
module g1e_core #(parameter int WORDS = 90112, parameter int RING = 11, parameter int HOLD = 24, parameter int SETTLE = 14) (
    input  wire         clk, input wire rst_n,
    input  wire         req, input wire we, input wire [6:0] idx, input wire [31:0] wdata, output logic ack, output logic [31:0] rdata,
    output wire         irq,
    input  wire [255:0] fuses,                                        // fingerprint of the only detector this chip accepts
    input  wire         allow_key,                                    // the wearer's switch: the pin and nothing else
    output wire         lamp, input wire lamp_sense,
    input  wire         c_pclk, input wire c_vsync, input wire c_href, input wire [7:0] c_d,
    output wire         scl_low, output wire sda_low, input wire sda,
    output logic        o_pclk, output logic o_vsync, output logic o_href, output logic [7:0] o_d
);
    localparam int N = 300;
    logic         see, rec, bare, locked, hashed, ok, st_map, st_photo, st_spoilt, ie;
    logic [3:0]   cnt;       logic [4:0] age;
    logic [60:0]  cfg;       logic [31:0] count, lo;
    logic [N-1:0] map;
    wire  [255:0] sha_hash;
    wire          sha_ready, sha_done, set_done, set_fail;
    logic [16:0]  load_a;
    logic         running;
    wire          ready = ok && set_done && !set_fail;
    wire  [3:0]   every = cfg[51:48], after = cfg[55:52];
    assign irq = ie && (st_map || st_photo || st_spoilt);

    // ------------------------------------------------ the camera
    wire          sof, eol, eof, px_valid, bad;  wire [9:0] px_x;  wire [8:0] px_y;  wire [7:0] px;
    g1e_camera u_cam (.clk, .rst_n, .vs_low(cfg[19]), .pclk(c_pclk), .vsync(c_vsync), .href(c_href), .d(c_d),
                      .sof, .eol, .eof, .valid(px_valid), .x(px_x), .y(px_y), .pixel(px), .bad);
    wire          cam_valid;  wire [15:0] cam_pixel;
    g1e_bin u_bin (.clk, .rst_n, .red_at(cfg[18:17]), .gain_r(cfg[39:32]), .gain_b(cfg[47:40]), .sof, .valid(px_valid), .x(px_x), .y(px_y), .pixel(px),
                   .out_valid(cam_valid), .out_pixel(cam_pixel));

    wire begin_look = sof && see && ready && cnt == 4'd0;
    wire release_m  = sof && running && (cnt == after || (cnt == 4'd0 && after >= every));

    // ------------------------------------------------ bus
    wire acc   = req && !ack;
    wire wr    = acc && we;
    wire load  = wr && idx == 7'd3 && !locked;
    wire lock  = wr && idx == 7'd4 && !locked;
    wire loadh = load || lock;

    // ------------------------------------------------ the AI engine and its reset for each picture
    logic [2:0]  kick;       logic e_clr;
    wire         e_ack, e_irq, m_req, m_we, m_gnt;  wire [31:0] m_addr;  wire [63:0] m_wdata, m_rdata;
    logic        m_rvalid, r_ring;
    g1_npu2 u_npu (.clk, .rst_n(rst_n && !e_clr), .req(kick == 3'd4), .addr(32'd0), .we(1'b1), .wdata(32'd3), .ack(e_ack), .rdata(), .irq(e_irq),
        .m_req, .m_addr, .m_we, .m_be(), .m_wdata, .m_gnt, .m_rvalid, .m_rdata);

    // ------------------------------------------------ ring for the camera's rows
    logic [47:0] sh;         logic [1:0] pn;
    logic [15:0] wcnt;       logic taking, overrun;
    wire  [63:0] ring_q;
    wire         ring_we = taking && cam_valid && pn == 2'd3;
    wire         win  = m_addr[20];
    wire  [14:0] wa   = m_addr[17:3];
    wire         here = {1'b0, wa} < wcnt;
    wire         ring_re = m_req && !m_we && win && here && !ring_we;
    g1n_ram #(.WORDS(1 << RING)) u_ring (.clk, .en(ring_we || ring_re), .we(ring_we), .addr(ring_we ? wcnt[RING-1:0] : wa[RING-1:0]), .din({cam_pixel, sh}), .dout(ring_q));

    // ------------------------------------------------ the memory: filled before LOCK, read once for the camera's settings, then the engine's
    wire  [63:0] mem_q;      wire s_rd;  wire [16:0] s_a;
    wire  [16:0] ma     = m_addr[19:3];
    wire         e_mem  = ready && m_req && !win;
    wire         mem_we = locked ? e_mem && m_we && ma >= cfg[16:0] : load && sha_ready;
    wire         mem_en = ready ? e_mem : locked ? s_rd : mem_we;
    wire  [16:0] mem_a  = ready ? ma : locked ? s_a : load_a;
    g1n_ram #(.WORDS(WORDS)) u_mem (.clk, .en(mem_en && int'(mem_a) < WORDS), .we(mem_we), .addr(mem_a), .din(locked ? m_wdata : {wdata, lo}), .dout(mem_q));
    assign m_gnt   = ready && (win ? !m_we && here && !ring_we : 1'b1);
    assign m_rdata = r_ring ? ring_q : mem_q;
    // The list is read before the first picture. From then on the memory holds what the engine makes of pictures, and this way is shut.
    wire  [63:0] set_data;   assign set_data = ready ? 64'd0 : mem_q;
    g1e_i2c u_set (.clk, .rst_n, .start(ok), .top(load_a), .rd(s_rd), .addr(s_a), .data(set_data), .done(set_done), .fail(set_fail), .scl_low, .sda_low, .sda);

    // ------------------------------------------------ scores become the map
    logic [N-1:0] found;     logic r_done;  logic [8:0] got;
    wire  [16:0]  cell_n = ma - cfg[16:0];
    wire          score  = e_mem && m_we && ma >= cfg[16:0] && cell_n < 17'(N) && !r_done;
    wire          good   = e_irq && got == 9'(N) && !overrun;
    // the only step from what the camera saw to the processor
    logic [N-1:0] map_next;
    assign map_next = good ? found : '1;
    wire          old = age > cfg[60:56];
    wire  [N-1:0] map_used = old ? '1 : map;                          // what a photo is covered with

    // ------------------------------------------------ photo: statement and gate
    logic         g_lamp, sof_d;
    wire          lit, works, open, g_valid, g_last, g_fault;  wire [7:0] g_pixel;
    logic [N-1:0] s_map;     logic [31:0] s_count;
    wire  [1023:0] statement = {255'd0, open, fuses, 20'd0, s_map, cfg[31:0], s_count, 64'h6f74_6f68_7020_3245, 64'h5945_4152_4f52_5541};   // "AURORAEYE2 photo"
    g1e_gate u_gate (.clk, .rst_n, .request(rec && ready && works), .allow(bare && allow_key), .map(map_used), .lit, .bad, .sof, .valid(px_valid), .x(px_x), .y(px_y), .pixel(px),
                     .lamp(g_lamp), .open, .out_valid(g_valid), .out_pixel(g_pixel), .out_last(g_last), .fault(g_fault));
    g1e_lamp #(.HOLD(HOLD), .SETTLE(SETTLE)) u_lamp (.clk, .rst_n, .recording(g_lamp), .sense_pin(lamp_sense), .lamp, .lit, .works);

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            {see, rec, bare, locked, hashed, ok, st_map, ie} <= '0; cnt <= '0; age <= '1; cfg <= '0; count <= '0; map <= '1; lo <= '0;
            load_a <= '0; running <= 1'b0; kick <= '0; e_clr <= 1'b1; m_rvalid <= 1'b0; r_ring <= 1'b0; pn <= '0; wcnt <= '0; taking <= 1'b0; overrun <= 1'b0;
            found <= '0; got <= '0; r_done <= 1'b0; ack <= 1'b0; rdata <= '0; sh <= '0; s_map <= '1; s_count <= '0; sof_d <= 1'b0;
        end else begin
            sof_d <= sof;
            // -------------------------------- registers
            ack <= acc && (!loadh || sha_ready);
            if (acc) casez (idx)
                7'd0:       rdata <= {29'd0, bare, rec, see};
                7'd1:       rdata <= {21'd0, open, works, lamp, 1'b0, set_fail, hashed && !ok, ready, ie, st_spoilt, st_photo, st_map};
                7'd6:       rdata <= count;
                7'd7:       rdata <= 32'h4559_4532;
                7'b0001???: rdata <= fuses[32*idx[2:0] +: 32];
                7'b0010???: rdata <= st_photo ? sha_hash[32*idx[2:0] +: 32] : 32'd0;
                7'b0100???, 7'b010100?: rdata <= 32'({20'd0, map} >> (32 * idx[3:0]));
                7'b10?????: rdata <= statement[32*idx[4:0] +: 32];
                default:    rdata <= 32'd0;
            endcase
            if (wr) case (idx)
                7'd0: begin see <= wdata[0]; if (wdata[1]) begin rec <= 1'b1; bare <= wdata[2]; end end
                7'd1: begin if (wdata[0]) st_map <= 1'b0; if (wdata[7]) ie <= wdata[3]; end
                7'd2: lo <= wdata;
                default: ;
            endcase
            if (load && sha_ready) load_a <= load_a + 17'd1;
            if (lock && sha_ready) begin locked <= 1'b1; cfg <= {lo[28:0], wdata}; end
            if (locked && !hashed && sha_done) begin hashed <= 1'b1; ok <= sha_hash == fuses; end

            // -------------------------------- when to look, when to tell
            if (sof) begin
                count <= count + 32'd1; rec <= 1'b0; bare <= 1'b0;
                if (!see || !ready) begin cnt <= '0; map <= '1; running <= 1'b0; age <= '1; end
                else begin
                    cnt <= cnt + 4'd1 >= every ? 4'd0 : cnt + 4'd1;
                    if (begin_look) running <= 1'b1; else if (release_m) running <= 1'b0;
                    if (release_m) begin map <= map_next; age <= 5'(after); if (|map_next) st_map <= 1'b1; end
                    else if (!(&age)) age <= age + 5'd1;
                end
            end
            if (sof_d && g_lamp) begin s_map <= map_used; s_count <= count; end
            e_clr <= begin_look;
            kick  <= begin_look ? 3'd1 : kick == 3'd4 ? (e_ack ? 3'd0 : 3'd4) : kick != 3'd0 ? kick + 3'd1 : 3'd0;

            // -------------------------------- rows for the engine
            if (begin_look) begin taking <= 1'b1; pn <= '0; wcnt <= '0; overrun <= 1'b0; found <= '0; got <= '0; r_done <= 1'b0; end
            else if (!e_clr) begin                  // in the clock of its reset the engine may still show the last picture's end
                if (sof) taking <= 1'b0;
                if (taking && bad) overrun <= 1'b1;
                if (taking && cam_valid) begin
                    pn <= pn + 2'd1; sh <= {cam_pixel, sh[47:16]};
                    if (ring_we) begin wcnt <= wcnt + 16'd1; if (wcnt == 16'd19199) taking <= 1'b0; end
                end
                if (ring_re && {1'b0, wa} + (16'd1 << RING) < wcnt + 16'd1) overrun <= 1'b1;
                if (score) begin found[cell_n[8:0]] <= signed'(m_wdata[7:0]) >= signed'(cfg[31:24]); got <= got + 9'd1; end
                if (e_irq) r_done <= 1'b1;
            end
            m_rvalid <= m_req && m_gnt && !m_we; r_ring <= win;
        end
    end

    // ------------------------------------------------ the photo leaves on pins that look like a camera's, and is hashed on the way
    logic [4:0]  hd;         logic [2:0] gp;  logic [55:0] gs;
    logic [63:0] ff [0:7];   logic [3:0] fw, fr;
    logic        last_in, fin, wait_hash, slow, going, whole;  // going: from the first line until the hash is there
    wire         hd_on = hd != 5'd16;
    wire         f_have = fw != fr;
    wire         f_go  = (hd_on || f_have) && sha_ready && hashed && !(sof || sof_d);
    wire  [63:0] f_out = hd_on ? statement[64*hd[3:0] +: 64] : ff[fr[2:0]];
    wire         p_start = sof_d && g_lamp;
    logic        start_q;                                             // one later: the statement is complete
    logic        l_end, f_end;
    logic [2:0]  ph;                                                  // six clocks per pixel
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            hd <= 5'd16; {gp, gs, fw, fr, last_in, fin, wait_hash, slow, going, whole, start_q, ph, l_end, f_end} <= '0;
            {st_photo, st_spoilt, o_pclk, o_vsync, o_href} <= '0; o_d <= 8'h80;
        end else begin
            fin <= 1'b0; start_q <= p_start;
            if (sof) begin
                gp <= '0; fw <= '0; fr <= '0; last_in <= 1'b0; hd <= 5'd16; wait_hash <= 1'b0;
                if (going) st_spoilt <= 1'b1;                     // the picture was cut short
            end else begin
                if (start_q) hd <= '0;
                if (eof && going && !whole) begin going <= 1'b0; st_spoilt <= 1'b1; end       // pixels are missing
                if (g_valid) begin gp <= gp + 3'd1; gs <= {g_pixel, gs[55:8]}; end
                if (g_valid && gp == 3'd7) begin
                    ff[fw[2:0]] <= {g_pixel, gs}; fw <= fw + 4'd1; if (g_last) begin last_in <= 1'b1; whole <= 1'b1; end
                    if (4'(fw - fr) >= 4'd8) slow <= 1'b1;
                end
                if (f_go) begin if (hd_on) hd <= hd + 5'd1; else fr <= fr + 4'd1; end
                if (last_in && !f_have && sha_ready && !fin) begin fin <= 1'b1; last_in <= 1'b0; wait_hash <= 1'b1; end
                if (wait_hash && sha_done) begin wait_hash <= 1'b0; going <= 1'b0; if (g_fault || slow) st_spoilt <= 1'b1; else st_photo <= 1'b1; end
            end
            if (p_start) begin st_photo <= 1'b0; st_spoilt <= 1'b0; slow <= 1'b0; whole <= 1'b0; going <= 1'b1; end
            else if (wr && idx == 7'd1) begin if (wdata[1]) st_photo <= 1'b0; if (wdata[2]) st_spoilt <= 1'b0; end
            // camera pins: data changes as pclk falls, and is read as it rises
            // and the last pixel of a line is held as long as the others
            if (eol && o_href) l_end <= 1'b1; if (eof || sof) f_end <= 1'b1;
            if (p_start) begin o_vsync <= 1'b1; f_end <= 1'b0; end else if (f_end && !o_href) o_vsync <= 1'b0;
            if (g_valid) begin o_d <= g_pixel; o_href <= 1'b1; l_end <= 1'b0; ph <= '0; end
            else if (ph != 3'd5) ph <= ph + 3'd1;
            else if (!o_href) ph <= '0;
            else if (l_end) begin o_href <= 1'b0; o_d <= 8'h80; l_end <= 1'b0; ph <= '0; end
            o_pclk <= ph >= 3'd2 && ph <= 3'd5 && g_lamp && !g_valid;
        end
    end

    logic fin_lock;
    always_ff @(posedge clk) if (!rst_n) fin_lock <= 1'b0; else if (lock && sha_ready) fin_lock <= 1'b1; else if (sha_ready) fin_lock <= 1'b0;
    g1n_sha256 u_sha (.clk, .rst_n, .start(hashed && p_start), .valid(hashed ? f_go : loadh), .ready(sha_ready),
        .data(hashed ? f_out : lock ? {lo, wdata} : {wdata, lo}), .finish(fin || fin_lock), .done(sha_done), .hash(sha_hash));
endmodule
`default_nettype wire
