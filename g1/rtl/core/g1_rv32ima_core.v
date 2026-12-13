// Aurora G1 "R1" system core: RV32IMA, machine + user mode, written from
// scratch for the Aurora G1 SoC.
//
// What it is
//   A small multi-cycle RISC-V hart. It runs Linux (no-MMU, M-mode kernel)
//   and bare-metal firmware. In the G1 it is the always-on system / boot
//   core; the application cluster (RV64 cores with an MMU) sits next to it.
//
// ISA
//   RV32I, M (iterative divider, single-cycle multiplier), A (LR/SC + AMOs),
//   Zicsr, Zifencei (FENCE.I is a no-op, there are no caches in this core),
//   M and U privilege, direct-mode mtvec, no PMP (all of memory is open to
//   U mode; documented in the spec), no compressed instructions.
//   Misaligned loads/stores trap (cause 4/6); Linux emulates them.
//
// Bus ("G1 local bus", one outstanding request)
//   bus_req is held with stable address/data until bus_ack (one cycle).
//   bus_addr is the byte address of the access (low bits match bus_be).
//   Slaves answer one or more cycles after the request (registered ack).
//   bus_err with bus_ack signals an access fault.
`default_nettype none

module g1_rv32ima_core #(
    parameter [31:0] RESET_PC = 32'h0000_1000,
    parameter [31:0] HART_ID  = 32'd0
) (
    input  wire        clk,
    input  wire        rst_n,

    output reg         bus_req,
    output reg  [31:0] bus_addr,
    output reg         bus_we,
    output reg  [3:0]  bus_be,
    output reg  [31:0] bus_wdata,
    input  wire        bus_ack,
    input  wire [31:0] bus_rdata,
    input  wire        bus_err,

    input  wire        irq_timer,   // MTIP from the CLINT
    input  wire        irq_soft,    // MSIP from the CLINT
    input  wire        irq_ext,     // MEIP from the interrupt controller
    input  wire [63:0] mtime,       // for the time/timeh CSRs

    output reg         dbg_retire,
    output reg  [31:0] dbg_pc,
    output wire        dbg_priv_m
);
    // ---------------------------------------------------------------- state
    localparam S_FETCH = 3'd0, S_EXEC = 3'd1, S_MEM = 3'd2, S_AMOW = 3'd3,
               S_DIV   = 3'd4, S_WFI  = 3'd5;
    reg [2:0]  st;
    reg [31:0] pc, ir;
    reg [31:0] rf [0:31];
    reg        priv_m;              // 1 = machine mode, 0 = user mode
    assign dbg_priv_m = priv_m;

    // CSRs
    reg        mstatus_mie, mstatus_mpie;
    reg [1:0]  mstatus_mpp;
    reg [31:0] mtvec, mscratch, mepc, mcause, mtval, mcounteren;
    reg [11:0] mie_r;               // bits 3, 7, 11 used
    reg [63:0] mcycle, minstret;

    // memory op context
    reg [31:0] maddr, mwdata, amo_old;
    reg [3:0]  mbe;
    reg        mwe;
    reg        resv_valid;
    reg [31:0] resv_addr;

    // divider
    reg [5:0]  div_cnt;
    reg [32:0] div_rem;
    reg [31:0] div_quo, div_dvs;
    reg        div_neg_q, div_neg_r, div_is_rem;

    // ---------------------------------------------------------------- decode
    wire [6:0]  opc    = ir[6:0];
    wire [4:0]  rd     = ir[11:7];
    wire [2:0]  f3     = ir[14:12];
    wire [4:0]  rs1    = ir[19:15];
    wire [4:0]  rs2    = ir[24:20];
    wire [6:0]  f7     = ir[31:25];
    wire [31:0] rs1v   = (rs1 == 5'd0) ? 32'd0 : rf[rs1];
    wire [31:0] rs2v   = (rs2 == 5'd0) ? 32'd0 : rf[rs2];

    wire [31:0] imm_i  = {{20{ir[31]}}, ir[31:20]};
    wire [31:0] imm_s  = {{20{ir[31]}}, ir[31:25], ir[11:7]};
    wire [31:0] imm_b  = {{19{ir[31]}}, ir[31], ir[7], ir[30:25], ir[11:8], 1'b0};
    wire [31:0] imm_u  = {ir[31:12], 12'd0};
    wire [31:0] imm_j  = {{11{ir[31]}}, ir[31], ir[19:12], ir[20], ir[30:21], 1'b0};

    wire [31:0] pc4    = pc + 32'd4;

    // ---------------------------------------------------------------- ALU
    wire        is_op    = (opc == 7'b0110011);
    wire [31:0] alu_b    = is_op ? rs2v : imm_i;
    wire        sub_sra  = ir[30];
    wire [31:0] sra_y    = $signed(rs1v) >>> alu_b[4:0];
    reg  [31:0] alu_y;
    reg         alu_ok;
    always @(*) begin
        alu_ok = 1'b1;
        case (f3)
            3'd0: alu_y = (is_op && sub_sra) ? (rs1v - alu_b) : (rs1v + alu_b);
            3'd1: alu_y = rs1v << alu_b[4:0];
            3'd2: alu_y = {31'd0, $signed(rs1v) < $signed(alu_b)};
            3'd3: alu_y = {31'd0, rs1v < alu_b};
            3'd4: alu_y = rs1v ^ alu_b;
            3'd5: alu_y = sub_sra ? sra_y : (rs1v >> alu_b[4:0]);
            3'd6: alu_y = rs1v | alu_b;
            default: alu_y = rs1v & alu_b;
        endcase
        // legal funct7 values
        if (is_op) begin
            if (!(f7 == 7'b0000000 || (f7 == 7'b0100000 && (f3 == 3'd0 || f3 == 3'd5))))
                alu_ok = 1'b0;
        end else begin
            if (f3 == 3'd1 && f7 != 7'b0000000) alu_ok = 1'b0;
            if (f3 == 3'd5 && !(f7 == 7'b0000000 || f7 == 7'b0100000)) alu_ok = 1'b0;
        end
    end

    // ---------------------------------------------------------------- multiply
    wire        mul_a_s = (f3 == 3'd1) || (f3 == 3'd2);   // MULH, MULHSU
    wire        mul_b_s = (f3 == 3'd1);                   // MULH
    wire signed [32:0] mul_a = {mul_a_s & rs1v[31], rs1v};
    wire signed [32:0] mul_b = {mul_b_s & rs2v[31], rs2v};
    wire signed [65:0] mul_p = mul_a * mul_b;
    wire [31:0] mul_y = (f3 == 3'd0) ? mul_p[31:0] : mul_p[63:32];

    // ---------------------------------------------------------------- branches
    reg br_take;
    always @(*) begin
        case (f3)
            3'd0: br_take = (rs1v == rs2v);
            3'd1: br_take = (rs1v != rs2v);
            3'd4: br_take = ($signed(rs1v) <  $signed(rs2v));
            3'd5: br_take = ($signed(rs1v) >= $signed(rs2v));
            3'd6: br_take = (rs1v <  rs2v);
            default: br_take = (rs1v >= rs2v);
        endcase
    end

    // ---------------------------------------------------------------- CSRs
    wire [11:0] csr_no  = ir[31:20];
    wire [31:0] mip_v   = {20'd0, irq_ext, 3'd0, irq_timer, 3'd0, irq_soft, 3'd0};
    wire [31:0] mstatus_v = {19'd0, mstatus_mpp, 3'd0, mstatus_mpie, 3'd0, mstatus_mie, 3'd0};
    reg  [31:0] csr_rv;
    always @(*) begin
        case (csr_no)
            12'h300: csr_rv = mstatus_v;
            12'h301: csr_rv = 32'h4010_1101;          // MXL=32, A I M U
            12'h304: csr_rv = {20'd0, mie_r};
            12'h305: csr_rv = mtvec;
            12'h306: csr_rv = mcounteren;
            12'h340: csr_rv = mscratch;
            12'h341: csr_rv = mepc;
            12'h342: csr_rv = mcause;
            12'h343: csr_rv = mtval;
            12'h344: csr_rv = mip_v;
            12'hB00, 12'hC00: csr_rv = mcycle[31:0];
            12'hB80, 12'hC80: csr_rv = mcycle[63:32];
            12'hB02, 12'hC02: csr_rv = minstret[31:0];
            12'hB82, 12'hC82: csr_rv = minstret[63:32];
            12'hC01: csr_rv = mtime[31:0];
            12'hC81: csr_rv = mtime[63:32];
            12'hF11: csr_rv = 32'd0;                  // mvendorid: none yet
            12'hF12: csr_rv = 32'd0;                  // marchid
            12'hF13: csr_rv = 32'h4731_0001;          // mimpid: "G1", rev 1
            12'hF14: csr_rv = HART_ID;
            default: csr_rv = 32'd0;                  // PMP, envcfg, counters: read as zero
        endcase
    end
    wire [31:0] csr_src = f3[2] ? {27'd0, rs1} : rs1v;
    reg  [31:0] csr_wv;
    always @(*) begin
        case (f3[1:0])
            2'd1:    csr_wv = csr_src;
            2'd2:    csr_wv = csr_rv | csr_src;
            default: csr_wv = csr_rv & ~csr_src;
        endcase
    end
    wire csr_do_write = (f3[1:0] == 2'd1) || (rs1 != 5'd0);

    // ---------------------------------------------------------------- interrupts
    wire [11:0] irq_pend   = mip_v[11:0] & mie_r;
    wire        irq_enable = !priv_m || mstatus_mie;
    wire        irq_take   = irq_enable && (irq_pend != 12'd0);
    wire [31:0] irq_cause  = irq_pend[11] ? 32'h8000_000B :
                             irq_pend[3]  ? 32'h8000_0003 : 32'h8000_0007;

    // ---------------------------------------------------------------- bus drive
    always @(*) begin
        bus_req   = 1'b0;
        bus_addr  = pc;
        bus_we    = 1'b0;
        bus_be    = 4'hF;
        bus_wdata = mwdata;
        case (st)
            S_FETCH: bus_req = !irq_take;
            S_MEM:  begin bus_req = 1'b1; bus_addr = maddr; bus_we = mwe; bus_be = mbe; end
            S_AMOW: begin bus_req = 1'b1; bus_addr = maddr; bus_we = 1'b1; bus_be = 4'hF; end
            default: ;
        endcase
    end

    // ---------------------------------------------------------------- load data
    wire [31:0] ld_sh = bus_rdata >> {maddr[1:0], 3'b000};
    reg  [31:0] ld_v;
    always @(*) begin
        case (f3)
            3'd0: ld_v = {{24{ld_sh[7]}},  ld_sh[7:0]};
            3'd1: ld_v = {{16{ld_sh[15]}}, ld_sh[15:0]};
            3'd4: ld_v = {24'd0, ld_sh[7:0]};
            3'd5: ld_v = {16'd0, ld_sh[15:0]};
            default: ld_v = ld_sh;
        endcase
    end

    // AMO arithmetic
    wire [4:0]  amo_f5 = ir[31:27];
    reg  [31:0] amo_new;
    always @(*) begin
        case (amo_f5)
            5'b00001: amo_new = rs2v;                                                   // SWAP
            5'b00000: amo_new = bus_rdata + rs2v;                                       // ADD
            5'b00100: amo_new = bus_rdata ^ rs2v;                                       // XOR
            5'b01100: amo_new = bus_rdata & rs2v;                                       // AND
            5'b01000: amo_new = bus_rdata | rs2v;                                       // OR
            5'b10000: amo_new = ($signed(rs2v) < $signed(bus_rdata)) ? rs2v : bus_rdata; // MIN
            5'b10100: amo_new = ($signed(rs2v) > $signed(bus_rdata)) ? rs2v : bus_rdata; // MAX
            5'b11000: amo_new = (rs2v < bus_rdata) ? rs2v : bus_rdata;                  // MINU
            default:  amo_new = (rs2v > bus_rdata) ? rs2v : bus_rdata;                  // MAXU
        endcase
    end
    wire amo_f5_ok = (amo_f5 == 5'b00001) || (amo_f5 == 5'b00000) || (amo_f5 == 5'b00100) ||
                     (amo_f5 == 5'b01100) || (amo_f5 == 5'b01000) || (amo_f5 == 5'b10000) ||
                     (amo_f5 == 5'b10100) || (amo_f5 == 5'b11000) || (amo_f5 == 5'b11100) ||
                     (amo_f5 == 5'b00010) || (amo_f5 == 5'b00011);

    // ---------------------------------------------------------------- main sequencer
    // Temporaries used with blocking assignments inside the clocked block.
    reg        t_trap;
    reg [31:0] t_cause, t_tval, t_epc;
    reg        t_wb;
    reg [31:0] t_wv, t_npc;
    reg [31:0] t_addr;
    reg        t_retire;
    integer    k;

    always @(posedge clk) begin
        if (!rst_n) begin
            st <= S_FETCH; pc <= RESET_PC; ir <= 32'h0000_0013;
            priv_m <= 1'b1;
            mstatus_mie <= 1'b0; mstatus_mpie <= 1'b0; mstatus_mpp <= 2'b11;
            mtvec <= 32'd0; mscratch <= 32'd0; mepc <= 32'd0; mcause <= 32'd0; mtval <= 32'd0;
            mcounteren <= 32'd0; mie_r <= 12'd0; mcycle <= 64'd0; minstret <= 64'd0;
            maddr <= 32'd0; mwdata <= 32'd0; mbe <= 4'h0; mwe <= 1'b0; amo_old <= 32'd0;
            resv_valid <= 1'b0; resv_addr <= 32'd0;
            div_cnt <= 6'd0; div_rem <= 33'd0; div_quo <= 32'd0; div_dvs <= 32'd0;
            div_neg_q <= 1'b0; div_neg_r <= 1'b0; div_is_rem <= 1'b0;
            dbg_retire <= 1'b0; dbg_pc <= 32'd0;
            for (k = 0; k < 32; k = k + 1) rf[k] <= 32'd0;
        end else begin
            mcycle     <= mcycle + 64'd1;
            dbg_retire <= 1'b0;
            t_trap = 1'b0; t_cause = 32'd0; t_tval = 32'd0; t_epc = pc;
            t_wb = 1'b0; t_wv = 32'd0; t_npc = pc4; t_retire = 1'b0; t_addr = 32'd0;

            case (st)
            // ------------------------------------------------------------ fetch
            S_FETCH: begin
                if (irq_take) begin
                    t_trap = 1'b1; t_cause = irq_cause; t_tval = 32'd0; t_epc = pc;
                end else if (bus_ack) begin
                    if (bus_err) begin
                        t_trap = 1'b1; t_cause = 32'd1; t_tval = pc;
                    end else begin
                        ir <= bus_rdata;
                        st <= S_EXEC;
                    end
                end
            end

            // ------------------------------------------------------------ execute
            S_EXEC: begin
                st <= S_FETCH;
                case (opc)
                7'b0110111: begin t_wb = 1'b1; t_wv = imm_u; t_retire = 1'b1; end            // LUI
                7'b0010111: begin t_wb = 1'b1; t_wv = pc + imm_u; t_retire = 1'b1; end       // AUIPC
                7'b1101111: begin                                                            // JAL
                    t_npc = pc + imm_j;
                    if (t_npc[1:0] != 2'b00) begin t_trap = 1'b1; t_cause = 32'd0; t_tval = t_npc; end
                    else begin t_wb = 1'b1; t_wv = pc4; t_retire = 1'b1; end
                end
                7'b1100111: begin                                                            // JALR
                    t_npc = (rs1v + imm_i) & 32'hFFFF_FFFE;
                    if (f3 != 3'd0) begin t_trap = 1'b1; t_cause = 32'd2; t_tval = ir; end
                    else if (t_npc[1:0] != 2'b00) begin t_trap = 1'b1; t_cause = 32'd0; t_tval = t_npc; end
                    else begin t_wb = 1'b1; t_wv = pc4; t_retire = 1'b1; end
                end
                7'b1100011: begin                                                            // branches
                    if (f3 == 3'd2 || f3 == 3'd3) begin t_trap = 1'b1; t_cause = 32'd2; t_tval = ir; end
                    else begin
                        if (br_take) t_npc = pc + imm_b;
                        if (t_npc[1:0] != 2'b00) begin t_trap = 1'b1; t_cause = 32'd0; t_tval = t_npc; end
                        else t_retire = 1'b1;
                    end
                end
                7'b0000011: begin                                                            // loads
                    t_addr = rs1v + imm_i;
                    if (f3 == 3'd3 || f3 == 3'd6 || f3 == 3'd7) begin t_trap = 1'b1; t_cause = 32'd2; t_tval = ir; end
                    else if ((f3[1:0] == 2'd1 && t_addr[0]) || (f3[1:0] == 2'd2 && t_addr[1:0] != 2'b00)) begin
                        t_trap = 1'b1; t_cause = 32'd4; t_tval = t_addr;
                    end else begin
                        maddr <= t_addr; mwe <= 1'b0; mbe <= 4'hF; st <= S_MEM;
                    end
                end
                7'b0100011: begin                                                            // stores
                    t_addr = rs1v + imm_s;
                    if (f3 > 3'd2) begin t_trap = 1'b1; t_cause = 32'd2; t_tval = ir; end
                    else if ((f3 == 3'd1 && t_addr[0]) || (f3 == 3'd2 && t_addr[1:0] != 2'b00)) begin
                        t_trap = 1'b1; t_cause = 32'd6; t_tval = t_addr;
                    end else begin
                        maddr  <= t_addr; mwe <= 1'b1;
                        mwdata <= rs2v << {t_addr[1:0], 3'b000};
                        mbe    <= (f3 == 3'd0 ? 4'b0001 : f3 == 3'd1 ? 4'b0011 : 4'b1111) << t_addr[1:0];
                        st     <= S_MEM;
                    end
                end
                7'b0010011, 7'b0110011: begin                                                // ALU / M
                    if (is_op && f7 == 7'b0000001) begin
                        if (f3[2]) begin
                            // DIV / DIVU / REM / REMU
                            div_is_rem <= f3[1];
                            if (rs2v == 32'd0) begin
                                t_wb = 1'b1; t_wv = f3[1] ? rs1v : 32'hFFFF_FFFF; t_retire = 1'b1;
                            end else begin
                                div_neg_q <= !f3[0] && (rs1v[31] ^ rs2v[31]);
                                div_neg_r <= !f3[0] && rs1v[31];
                                div_quo   <= (!f3[0] && rs1v[31]) ? -rs1v : rs1v;
                                div_dvs   <= (!f3[0] && rs2v[31]) ? -rs2v : rs2v;
                                div_rem   <= 33'd0;
                                div_cnt   <= 6'd32;
                                st        <= S_DIV;
                            end
                        end else begin
                            t_wb = 1'b1; t_wv = mul_y; t_retire = 1'b1;
                        end
                    end else if (!alu_ok) begin
                        t_trap = 1'b1; t_cause = 32'd2; t_tval = ir;
                    end else begin
                        t_wb = 1'b1; t_wv = alu_y; t_retire = 1'b1;
                    end
                end
                7'b0001111: t_retire = 1'b1;                                                 // FENCE, FENCE.I
                7'b0101111: begin                                                            // AMO
                    t_addr = rs1v;
                    if (f3 != 3'd2 || !amo_f5_ok) begin t_trap = 1'b1; t_cause = 32'd2; t_tval = ir; end
                    else if (t_addr[1:0] != 2'b00) begin
                        t_trap = 1'b1; t_cause = (amo_f5 == 5'b00010) ? 32'd4 : 32'd6; t_tval = t_addr;
                    end else if (amo_f5 == 5'b00011) begin                                   // SC.W
                        if (resv_valid && resv_addr == t_addr) begin
                            maddr <= t_addr; mwe <= 1'b1; mwdata <= rs2v; mbe <= 4'hF; st <= S_MEM;
                        end else begin
                            t_wb = 1'b1; t_wv = 32'd1; t_retire = 1'b1;
                        end
                        resv_valid <= 1'b0;
                    end else begin                                                           // LR.W and AMOs
                        maddr <= t_addr; mwe <= 1'b0; mbe <= 4'hF; st <= S_MEM;
                    end
                end
                7'b1110011: begin                                                            // SYSTEM
                    if (f3 == 3'd0) begin
                        if (ir == 32'h0000_0073) begin                                       // ECALL
                            t_trap = 1'b1; t_cause = priv_m ? 32'd11 : 32'd8; t_tval = 32'd0;
                        end else if (ir == 32'h0010_0073) begin                              // EBREAK
                            t_trap = 1'b1; t_cause = 32'd3; t_tval = pc;
                        end else if (ir == 32'h3020_0073 && priv_m) begin                    // MRET
                            priv_m       <= (mstatus_mpp == 2'b11);
                            mstatus_mie  <= mstatus_mpie;
                            mstatus_mpie <= 1'b1;
                            mstatus_mpp  <= 2'b00;
                            t_npc = mepc; t_retire = 1'b1;
                        end else if (ir == 32'h1050_0073) begin                              // WFI
                            st <= S_WFI; t_retire = 1'b1;
                        end else begin
                            t_trap = 1'b1; t_cause = 32'd2; t_tval = ir;
                        end
                    end else if (f3 == 3'd4) begin
                        t_trap = 1'b1; t_cause = 32'd2; t_tval = ir;
                    end else if (!priv_m && csr_no[9:8] != 2'b00) begin
                        // user mode may only touch user CSRs (cycle/time/instret)
                        t_trap = 1'b1; t_cause = 32'd2; t_tval = ir;
                    end else begin
                        t_wb = 1'b1; t_wv = csr_rv; t_retire = 1'b1;
                        if (csr_do_write) begin
                            case (csr_no)
                                12'h300: begin
                                    mstatus_mie  <= csr_wv[3];
                                    mstatus_mpie <= csr_wv[7];
                                    mstatus_mpp  <= (csr_wv[12:11] == 2'b11) ? 2'b11 : 2'b00;
                                end
                                12'h304: mie_r      <= csr_wv[11:0] & 12'h888;
                                12'h305: mtvec      <= {csr_wv[31:2], 2'b00};
                                12'h306: mcounteren <= csr_wv & 32'h7;
                                12'h340: mscratch   <= csr_wv;
                                12'h341: mepc       <= {csr_wv[31:2], 2'b00};
                                12'h342: mcause     <= csr_wv;
                                12'h343: mtval      <= csr_wv;
                                default: ;
                            endcase
                        end
                    end
                end
                default: begin t_trap = 1'b1; t_cause = 32'd2; t_tval = ir; end
                endcase
                if (t_trap) st <= S_FETCH;
            end

            // ------------------------------------------------------------ memory
            S_MEM: begin
                if (bus_ack) begin
                    if (bus_err) begin
                        t_trap = 1'b1; t_tval = maddr;
                        t_cause = (opc == 7'b0000011 || (opc == 7'b0101111 && amo_f5 == 5'b00010)) ? 32'd5 : 32'd7;
                    end else if (opc == 7'b0000011) begin
                        t_wb = 1'b1; t_wv = ld_v; t_retire = 1'b1; st <= S_FETCH;
                    end else if (opc == 7'b0100011) begin
                        t_retire = 1'b1; st <= S_FETCH;
                    end else if (amo_f5 == 5'b00010) begin                                   // LR.W
                        resv_valid <= 1'b1; resv_addr <= maddr;
                        t_wb = 1'b1; t_wv = bus_rdata; t_retire = 1'b1; st <= S_FETCH;
                    end else if (amo_f5 == 5'b00011) begin                                   // SC.W wrote
                        t_wb = 1'b1; t_wv = 32'd0; t_retire = 1'b1; st <= S_FETCH;
                    end else begin                                                           // AMO read done
                        amo_old <= bus_rdata;
                        mwdata  <= amo_new;
                        st      <= S_AMOW;
                    end
                end
            end
            S_AMOW: begin
                if (bus_ack) begin
                    if (bus_err) begin t_trap = 1'b1; t_cause = 32'd7; t_tval = maddr; end
                    else begin t_wb = 1'b1; t_wv = amo_old; t_retire = 1'b1; st <= S_FETCH; end
                end
            end

            // ------------------------------------------------------------ divide
            S_DIV: begin
                if (div_cnt != 6'd0) begin : div_step
                    reg [32:0] r2;
                    r2 = {div_rem[31:0], div_quo[31]};
                    if (r2 >= {1'b0, div_dvs}) begin
                        div_rem <= r2 - {1'b0, div_dvs};
                        div_quo <= {div_quo[30:0], 1'b1};
                    end else begin
                        div_rem <= r2;
                        div_quo <= {div_quo[30:0], 1'b0};
                    end
                    div_cnt <= div_cnt - 6'd1;
                end else begin
                    t_wb = 1'b1; t_retire = 1'b1; st <= S_FETCH;
                    if (div_is_rem) t_wv = div_neg_r ? -div_rem[31:0] : div_rem[31:0];
                    else            t_wv = div_neg_q ? -div_quo : div_quo;
                end
            end

            // ------------------------------------------------------------ wait for interrupt
            S_WFI: begin
                t_npc = pc;   // pc already points past the WFI
                if ((mip_v[11:0] & mie_r) != 12'd0) st <= S_FETCH;
            end
            default: st <= S_FETCH;
            endcase

            // ---------------------------------------------------------- commit
            if (t_trap) begin
                mepc         <= t_epc;
                mcause       <= t_cause;
                mtval        <= t_tval;
                mstatus_mpie <= mstatus_mie;
                mstatus_mie  <= 1'b0;
                mstatus_mpp  <= priv_m ? 2'b11 : 2'b00;
                priv_m       <= 1'b1;
                resv_valid   <= 1'b0;
                pc           <= mtvec;
                st           <= S_FETCH;
            end else if (t_retire) begin
                if (t_wb && rd != 5'd0) rf[rd] <= t_wv;
                pc         <= t_npc;
                minstret   <= minstret + 64'd1;
                dbg_retire <= 1'b1;
                dbg_pc     <= pc;
            end
        end
    end
endmodule

`default_nettype wire
