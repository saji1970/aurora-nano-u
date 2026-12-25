#!/usr/bin/env python3
"""Write rtl/g1r1_jpeg_huff.sv: the standard JPEG Huffman codes (ITU-T T.81, K.3).

The tables come from a JPEG file made by Pillow, which uses the standard ones."""
import io, os, struct
from PIL import Image

f = io.BytesIO(); Image.new("RGB", (16, 16), (9, 99, 200)).save(f, "JPEG"); d = f.getvalue()
tabs, i = {}, 2
while d[i + 1] != 0xDA:
    n = struct.unpack(">H", d[i + 2:i + 4])[0]
    if d[i + 1] == 0xC4:
        p, e = i + 4, i + 2 + n
        while p < e:
            key, bits = d[p], d[p + 1:p + 17]; vals = d[p + 17:p + 17 + sum(bits)]
            code, k, t = 0, 0, {}
            for ln, c in enumerate(bits, 1):
                for _ in range(c): t[vals[k]] = (ln, code); code += 1; k += 1
                code <<= 1
            tabs[key] = t; p += 17 + len(vals)
    i += 2 + n
assert {k: len(v) for k, v in tabs.items()} == {0x00: 12, 0x10: 162, 0x01: 12, 0x11: 162}
out = ["// Made by scripts/jpeg_huff.py: the standard JPEG Huffman codes.",
       "// sym: size for DC, {run, size} for AC. `len` is 0 for a symbol that does not exist.",
       "`default_nettype none", "module g1r1_jpeg_huff (",
       "    input  wire         chroma,", "    input  wire         ac,", "    input  wire  [7:0]  sym,",
       "    output logic [4:0]  len,", "    output logic [15:0] code", ");",
       "    always_comb", "        case ({chroma, ac, sym})"]
for key in (0x00, 0x10, 0x01, 0x11):
    for s, (ln, c) in sorted(tabs[key].items()):
        out.append(f"            {{1'b{key & 1}, 1'b{key >> 4}, 8'h{s:02X}}}: {{len, code}} = {{5'd{ln}, 16'h{c:04X}}};")
out += ["            default: {len, code} = '0;", "        endcase", "endmodule", "`default_nettype wire", ""]
open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "../rtl/g1r1_jpeg_huff.sv"), "w").write("\n".join(out))
