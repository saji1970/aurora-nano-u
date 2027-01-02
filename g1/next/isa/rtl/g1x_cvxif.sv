// The glasses instructions behind CVA6's port for added instructions (CV-X-IF). CVA6 offers an
// instruction only when it is certain to run and its registers are ready, so nothing has to be undone.
// Anything that is not ours is refused, and CVA6 raises an illegal instruction.
module g1x_cvxif #(
    parameter type req_t  = logic,
    parameter type resp_t = logic,
    parameter type id_t   = logic [2:0]
) (
    input  logic  clk,
    input  logic  rst_n,
    input  req_t  req_i,
    output resp_t resp_o
);
    wire [31:0] instr = req_i.issue_req.instr;
    wire ours  = instr[6:0] == 7'b0001011 && instr[14:12] == 3'b111 && instr[31:25] < 7'd3;
    wire regs  = &req_i.register.rs_valid;
    wire fire  = req_i.issue_valid && ours && regs;
    logic [63:0] y; logic v;
    id_t [1:0] id; logic [1:0][4:0] rd;

    g1x_ops u_ops (.clk, .rst_n, .valid_i(fire), .op_i(instr[26:25]), .a_i(req_i.register.rs[0]), .b_i(req_i.register.rs[1]),
                   .valid_o(v), .y_o(y));
    always_ff @(posedge clk) begin id <= {id[0], id_t'(req_i.issue_req.id)}; rd <= {rd[0], instr[11:7]}; end

    always_comb begin
        resp_o = '0;
        resp_o.compressed_ready         = 1'b1;
        resp_o.issue_ready              = !ours || regs;
        resp_o.register_ready           = !ours || regs;
        resp_o.issue_resp.accept        = ours;
        resp_o.issue_resp.writeback     = ours;
        resp_o.issue_resp.register_read = ours ? '1 : '0;
        resp_o.result_valid             = v;
        resp_o.result.id                = id[1];
        resp_o.result.rd                = rd[1];
        resp_o.result.data              = y;
        resp_o.result.we                = '1;
    end
endmodule
