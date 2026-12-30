    .section .rodata
    .balign 64
    .globl net, net_end, cfg, want_map, want_pic
net: .incbin "eye.bin"
net_end:
    .balign 8
cfg: .incbin "cfg.bin"
want_map: .incbin "map.bin"
    .balign 8
want_pic: .incbin "last.bin"
