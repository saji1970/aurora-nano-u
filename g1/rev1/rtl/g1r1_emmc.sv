// Aurora G1 rev 1: host controller for the built-in storage, an eMMC chip
// soldered to the board. 1 or 8 data lines, one edge per clock, 512-byte
// blocks moved by DMA. At clk = 48 MHz the bus runs at 24 MHz: 24 MB/s.
//
//   0x00 CLKDIV  bus clock = clk / (2 * (CLKDIV + 1))
//   0x04 CFG     bit0 8 data lines, bit1 hold the chip in reset, bit2 write 1: abandon the data transfer
//   0x08 ARG     command argument
//   0x0C CMD     write starts it. [5:0] index  [7:6] answer: 0 none, 1 short, 2 long, 3 short without CRC
//                bit8 data blocks follow, bit9 they are read, bit10 wait while the chip signals busy
//   0x10 BLOCKS  [15:0] number of blocks
//   0x14 DMA     memory address, 8-byte aligned
//   0x18 STATUS  bit0 command finished, bit1 data or busy finished, bit2 no answer, bit3 answer CRC,
//                bit4 data timeout, bit5 data CRC (write 1 to clear). bit31 working
//   0x1C IRQEN   interrupt while (STATUS & IRQEN) != 0
//   0x20 RESP0..RESP3   short answer in RESP0; long answer, highest word in RESP3
//   0x30 TIMEOUT data and busy timeout in bus clocks
//   0x34 ID      "EMC1"
//
// Everything is decided on the rising edge of the bus clock and driven on the
// falling edge. The clock stops while memory cannot keep up, and when idle.
`default_nettype none

module g1r1_emmc (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         req,
    input  wire  [31:0] addr,
    input  wire         we,
    input  wire  [31:0] wdata,
    output logic        ack,
    output logic [31:0] rdata,
    output wire         irq,

    // DMA, see g1r1_mem_arb.sv for the protocol
    output wire         m_req,
    output wire  [31:0] m_addr,
    output wire         m_we,
    output wire  [7:0]  m_be,
    output wire  [63:0] m_wdata,
    input  wire         m_gnt,
    input  wire         m_rvalid,
    input  wire  [63:0] m_rdata,

    // eMMC pins, before the pads
    output logic        emmc_clk,
    output wire         emmc_rst_n,
    input  wire         emmc_cmd_i,
    output logic        emmc_cmd_o,
    output logic        emmc_cmd_oe,
    input  wire  [7:0]  emmc_dat_i,
    output logic [7:0]  emmc_dat_o,
    output logic        emmc_dat_oe
);
    function automatic logic [6:0] crc7(input logic [6:0] c, input logic b);
        crc7 = {c[5:0], 1'b0} ^ ((c[6] ^ b) ? 7'h09 : 7'h00);
    endfunction
    function automatic logic [15:0] crc16(input logic [15:0] c, input logic b);
        crc16 = {c[14:0], 1'b0} ^ ((c[15] ^ b) ? 16'h1021 : 16'h0000);
    endfunction

    // ------------------------------------------------------------ registers
    logic [7:0]       div;
    logic             wide, in_rst;
    logic [31:0]      arg, timeout;
    logic [10:0]      cmd;
    logic [15:0]      blocks;
    logic [5:0]       st, ie, ev;
    logic [3:0][31:0] resp;
    logic             start, abort, dma_load;
    logic [31:0]      dma_base;
    wire              working;

    assign irq        = |(st & ie);
    assign emmc_rst_n = !in_rst && rst_n;

    wire acc = req && !ack;
    always_ff @(posedge clk) begin
        start <= 1'b0; abort <= 1'b0;
        if (!rst_n) begin
            ack <= 1'b0; rdata <= '0; div <= 8'd62; wide <= 1'b0; in_rst <= 1'b0; arg <= '0; cmd <= '0;
            blocks <= '0; st <= '0; ie <= '0; dma_base <= '0; timeout <= 32'd12_500_000;
        end else begin
            ack <= acc;
            st  <= st | ev;
            if (acc) begin
                case (addr[5:2])
                    4'h0: rdata <= {24'd0, div};
                    4'h1: rdata <= {30'd0, in_rst, wide};
                    4'h2: rdata <= arg;
                    4'h3: rdata <= {21'd0, cmd};
                    4'h4: rdata <= {16'd0, blocks};
                    4'h5: rdata <= dma_base;
                    4'h6: rdata <= {working, 25'd0, st};
                    4'h7: rdata <= {26'd0, ie};
                    4'h8, 4'h9, 4'hA, 4'hB: rdata <= resp[addr[3:2]];
                    4'hC: rdata <= timeout;
                    4'hD: rdata <= 32'h454D4331;
                    default: rdata <= '0;
                endcase
                if (we)
                    case (addr[5:2])
                        4'h0: div <= wdata[7:0];
                        4'h1: begin wide <= wdata[0]; in_rst <= wdata[1]; abort <= wdata[2]; end
                        4'h2: arg <= wdata;
                        4'h3: begin cmd <= wdata[10:0]; start <= 1'b1; end
                        4'h4: blocks <= wdata[15:0];
                        4'h5: dma_base <= {wdata[31:3], 3'd0};
                        4'h6: st <= (st & ~wdata[5:0]) | ev;
                        4'h7: ie <= wdata[5:0];
                        4'hC: timeout <= wdata;
                        default: ;
                    endcase
            end
        end
    end

    // ------------------------------------------------------------ bus clock
    typedef enum logic [2:0] { C_IDLE, C_TX, C_WAIT, C_RX, C_END } cst_t;
    typedef enum logic [3:0] { D_IDLE, D_ARMED, R_WAIT, R_DATA, R_CRC, R_FLUSH,
                               W_GAP, W_START, W_DATA, W_CRC, W_END, W_TOKEN, W_BUSY, B_BUSY } dst_t;
    cst_t        cs;
    dst_t        ds;
    logic [7:0]  dcnt;
    logic [4:0]  idle;                        // clocks still owed after the last activity
    logic        stall;
    wire         run  = (idle != 0) && !(stall && !emmc_clk);
    wire         tick = run && (dcnt == div);
    wire         rise = tick && !emmc_clk;
    wire         fall = tick && emmc_clk;
    assign working = start || (cs != C_IDLE) || (ds != D_IDLE);

    always_ff @(posedge clk)
        if (!rst_n) begin emmc_clk <= 1'b0; dcnt <= '0; idle <= '0; end
        else begin
            if (working)                  idle <= 5'd16;
            else if (fall && idle != 0)   idle <= idle - 5'd1;
            if (!run)                     dcnt <= '0;
            else if (tick) begin dcnt <= '0; emmc_clk <= !emmc_clk; end
            else                          dcnt <= dcnt + 8'd1;
        end

    logic       cmd_n, cmd_oe_n, dat_oe_n;    // decided at rise, driven at fall
    logic [7:0] dat_n;
    always_ff @(posedge clk)
        if (!rst_n) begin emmc_cmd_o <= 1'b1; emmc_cmd_oe <= 1'b0; emmc_dat_o <= 8'hFF; emmc_dat_oe <= 1'b0; end
        else if (fall) begin emmc_cmd_o <= cmd_n; emmc_cmd_oe <= cmd_oe_n; emmc_dat_o <= dat_n; emmc_dat_oe <= dat_oe_n; end

    // ------------------------------------------------------------ command line
    logic [39:0]  csh;
    logic [7:0]   cn;
    logic [6:0]   ccrc;
    logic [127:0] rsh;
    logic         cmd_sent, cmd_ok;           // pulses for the data side
    wire  [1:0]   rtype = cmd[7:6];

    always_ff @(posedge clk) begin
        ev[0] <= 1'b0; ev[2] <= 1'b0; ev[3] <= 1'b0;
        cmd_sent <= 1'b0; cmd_ok <= 1'b0;
        if (!rst_n) begin
            cs <= C_IDLE; cmd_n <= 1'b1; cmd_oe_n <= 1'b0; resp <= '0;
            csh <= '0; cn <= '0; ccrc <= '0; rsh <= '0;
        end else begin
            if (start) begin
                cs <= C_TX; cn <= '0; ccrc <= '0;
                csh <= {2'b01, cmd[5:0], arg};
            end else if (rise)
                case (cs)
                    C_TX: begin
                        cmd_oe_n <= 1'b1; cn <= cn + 8'd1;
                        if (cn < 8'd40) begin cmd_n <= csh[39]; csh <= csh << 1; ccrc <= crc7(ccrc, csh[39]); end
                        else if (cn < 8'd47) begin cmd_n <= ccrc[6]; ccrc <= ccrc << 1; end
                        else if (cn == 8'd47) cmd_n <= 1'b1;
                        else begin
                            cmd_oe_n <= 1'b0; cn <= '0; cmd_sent <= 1'b1;
                            cs <= (rtype == 2'd0) ? C_END : C_WAIT;
                        end
                    end
                    C_WAIT:
                        if (!emmc_cmd_i && cn > 8'd0) begin cs <= C_RX; cn <= 8'd1; ccrc <= crc7('0, 1'b0); rsh <= '0; end
                        else if (cn == 8'd100) begin ev[2] <= 1'b1; ev[0] <= 1'b1; cs <= C_IDLE; end
                        else cn <= cn + 8'd1;
                    C_RX: begin
                        rsh <= {rsh[126:0], emmc_cmd_i}; cn <= cn + 8'd1;
                        if (cn < 8'd40) ccrc <= crc7(ccrc, emmc_cmd_i);
                        if (cn == (rtype == 2'd2 ? 8'd135 : 8'd47)) cs <= C_END;
                    end
                    C_END: begin
                        cs <= C_IDLE; ev[0] <= 1'b1;
                        if (rtype == 2'd2) resp <= rsh;
                        else if (rtype != 2'd0) resp[0] <= rsh[39:8];
                        // bits 7:1 are the CRC of the 40 bits before it; the long answer has its own inside
                        if (rtype == 2'd1 && rsh[7:1] != ccrc) ev[3] <= 1'b1; else cmd_ok <= 1'b1;
                    end
                    default: cs <= C_IDLE;
                endcase
        end
    end

    // ------------------------------------------------------------ data lines
    logic [12:0]      n;                      // clocks inside the block
    logic [15:0]      left;                   // blocks to go
    logic [31:0]      wait_cnt;
    logic [7:0][15:0] dcrc;
    logic             bad;
    logic [63:0]      word;                   // the word on the wires
    logic [2:0]       bidx;                   // byte inside it
    logic [2:0]       bitn;                   // bit inside the byte, one-line mode
    logic [6:0]       sreg;
    logic [2:0]       token;
    logic [1:0]       tokn;
    logic             tok_on;
    wire  [12:0]      block_clks = wide ? 13'd512 : 13'd4096;
    wire              byte_end   = wide || (bitn == 3'd7);
    wire  [7:0]       byte_in    = wide ? emmc_dat_i : {sreg, emmc_dat_i[0]};
    wire              is_read    = cmd[9];

    // memory side: one word waiting for memory in each direction
    logic        wpend;                       // read from eMMC: word to store
    logic [63:0] wword;
    logic        nvalid, nbusy;               // write to eMMC: next word fetched, fetch under way
    logic [63:0] nword;
    logic [31:0] maddr;
    logic [22:0] fetch;                       // words still to fetch
    logic        take;                        // the data side takes nword

    assign m_req   = wpend || (fetch != 0 && !nvalid && !nbusy);
    assign m_we    = wpend;
    assign m_addr  = maddr;
    assign m_be    = 8'hFF;
    assign m_wdata = wword;
    assign stall   = (ds == R_DATA && wpend && bidx == 3'd7) ||
                     (ds == W_DATA && !nvalid && bidx == 3'd7 && n + 13'd8 < block_clks);

    wire word_in = rise && ds == R_DATA && byte_end && bidx == 3'd7;
    always_ff @(posedge clk)
        if (!rst_n) begin wpend <= 1'b0; nvalid <= 1'b0; nbusy <= 1'b0; fetch <= '0; maddr <= '0; wword <= '0; nword <= '0; end
        else begin
            if (word_in) begin wpend <= 1'b1; wword <= {byte_in, word[63:8]}; end
            else if (m_gnt && wpend) wpend <= 1'b0;
            if (m_gnt && m_req) maddr <= maddr + 32'd8;
            if (m_gnt && m_req && !m_we) begin nbusy <= 1'b1; fetch <= fetch - 23'd1; end
            if (m_rvalid) begin nbusy <= 1'b0; nvalid <= 1'b1; nword <= m_rdata; end
            if (take) nvalid <= 1'b0;
            if (start && cmd[8]) begin maddr <= dma_base; nvalid <= 1'b0; fetch <= is_read ? '0 : {1'b0, blocks, 6'd0}; end
            if (abort) begin wpend <= 1'b0; nvalid <= 1'b0; fetch <= '0; end
        end

    // outgoing bits: the byte on the wires is word[7:0], lowest address first
    wire [7:0] lanes_out = wide ? word[7:0] : {7'h7F, word[7 - bitn]};

    always_ff @(posedge clk) begin
        ev[1] <= 1'b0; ev[4] <= 1'b0; ev[5] <= 1'b0; take <= 1'b0;
        if (!rst_n || abort) begin
            ds <= D_IDLE; dat_n <= 8'hFF; dat_oe_n <= 1'b0; n <= '0; left <= '0; wait_cnt <= '0; dcrc <= '0; bad <= 1'b0;
            word <= '0; bidx <= '0; bitn <= '0; sreg <= '0; token <= '0; tokn <= '0; tok_on <= 1'b0;
        end else if (start) begin
            left <= blocks; bad <= 1'b0; ds <= (cmd[8] || cmd[10]) ? D_ARMED : D_IDLE;
        end else if (ds == D_ARMED) begin
            wait_cnt <= '0; n <= '0;
            if (ev[2] || ev[3])                                 ds <= D_IDLE;   // no valid answer: no data
            else if (cmd_sent && cmd[8] && is_read)             ds <= R_WAIT;   // data may overtake the answer
            else if (cmd_ok)                                    ds <= cmd[8] ? W_GAP : B_BUSY;
        end else if (ds == R_FLUSH) begin
            if (!wpend) begin ds <= D_IDLE; ev[1] <= 1'b1; ev[5] <= bad; end
        end else if (rise) begin
            wait_cnt <= wait_cnt + 32'd1;
            case (ds)
                R_WAIT: begin
                    n <= '0; dcrc <= '0; bidx <= '0; bitn <= '0;
                    if (!emmc_dat_i[0]) ds <= R_DATA;
                    else if (wait_cnt == timeout) begin ds <= D_IDLE; ev[4] <= 1'b1; ev[1] <= 1'b1; end
                end
                R_DATA: begin
                    n <= n + 13'd1; sreg <= {sreg[5:0], emmc_dat_i[0]}; bitn <= bitn + 3'd1;
                    for (int i = 0; i < 8; i++) dcrc[i] <= crc16(dcrc[i], emmc_dat_i[i]);
                    if (byte_end) begin word <= {byte_in, word[63:8]}; bidx <= bidx + 3'd1; end
                    if (n == block_clks - 13'd1) begin ds <= R_CRC; n <= '0; end
                end
                R_CRC: begin                  // 16 CRC bits, then the end bit
                    n <= n + 13'd1; wait_cnt <= '0;
                    if (n < 13'd16)
                        for (int i = 0; i < 8; i++) begin
                            dcrc[i] <= dcrc[i] << 1;
                            if ((i == 0 || wide) && dcrc[i][15] != emmc_dat_i[i]) bad <= 1'b1;
                        end
                    else begin left <= left - 16'd1; ds <= (left == 16'd1) ? R_FLUSH : R_WAIT; end
                end

                W_GAP: begin
                    n <= n + 13'd1; dcrc <= '0; bidx <= '0; bitn <= '0;
                    if (n >= 13'd4 && nvalid) begin word <= nword; take <= 1'b1; ds <= W_START; end
                end
                W_START: begin dat_oe_n <= 1'b1; dat_n <= 8'h00; n <= '0; ds <= W_DATA; end
                W_DATA: begin
                    dat_n <= lanes_out; n <= n + 13'd1; bitn <= bitn + 3'd1;
                    for (int i = 0; i < 8; i++) dcrc[i] <= crc16(dcrc[i], lanes_out[i]);
                    if (byte_end) begin
                        bidx <= bidx + 3'd1; word <= word >> 8;
                        if (bidx == 3'd7 && n != block_clks - 13'd1) begin word <= nword; take <= 1'b1; end
                    end
                    if (n == block_clks - 13'd1) begin ds <= W_CRC; n <= '0; end
                end
                W_CRC: begin
                    n <= n + 13'd1;
                    for (int i = 0; i < 8; i++) begin dat_n[i] <= dcrc[i][15]; dcrc[i] <= dcrc[i] << 1; end
                    if (n == 13'd16) begin dat_n <= 8'hFF; ds <= W_END; end
                end
                W_END: begin dat_oe_n <= 1'b0; wait_cnt <= '0; tokn <= '0; tok_on <= 1'b0; n <= '0; ds <= W_TOKEN; end
                W_TOKEN: begin                // the chip answers: start bit, 010 = accepted
                    if (n == 13'd0) n <= 13'd1;
                    if (!tok_on) begin
                        if (n != 13'd0 && !emmc_dat_i[0]) tok_on <= 1'b1;
                        else if (wait_cnt == timeout || wait_cnt == 32'd1000) begin ds <= D_IDLE; ev[4] <= 1'b1; ev[1] <= 1'b1; end
                    end else begin
                        token <= {token[1:0], emmc_dat_i[0]}; tokn <= tokn + 2'd1;
                        if (tokn == 2'd2) begin
                            ds <= W_BUSY; n <= '0; wait_cnt <= '0;
                            if ({token[1:0], emmc_dat_i[0]} != 3'b010) bad <= 1'b1;
                        end
                    end
                end
                W_BUSY: begin
                    if (n != 13'd3) n <= n + 13'd1;
                    else if (emmc_dat_i[0]) begin
                        n <= '0; left <= left - 16'd1;
                        if (left == 16'd1 || bad) begin ds <= D_IDLE; ev[1] <= 1'b1; ev[5] <= bad; end else ds <= W_GAP;
                    end else if (wait_cnt == timeout) begin ds <= D_IDLE; ev[4] <= 1'b1; ev[1] <= 1'b1; end
                end
                B_BUSY:
                    if (n != 13'd4) n <= n + 13'd1;
                    else if (emmc_dat_i[0]) begin ds <= D_IDLE; ev[1] <= 1'b1; end
                    else if (wait_cnt == timeout) begin ds <= D_IDLE; ev[4] <= 1'b1; ev[1] <= 1'b1; end
                default: ds <= D_IDLE;
            endcase
        end
    end
endmodule

`default_nettype wire
