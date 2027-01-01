// For simulation: a camera that shows the pictures of a file (+eye_pictures=FILE, hex, one RGB565 pixel per line,
// 320 x 240 each) one after the other and then keeps showing the last one.
`default_nettype none
module eye_camera #(parameter int CPP = 24, parameter int BLANK = 4800000, parameter int MAX = 4) (
    input wire clk, input wire rst_n, input wire on, output logic sof, output logic valid, output logic [15:0] pixel
);
    logic [15:0] pics [0:MAX * 76800 - 1];
    string name; int n = 1;
    initial begin
        if (!$value$plusargs("eye_pictures=%s", name)) name = "/work/eye/pictures.hex";
        void'($value$plusargs("eye_count=%d", n)); $readmemh(name, pics);
    end
    logic [31:0] t; int p, k;
    always_ff @(posedge clk) begin
        sof <= 1'b0; valid <= 1'b0; pixel <= '0;
        if (!rst_n || !on) begin t <= '0; p <= 0; k <= 0; end
        else begin
            t <= t + 1;
            if (t == 0) begin sof <= 1'b1; p <= 0; end
            else if (t >= 16 && p < 76800 && (t - 16) % CPP == 0) begin valid <= 1'b1; pixel <= pics[k * 76800 + p]; p <= p + 1; end
            if (t == 16 + 76800 * CPP + BLANK - 1) begin t <= '0; if (k + 1 < n) k <= k + 1; end
        end
    end
endmodule
// the eye with this camera; the camera starts with the first command to see
module g1n_eye_sim (
    input wire clk, input wire rst_n, input wire req, input wire [31:0] addr, input wire we, input wire [31:0] wdata, output wire ack, output wire [31:0] rdata,
    output wire irq, output wire lamp, output wire p_req, output wire [31:0] p_addr, output wire [63:0] p_wdata, input wire p_gnt
);
    logic on; always_ff @(posedge clk) if (!rst_n) on <= 1'b0; else if (req && we && addr[11:0] == 12'd0 && wdata[0]) on <= 1'b1;
    wire sof, valid; wire [15:0] pixel;
    eye_camera u_cam (.clk, .rst_n, .on, .sof, .valid, .pixel);
    g1n_eye u_eye (.clk, .rst_n, .req, .addr, .we, .wdata, .ack, .rdata, .irq, .lamp, .allow_key(1'b0), .cam_sof(sof), .cam_valid(valid), .cam_pixel(pixel),
        .p_req, .p_addr, .p_wdata, .p_gnt);
endmodule
`default_nettype wire
