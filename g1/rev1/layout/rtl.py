#!/usr/bin/env python3
"""rtl.py OUTDIR FILE...: source list for the layout, printed one per line.
Two files are swapped for versions made here, in OUTDIR:
  - the boot ROM, with its contents written out as logic
  - the USB controller, with its 2 KB packet buffer in one of IHP's SRAM blocks"""
import os, re, sys

out, files = sys.argv[1], sys.argv[2:]
words = open("build/bootrom.hex").read().split()
assert len(words) <= 1952, "the boot ROM reaches into the place of the key"
with open(f"{out}/bootrom.sv", "w") as f:
    f.write("""// Made by layout/rtl.py from build/bootrom.hex.
module g1r1_bootrom #(parameter INIT_FILE = "") (
    input wire clk, input wire rst_n, input wire req, input wire [31:0] addr,
    output wire [6:0] key_word, input wire [31:0] key_data, output logic ack, output logic [31:0] rdata);
    logic [31:0] d;
    always_comb case (addr[12:2])
""")
    for i, w in enumerate(words): f.write(f"        11'd{i}: d = 32'h{w};\n")
    f.write("""        default: d = 32'h0;
    endcase
    always_ff @(posedge clk) begin ack <= rst_n && req && !ack; rdata <= (addr[12:2] >= 11'd1952) ? key_data : d; end
    assign key_word = 7'(addr[12:2] - 11'd1952);      // the key comes from g1r1_key.sv
endmodule
""")

def usb(src):
    s = open(src).read()
    def sub(pattern, new):
        nonlocal s
        s, n = re.subn(pattern, new, s, flags=re.S)
        assert n == 1, (pattern, n)
    start = s.index("reg [31:0] logic_ram [0:511];")
    head = s.rindex("\nmodule ", 0, start); end = s.index("endmodule", start)
    rest, s, tail = s[:head], s[head:end], s[end:]
    sub(r"reg\s+\[31:0\]\s+_zz_3;", "wire [31:0] _zz_3;")
    sub(r"reg \[31:0\] logic_ram \[0:511\];", "g1r1_ram #(.AW(9), .DW(32)) u_ram (.clk(ctrl_clk), .we(_zz_1), .waddr(logic_pushPtr_value), "
        ".wdata(io_push_payload), .raddr(logic_popPtr_valueNext), .rdata(_zz_3));")
    sub(r"always @ \(posedge ctrl_clk\) begin\s+if\(_zz_9\) begin\s+_zz_3 <= logic_ram\[logic_popPtr_valueNext\];\s+end\s+end", "")
    sub(r"always @ \(posedge ctrl_clk\) begin\s+if\(_zz_1\) begin\s+logic_ram\[logic_pushPtr_value\] <= io_push_payload;\s+end\s+end", "")
    return rest + s + tail

for f in files:
    name = os.path.basename(f)
    if name == "g1r1_bootrom.sv": f = f"{out}/bootrom.sv"
    elif name.startswith("UsbOhci"):
        text = usb(f); f = f"{out}/usb_ohci.v"; open(f, "w").write(text)
    print(f)
