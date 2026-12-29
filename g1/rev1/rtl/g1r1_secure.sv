// Aurora G1 rev 1: what the boot ROM needs to check that the software is ours.
//
//   * SHA-256 of a piece of RAM, read directly from memory: 64 bytes in about 85 clocks.
//     The whole system (9 MB) takes a quarter of a second; the CPU would need several.
//   * The lock of the debug port. It is closed at power-on. The boot ROM opens it only
//     for software whose signed header asks for it, closes it for all other software, and then
//     fixes the setting: no later program can change it before the next reset.
//
//   0x00 CTRL    write bit0: start from the beginning; bit1: go on with the hash so far.
//                read bit0: busy
//   0x04 ADDR    physical address, 8-byte aligned
//   0x08 BLOCKS  number of 64-byte blocks. The padding of the last one is up to the program.
//   0x0C DEBUG   bit0 debug port open, bit1 fixed until the next reset
//   0x20..0x3C   the hash, first word first
`default_nettype none

module g1r1_secure #(
    parameter bit SAMPLE = 0                  // 1: debug port always open, for trial chips only. Software must be signed all the same
) (
    input  wire         clk,
    input  wire         rst_n,                // every restart
    input  wire         por_n,                // power-on and the pin only
    input  wire         req,
    input  wire  [31:0] addr,
    input  wire         we,
    input  wire  [31:0] wdata,
    output logic        ack,
    output logic [31:0] rdata,
    // memory port, read only
    output wire         m_req,
    output wire  [31:0] m_addr,
    input  wire         m_gnt,
    input  wire         m_rvalid,
    input  wire  [63:0] m_rdata,
    output wire         debug_open
);
    function automatic logic [31:0] ror(input logic [31:0] x, input int n); return (x >> n) | (x << (32 - n)); endfunction
    localparam logic [0:63][31:0] K = {
        32'h428a2f98, 32'h71374491, 32'hb5c0fbcf, 32'he9b5dba5, 32'h3956c25b, 32'h59f111f1, 32'h923f82a4, 32'hab1c5ed5,
        32'hd807aa98, 32'h12835b01, 32'h243185be, 32'h550c7dc3, 32'h72be5d74, 32'h80deb1fe, 32'h9bdc06a7, 32'hc19bf174,
        32'he49b69c1, 32'hefbe4786, 32'h0fc19dc6, 32'h240ca1cc, 32'h2de92c6f, 32'h4a7484aa, 32'h5cb0a9dc, 32'h76f988da,
        32'h983e5152, 32'ha831c66d, 32'hb00327c8, 32'hbf597fc7, 32'hc6e00bf3, 32'hd5a79147, 32'h06ca6351, 32'h14292967,
        32'h27b70a85, 32'h2e1b2138, 32'h4d2c6dfc, 32'h53380d13, 32'h650a7354, 32'h766a0abb, 32'h81c2c92e, 32'h92722c85,
        32'ha2bfe8a1, 32'ha81a664b, 32'hc24b8b70, 32'hc76c51a3, 32'hd192e819, 32'hd6990624, 32'hf40e3585, 32'h106aa070,
        32'h19a4c116, 32'h1e376c08, 32'h2748774c, 32'h34b0bcb5, 32'h391c0cb3, 32'h4ed8aa4a, 32'h5b9cca4f, 32'h682e6ff3,
        32'h748f82ee, 32'h78a5636f, 32'h84c87814, 32'h8cc70208, 32'h90befffa, 32'ha4506ceb, 32'hbef9a3f7, 32'hc67178f2};
    localparam logic [0:7][31:0] H0 = {32'h6a09e667, 32'hbb67ae85, 32'h3c6ef372, 32'ha54ff53a, 32'h510e527f, 32'h9b05688c, 32'h1f83d9ab, 32'h5be0cd19};

    typedef enum logic [1:0] {IDLE, LOAD, ROUND, ADD} state_t;
    state_t            st;
    logic [0:7][31:0]  h, v;                  // the hash, and a..h of the block under way
    logic [0:15][31:0] w;                     // the next 16 words of the message
    logic [31:0]       kw;                    // constant + word of this round
    logic [6:0]        t;
    logic [28:0]       at;
    logic [25:0]       blocks;
    logic [3:0]        asked, got;
    logic              fixed;

    assign m_req  = (st == LOAD) && !asked[3];
    assign m_addr = {at, 3'd0};

    wire [31:0] w_new = w[0] + (ror(w[1], 7) ^ ror(w[1], 18) ^ (w[1] >> 3)) + w[9] + (ror(w[14], 17) ^ ror(w[14], 19) ^ (w[14] >> 10));
    wire [31:0] t1 = v[7] + (ror(v[4], 6) ^ ror(v[4], 11) ^ ror(v[4], 25)) + ((v[4] & v[5]) ^ (~v[4] & v[6])) + kw;
    wire [31:0] t2 = (ror(v[0], 2) ^ ror(v[0], 13) ^ ror(v[0], 22)) + ((v[0] & v[1]) ^ (v[0] & v[2]) ^ (v[1] & v[2]));
    // memory holds the message's bytes in order; SHA-256 takes the first byte as the highest
    wire [31:0] lo = {m_rdata[7:0], m_rdata[15:8], m_rdata[23:16], m_rdata[31:24]};
    wire [31:0] hi = {m_rdata[39:32], m_rdata[47:40], m_rdata[55:48], m_rdata[63:56]};

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            st <= IDLE; h <= H0; at <= '0; blocks <= '0; asked <= '0; got <= '0; t <= '0; fixed <= 1'b0; ack <= 1'b0; rdata <= '0;
        end else begin
            case (st)
            IDLE: if (blocks != '0 && t[6]) begin st <= LOAD; asked <= '0; got <= '0; end
            LOAD: begin
                if (m_req && m_gnt) begin asked <= asked + 4'd1; at <= at + 29'd1; end
                if (m_rvalid) begin
                    w <= {w[2:15], lo, hi}; got <= got + 4'd1;
                    if (got == 4'd7) begin st <= ROUND; v <= h; t <= '0; kw <= K[0] + w[2]; end
                end
            end
            ROUND: begin
                v  <= {t1 + t2, v[0:2], v[3] + t1, v[4:6]};
                w  <= {w[1:15], w_new};
                kw <= K[6'(t + 7'd1)] + w[1];
                t  <= t + 7'd1;
                if (t == 7'd63) st <= ADD;
            end
            ADD: begin
                for (int i = 0; i < 8; i++) h[i] <= h[i] + v[i];
                blocks <= blocks - 26'd1;
                st <= (blocks == 26'd1) ? IDLE : LOAD; asked <= '0; got <= '0;
                t  <= '0;
            end
            endcase

            ack <= req && !ack;
            if (req && !ack) begin
                rdata <= addr[5] ? h[addr[4:2]] : (addr[3:2] == 2'd0) ? {31'd0, st != IDLE || t[6]} :
                         (addr[3:2] == 2'd3) ? {30'd0, fixed, debug_open} : 32'd0;
                if (we && st == IDLE && !t[6] && !addr[5]) case (addr[3:2])
                    2'd0: if (|wdata[1:0]) begin
                              if (wdata[0]) h <= H0;
                              if (blocks != '0) t <= 7'd64;               // t[6] in IDLE: about to start
                          end
                    2'd1: at <= wdata[31:3];
                    2'd2: blocks <= wdata[25:0];
                    default: ;
                endcase
                if (we && addr[5:2] == 4'd3) fixed <= fixed | wdata[1];
            end
        end
    end
    // The setting itself outlives a restart by the debugger, so that "stop at the first
    // instruction" works. The boot ROM sets it anew before it starts a program.
    logic opened;
    assign debug_open = opened || SAMPLE;
    always_ff @(posedge clk)
        if (!por_n) opened <= 1'b0;
        else if (rst_n && req && !ack && we && addr[5:2] == 4'd3 && !fixed) opened <= wdata[0];
endmodule

`default_nettype wire
