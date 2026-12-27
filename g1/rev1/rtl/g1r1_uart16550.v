// Aurora G1 rev 1 UART: the register set of a 16550A (Linux "ns16550a", byte
// registers, reg-shift 0). Revision 0's UART with a 16-byte transmit FIFO
// added: the Linux driver writes 16 bytes at a time to a 16550A, which the
// single holding register of revision 0 loses on a real serial line.
//   0 RBR/THR (DLL when LCR.DLAB)   1 IER (DLM when DLAB)   2 IIR/FCR
//   3 LCR   4 MCR   5 LSR   6 MSR   7 SCR
// Hardware flow control as in a 16750: with MCR bit 5 set, sending waits for CTS and
// RTS goes away while the receive FIFO is three quarters full.
// The byte side connects to the simulation or to g1_uart_phy (serialiser).
`default_nettype none

module g1r1_uart16550 (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        req,
    input  wire [31:0] addr,
    input  wire        we,
    input  wire [3:0]  be,
    input  wire [31:0] wdata,
    output reg         ack,
    output reg  [31:0] rdata,
    // byte side
    output wire        tx_valid,
    output wire [7:0]  tx_data,
    input  wire        tx_ready,
    input  wire        rx_valid,
    input  wire [7:0]  rx_data,
    input  wire        cts_n,           // may change at any time
    output wire        rts_n,
    output wire        irq,
    output wire [15:0] divisor
);
    reg [7:0] ier, lcr, mcr, scr, dll, dlm;
    reg [7:0] rxf [0:15];
    reg [3:0] rx_wp, rx_rp;
    reg [4:0] rx_cnt;
    reg [7:0] txf [0:15];
    reg [3:0] tx_wp, tx_rp;
    reg [4:0] tx_cnt;
    reg  [1:0] cts_s;
    reg        cts_d, dcts;
    wire cts = !cts_s[1];
    wire afe = mcr[5];
    wire tx_some = (tx_cnt != 5'd0);
    assign tx_valid = tx_some && (cts || !afe);
    assign rts_n    = !(mcr[1] && (!afe || rx_cnt < 5'd12));
    assign tx_data  = txf[tx_rp];
    assign divisor = {dlm, dll};

    wire dlab     = lcr[7];
    wire rx_avail = (rx_cnt != 5'd0);
    wire thr_empty = !tx_some;              // whole FIFO empty, as in a 16550A
    assign irq = (ier[0] && rx_avail) || (ier[1] && thr_empty) || (ier[3] && dcts);

    // which byte lane is addressed (the bus is 32-bit, registers are bytes)
    wire [2:0] reg_a = addr[2:0];
    wire [7:0] wbyte = wdata[8*addr[1:0] +: 8];

    reg [7:0] rv;
    always @(*) begin
        case (reg_a)
            3'd0: rv = dlab ? dll : rxf[rx_rp];
            3'd1: rv = dlab ? dlm : ier;
            3'd2: rv = 8'hC0 | ((rx_avail && ier[0]) ? 8'h04 : (thr_empty && ier[1]) ? 8'h02 : (dcts && ier[3]) ? 8'h00 : 8'h01);
            3'd3: rv = lcr;
            3'd4: rv = mcr;
            3'd5: rv = {1'b0, thr_empty, thr_empty, 4'b0000, rx_avail};
            3'd6: rv = {3'b101, cts, 3'b000, dcts};   // DSR and DCD asserted
            default: rv = scr;
        endcase
    end

    wire acc     = req && !ack;
    wire rd_pop  = acc && !we && reg_a == 3'd0 && !dlab && rx_avail;
    wire push    = rx_valid && rx_cnt != 5'd16;
    wire tx_push = acc && we && reg_a == 3'd0 && !dlab && tx_cnt != 5'd16;
    wire tx_pop  = tx_valid && tx_ready;

    always @(posedge clk) begin
        if (!rst_n) begin
            ack <= 1'b0; rdata <= 32'd0; ier <= 8'd0; lcr <= 8'd3; mcr <= 8'd0; scr <= 8'd0;
            dll <= 8'd1; dlm <= 8'd0; tx_wp <= 4'd0; tx_rp <= 4'd0; tx_cnt <= 5'd0;
            rx_wp <= 4'd0; rx_rp <= 4'd0; rx_cnt <= 5'd0;
            cts_s <= 2'b00; cts_d <= 1'b1; dcts <= 1'b0;
        end else begin
            cts_s <= {cts_s[0], cts_n}; cts_d <= cts;
            if (cts != cts_d) dcts <= 1'b1;
            else if (acc && !we && reg_a == 3'd6) dcts <= 1'b0;
            ack <= acc;
            if (tx_push) begin txf[tx_wp] <= wbyte; tx_wp <= tx_wp + 4'd1; end
            if (tx_pop)  tx_rp <= tx_rp + 4'd1;
            tx_cnt <= tx_cnt + {4'd0, tx_push} - {4'd0, tx_pop};
            if (acc) begin
                rdata <= {4{rv}};
                if (we) begin
                    case (reg_a)
                        3'd0: if (dlab) dll <= wbyte;
                        3'd1: if (dlab) dlm <= wbyte; else ier <= wbyte & 8'h0F;
                        3'd2: if (wbyte[1]) begin rx_wp <= 4'd0; rx_rp <= 4'd0; end   // FCR: clear RX FIFO
                        3'd3: lcr <= wbyte;
                        3'd4: mcr <= wbyte;
                        3'd7: scr <= wbyte;
                        default: ;
                    endcase
                end
            end
            if (push) begin rxf[rx_wp] <= rx_data; rx_wp <= rx_wp + 4'd1; end
            if (rd_pop) rx_rp <= rx_rp + 4'd1;
            if (acc && we && reg_a == 3'd2 && wbyte[1]) rx_cnt <= 5'd0;
            else rx_cnt <= rx_cnt + {4'd0, push} - {4'd0, rd_pop};
        end
    end
endmodule

`default_nettype wire
