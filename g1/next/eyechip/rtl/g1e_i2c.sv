// Sets up the camera, once, from the list that was loaded and checked with the detector. The processor has
// no way to the camera's settings. Otherwise software could turn the exposure down for the pictures the detector
// sees, or mirror the picture between looking and recording, and people would be in the photo uncovered.
// The list lies at the end of what was loaded, last entry first, and ends at a word with bit 63 clear:
//   bit 63, bit 62 = wait [15:0] x 1024 clocks, else [30:24] device, [23:8] register, [7:0] value.
// A camera that does not answer leaves `fail` set, and the chip never sees or records.
`default_nettype none
module g1e_i2c #(parameter int QUARTER = 30) (                       // 400 kHz at 48 MHz
    input  wire         clk, input wire rst_n,
    input  wire         start, input wire [16:0] top,                  // one behind the last loaded word
    output logic        rd, output logic [16:0] addr, input wire [63:0] data,
    output logic        done, output logic fail,
    output logic        scl_low, output logic sda_low, input wire sda
);
    typedef enum logic [2:0] {IDLE, READ, GOT, SEND, WAIT} state_t;
    state_t      st;
    logic [7:0]  q;      logic [1:0] ph;     logic [5:0] n;            // quarter of a bit, its phase, the bit
    logic [31:0] w;      logic [25:0] t;     logic [1:0] sda_s;
    wire tick = int'(q) == QUARTER - 1;
    // bits: 0 start, 1..36 four bytes with an answer bit each, 37 stop
    wire [5:0] k = n - 6'd1;
    wire [1:0] by = k < 6'd9 ? 2'd0 : k < 6'd18 ? 2'd1 : k < 6'd27 ? 2'd2 : 2'd3;
    wire [3:0] bi = 4'(k - 6'd9 * 6'(by));
    always_ff @(posedge clk) begin
        sda_s <= {sda_s[0], sda}; rd <= 1'b0;
        if (!rst_n) begin st <= IDLE; {done, fail, scl_low, sda_low, addr, q, ph, n, w, t} <= '0; end
        else case (st)
            IDLE: if (start && !done && !fail) begin addr <= top - 17'd1; rd <= 1'b1; st <= READ; end
            READ: st <= GOT;                                          // the memory answers one clock after rd
            GOT: begin
                w <= {data[30:24], 1'b0, data[23:0]}; t <= {data[15:0], 10'd0}; q <= '0; ph <= '0; n <= '0;
                if (!data[63]) begin done <= 1'b1; st <= IDLE; end else st <= data[62] ? WAIT : SEND;
            end
            WAIT: if (t == '0) begin addr <= addr - 17'd1; rd <= 1'b1; st <= READ; end else t <= t - 1'b1;
            default: begin
                q <= tick ? '0 : q + 8'd1;
                if (tick) begin
                    ph <= ph + 2'd1;
                    if (n == 6'd0) case (ph) 2'd0: {scl_low, sda_low} <= 2'b00; 2'd1: sda_low <= 1'b1; 2'd2: ; default: scl_low <= 1'b1; endcase
                    else if (n == 6'd37) case (ph) 2'd0: sda_low <= 1'b1; 2'd1: scl_low <= 1'b0; 2'd2: sda_low <= 1'b0; default: ; endcase
                    else case (ph)
                        2'd0: sda_low <= bi == 4'd8 ? 1'b0 : !w[31 - (8 * 5'(by) + 5'(bi))];
                        2'd1: scl_low <= 1'b0;
                        2'd2: if (bi == 4'd8 && sda_s[1]) fail <= 1'b1;
                        default: scl_low <= 1'b1;
                    endcase
                    if (ph == 2'd3) begin
                        n <= n + 6'd1;
                        if (n == 6'd37) begin
                            if (fail) st <= IDLE; else begin addr <= addr - 17'd1; rd <= 1'b1; st <= READ; end
                        end
                    end
                end
            end
        endcase
    end
endmodule
`default_nettype wire
