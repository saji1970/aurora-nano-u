// SHA-256 of a stream of 64-bit words (first byte in the lowest bits). Same rounds
// as g1/rev1/rtl/g1r1_secure.sv, but the words are handed over instead of fetched.
// A block of 8 words takes 66 clocks after its last word. `finish` adds the padding.
`default_nettype none
module g1n_sha256 (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         start,                // forget everything, begin a new message
    input  wire         valid,
    output wire         ready,
    input  wire  [63:0] data,
    input  wire         finish,               // the message is complete (only while ready)
    output logic        done,                 // `hash` is the result
    output wire [255:0] hash                  // first word in the lowest bits, each as a number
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
    typedef enum logic [1:0] {TAKE, ROUND, ADD} state_t;
    state_t            st;
    logic [0:7][31:0]  h, v;
    logic [0:15][31:0] w;
    logic [31:0]       kw;
    logic [5:0]        t;
    logic [3:0]        n;                     // words of this block
    logic [31:0]       words;                 // words of the message
    logic [1:0]        pad;                   // 1 the 0x80 word is next, 2 zeros and the length
    logic              carry;                 // 0x80 was the last word of its block: one more block
    assign ready = st == TAKE && pad == 2'd0 && !done;
    wire [63:0] bits = {26'd0, words, 6'd0};
    wire        go   = st == TAKE && (pad != 2'd0 || (valid && ready));
    wire [63:0] in   = pad == 2'd0 ? data : pad == 2'd1 ? 64'h80 : n == 4'd7 ?
                       {bits[7:0], bits[15:8], bits[23:16], bits[31:24], bits[39:32], bits[47:40], bits[55:48], bits[63:56]} : 64'd0;
    wire [31:0] lo = {in[7:0], in[15:8], in[23:16], in[31:24]}, hi = {in[39:32], in[47:40], in[55:48], in[63:56]};
    wire [31:0] w_new = w[0] + (ror(w[1], 7) ^ ror(w[1], 18) ^ (w[1] >> 3)) + w[9] + (ror(w[14], 17) ^ ror(w[14], 19) ^ (w[14] >> 10));
    wire [31:0] t1 = v[7] + (ror(v[4], 6) ^ ror(v[4], 11) ^ ror(v[4], 25)) + ((v[4] & v[5]) ^ (~v[4] & v[6])) + kw;
    wire [31:0] t2 = (ror(v[0], 2) ^ ror(v[0], 13) ^ ror(v[0], 22)) + ((v[0] & v[1]) ^ (v[0] & v[2]) ^ (v[1] & v[2]));
    for (genvar i = 0; i < 8; i++) assign hash[32*i +: 32] = h[i];
    always_ff @(posedge clk) begin
        if (!rst_n || start) begin
            st <= TAKE; h <= H0; n <= '0; words <= '0; pad <= '0; done <= 1'b0; t <= '0;
        end else begin
            case (st)
            TAKE: begin
                if (go) begin
                    w <= {w[2:15], lo, hi}; n <= n + 4'd1;
                    if (pad == 2'd0) words <= words + 32'd1;
                    if (pad == 2'd1) pad <= 2'd2;
                    if (n == 4'd7) begin st <= ROUND; v <= h; t <= '0; kw <= K[0] + w[2]; n <= '0; end
                end
                if (ready && finish) pad <= 2'd1;
            end
            ROUND: begin
                v  <= {t1 + t2, v[0:2], v[3] + t1, v[4:6]};
                w  <= {w[1:15], w_new};
                kw <= K[t + 6'd1] + w[1];
                t  <= t + 6'd1;
                if (t == 6'd63) st <= ADD;
            end
            default: begin
                for (int i = 0; i < 8; i++) h[i] <= h[i] + v[i];
                // the length is in the block just finished, unless the 0x80 took its last word
                if (pad == 2'd2 && !carry) begin done <= 1'b1; pad <= 2'd0; end
                st <= TAKE;
            end
            endcase
        end
    end
    always_ff @(posedge clk)
        if (!rst_n || start) carry <= 1'b0;
        else if (go && pad == 2'd1) carry <= n == 4'd7;
        else if (go && pad == 2'd2) carry <= 1'b0;
endmodule
`default_nettype wire
