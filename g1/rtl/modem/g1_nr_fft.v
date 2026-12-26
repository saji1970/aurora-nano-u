// 256-point FFT with a carrier-offset rotator in front, for NR OFDM symbols.
//
//   start: copies 256 samples from the capture buffer (from start_addr), rotates each by
//   the NCO phase, then runs 8 radix-2 stages in place. Every stage divides by 2, so
//   nothing can overflow; output = 8/256 x sum(x[n] exp(-j 2 pi k n / 256)).
//
// One complex multiplier serves both the rotator and the butterflies.
// About 256 x 3 + 1024 x 3 = 3,840 clocks per symbol.
`default_nettype none

module g1_nr_fft (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,
    input  wire [10:0] start_addr,
    input  wire [31:0] nco_phase,      // phase at the first sample, 2^32 = one turn
    input  wire [31:0] nco_inc,        // phase step per sample
    output reg         busy,
    output reg         done,           // one-clock pulse
    // capture buffer read port (data one clock after the address)
    output wire [10:0] cap_addr,
    input  wire [23:0] cap_data,       // {q[11:0], i[11:0]}
    // result read port while idle (data one clock after the address)
    input  wire [7:0]  rd_addr,
    output wire [31:0] rd_data         // {q[15:0], i[15:0]}
);
    // ------------------------------------------------ work memory, true dual port
    reg  [31:0] mem [0:255];
    reg  [7:0]  pa_addr, pb_addr;
    reg         pa_we, pb_we;
    reg  [31:0] pa_wd, pb_wd, pa_rd, pb_rd;
    always @(posedge clk) begin
        if (pa_we) mem[pa_addr] <= pa_wd;
        pa_rd <= mem[pa_addr];
    end
    always @(posedge clk) begin
        if (pb_we) mem[pb_addr] <= pb_wd;
        pb_rd <= mem[pb_addr];
    end
    assign rd_data = pa_rd;

    // ------------------------------------------------ sine table: quarter wave, 1024 steps per turn
    reg [15:0] qsin [0:256];
    initial begin : tables
        `include "g1_nr_sine.vh"
    end
    reg  [9:0] ang;                    // turn / 1024
    function signed [16:0] sine;
        input [9:0] a;
        reg [8:0] ix;
        reg [15:0] m;
        begin
            ix = a[8] ? (9'd256 - {1'b0, a[7:0]}) : {1'b0, a[7:0]};
            m  = qsin[ix];
            sine = a[9] ? -$signed({1'b0, m}) : $signed({1'b0, m});
        end
    endfunction
    wire signed [16:0] s_w = sine(ang);
    wire signed [16:0] c_w = sine(ang + 10'd256);

    // ------------------------------------------------ complex multiplier: (x) * (c + j s), Q15
    reg  signed [15:0] mx_i, mx_q;
    reg  signed [16:0] mc, ms;
    wire signed [33:0] p_i = mx_i * mc - mx_q * ms + 34'sd16384;
    wire signed [33:0] p_q = mx_i * ms + mx_q * mc + 34'sd16384;
    wire signed [16:0] y_i = p_i[31:15];
    wire signed [16:0] y_q = p_q[31:15];

    // ------------------------------------------------ control
    localparam IDLE = 3'd0, L0 = 3'd1, L1 = 3'd2, L2 = 3'd3, B0 = 3'd4, B1 = 3'd5, B3 = 3'd7;
    reg [2:0]  st;
    reg [8:0]  cnt;                    // sample or butterfly index
    reg [2:0]  stage;
    reg [31:0] ph;
    reg [10:0] base;
    assign cap_addr = base + {2'b00, cnt};

    function [7:0] rev;                // bit reversal
        input [7:0] a;
        rev = {a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7]};
    endfunction

    // butterfly addresses: insert a 0 (top) or 1 (bottom) at bit position `stage`
    wire [6:0] bf    = cnt[6:0];
    wire [7:0] low   = (8'd1 << stage) - 8'd1;
    wire [7:0] top   = (({1'b0, bf} & ~low) << 1) | ({1'b0, bf} & low);
    wire [7:0] bot   = top | (8'd1 << stage);
    wire [6:0] tw    = (bf & low[6:0]) << (3'd7 - stage);     // twiddle exponent, turn / 256

    reg signed [15:0] ui, uq;
    function signed [15:0] half;       // (a + b) / 2, rounded; cannot overflow
        input signed [16:0] a, b;
        reg signed [18:0] s;
        begin s = a + b + 19'sd1; half = s[16:1]; end
    endfunction

    always @(*) begin
        pa_we = 1'b0; pb_we = 1'b0;
        pa_addr = rd_addr; pb_addr = bot;
        pa_wd = 32'd0; pb_wd = 32'd0;
        ang = ph[31:22] + {9'd0, ph[21]};                     // rounded to 1/1024 turn
        case (st)
            L2: begin pa_we = 1'b1; pa_addr = rev(cnt[7:0]); pa_wd = {y_q[15:0], y_i[15:0]}; end
            B0, B1: begin pa_addr = top; ang = 10'd0 - {1'b0, tw, 2'b00}; end
            B3: begin
                pa_we = 1'b1; pb_we = 1'b1; pa_addr = top;
                pa_wd = {half({uq[15], uq},  y_q), half({ui[15], ui},  y_i)};
                pb_wd = {half({uq[15], uq}, -y_q), half({ui[15], ui}, -y_i)};
            end
            default: ;
        endcase
    end

    always @(posedge clk) begin
        done <= 1'b0;
        if (!rst_n) begin st <= IDLE; busy <= 1'b0; cnt <= 9'd0; stage <= 3'd0; ph <= 32'd0; base <= 11'd0; end
        else case (st)
            IDLE: if (start) begin
                st <= L0; busy <= 1'b1; cnt <= 9'd0; ph <= nco_phase; base <= start_addr;
            end
            L0: st <= L1;                                      // capture buffer is reading
            L1: begin                                          // load the rotator, input x 8
                mx_i <= {cap_data[11], cap_data[11:0], 3'b000};
                mx_q <= {cap_data[23], cap_data[23:12], 3'b000};
                mc <= c_w; ms <= s_w;
                st <= L2;
            end
            L2: begin                                          // store at the bit-reversed address
                ph <= ph + nco_inc;
                if (cnt == 9'd255) begin cnt <= 9'd0; stage <= 3'd0; st <= B0; end
                else               begin cnt <= cnt + 9'd1; st <= L0; end
            end
            B0: st <= B1;                                      // memory is reading
            B1: begin                                          // u kept, v goes to the multiplier
                ui <= pa_rd[15:0]; uq <= pa_rd[31:16];
                mx_i <= pb_rd[15:0]; mx_q <= pb_rd[31:16];
                mc <= c_w; ms <= s_w;
                st <= B3;
            end
            B3: begin
                st <= B0;
                if (cnt == 9'd127) begin
                    cnt <= 9'd0;
                    if (stage == 3'd7) begin st <= IDLE; busy <= 1'b0; done <= 1'b1; end
                    else stage <= stage + 3'd1;
                end else cnt <= cnt + 9'd1;
            end
            default: st <= IDLE;
        endcase
    end
endmodule

`default_nettype wire
