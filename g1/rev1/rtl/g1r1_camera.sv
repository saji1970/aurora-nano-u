// Aurora G1 rev 1: camera capture. Takes a parallel camera stream (DVP: pixel
// clock, VSYNC, HREF, 8 data bits, the interface of small sensors such as the
// OV2640/OV5640) and writes frames to DRAM. Bytes are stored as they arrive,
// so the pixel format (RGB565, YUV422, JPEG) is up to the sensor.
//
//   0x00 CTRL    bit0 enable, bit1 irq enable, bit2 clock for the sensor (clk / 2)
//   0x04 STATUS  bit0 frame done, bit1 overflow, bit2 frame dropped (write 1 to
//                clear); bit8 a next buffer is queued, bit9 capturing
//   0x08 NEXT    address of the next frame buffer (8-byte aligned); writing
//                queues it. A frame that starts with nothing queued is skipped.
//   0x0C LIMIT   buffer size in bytes, multiple of 8; longer frames are cut
//   0x10 DONE    address of the last finished buffer
//   0x14 BYTES   bytes written in the last finished frame
//   0x18 LINES   lines in the last finished frame
//   0x1C ID      "CAM1"
//
// cam_* must already be synchronous to clk (a two-flop synchroniser on the
// board top); the pixel clock is sampled, so it can be up to clk/4.
`default_nettype none

module g1r1_camera (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         req,
    input  wire  [31:0] addr,
    input  wire         we,
    input  wire  [31:0] wdata,
    output logic        ack,
    output logic [31:0] rdata,
    output wire         irq,
    // memory write port
    output wire         m_req,
    output wire  [31:0] m_addr,
    output wire  [63:0] m_wdata,
    input  wire         m_gnt,
    // sensor
    output logic        cam_xclk,
    input  wire         cam_pclk,
    input  wire         cam_vsync,            // high between frames
    input  wire         cam_href,
    input  wire  [7:0]  cam_data
);
    logic        xen, en, ie, st_done, st_ovf, st_drop, queued, active;
    logic [31:0] nxt, cur, limit, done_a, done_n, bytes;
    logic [15:0] lines, done_l;
    assign irq = ie && (st_done || st_ovf);

    // 8-word write FIFO
    logic [63:0] fifo [0:7];
    logic [2:0]  wp, rp;
    logic [3:0]  cnt;
    logic [63:0] sh;
    logic [31:0] wa;
    logic        ending;
    assign m_req   = (cnt != 4'd0);
    assign m_addr  = wa;
    assign m_wdata = fifo[rp];
    wire   pop     = m_req && m_gnt;

    logic pclk_d, vs_d, href_d;
    wire  sample = cam_pclk && !pclk_d;
    wire  sof    = vs_d && !cam_vsync;
    wire  eof    = !vs_d && cam_vsync;
    wire  take   = active && !ending && sample && cam_href && (bytes < limit);
    wire  [63:0] sh_n = {cam_data, sh[63:8]};
    // a full word, or the last partial word of a frame padded with zeros
    wire  flush  = active && !ending && eof && (bytes[2:0] != 3'd0);
    wire  want   = (take && bytes[2:0] == 3'd7) || flush;
    wire  push   = want && (cnt != 4'd8);
    wire  [63:0] pad = sh >> (7'd64 - {1'b0, bytes[2:0], 3'd0});

    wire acc = req && !ack;
    wire queue_now = acc && we && (addr[4:2] == 3'd2);

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            ack <= 1'b0; rdata <= '0;
            {cam_xclk, xen, en, ie, st_done, st_ovf, st_drop, queued, active, ending} <= '0;
            {nxt, cur, limit, done_a, done_n, bytes, wa} <= '0;
            {lines, done_l} <= '0; {wp, rp, cnt} <= '0; sh <= '0;
            {pclk_d, vs_d, href_d} <= '0;
        end else begin
            pclk_d <= cam_pclk; vs_d <= cam_vsync; href_d <= cam_href;

            cam_xclk <= xen && !cam_xclk;

            // registers
            ack <= acc;
            if (acc) begin
                case (addr[4:2])
                    3'd0: rdata <= {29'd0, xen, ie, en};
                    3'd1: rdata <= {22'd0, active, queued, 5'd0, st_drop, st_ovf, st_done};
                    3'd2: rdata <= nxt;
                    3'd3: rdata <= limit;
                    3'd4: rdata <= done_a;
                    3'd5: rdata <= done_n;
                    3'd6: rdata <= {16'd0, done_l};
                    default: rdata <= 32'h4341_4D31;
                endcase
                if (we) case (addr[4:2])
                    3'd0: {xen, ie, en} <= wdata[2:0];
                    3'd1: begin
                        if (wdata[0]) st_done <= 1'b0;
                        if (wdata[1]) st_ovf  <= 1'b0;
                        if (wdata[2]) st_drop <= 1'b0;
                    end
                    3'd2: nxt   <= {wdata[31:3], 3'b000};
                    3'd3: limit <= {wdata[31:3], 3'b000};
                    default: ;
                endcase
            end

            // capture
            if (!en) queued <= 1'b0;
            else if (queue_now) queued <= 1'b1;
            if (en && sof && !active) begin
                if (queued) begin
                    active <= 1'b1; queued <= queue_now; cur <= nxt; wa <= nxt;
                    bytes <= '0; lines <= '0;
                end else st_drop <= 1'b1;
            end
            if (take) begin sh <= sh_n; bytes <= bytes + 32'd1; end
            if (active && !ending && href_d && !cam_href) lines <= lines + 16'd1;
            if (active && eof) ending <= 1'b1;
            if (push) begin fifo[wp] <= flush ? pad : sh_n; wp <= wp + 3'd1; end
            if (want && !push) st_ovf <= 1'b1;
            if (pop) begin rp <= rp + 3'd1; wa <= wa + 32'd8; end
            cnt <= cnt + {3'd0, push} - {3'd0, pop};

            // finished once the last word has left (also after a disable)
            if (active && (ending || !en) && cnt == 4'd0 && !push) begin
                active <= 1'b0; ending <= 1'b0;
                if (en) begin
                    st_done <= 1'b1; done_a <= cur; done_n <= bytes; done_l <= lines;
                end
            end
        end
    end
endmodule

`default_nettype wire
