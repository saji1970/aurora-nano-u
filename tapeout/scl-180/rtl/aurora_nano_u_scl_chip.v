// Aurora-Nano-U chip top for SCL Mohali 180 nm (ChipIN MPW).
// 3.0 x 3.0 mm die, 16 pads (8 signal, 8 power), 4 per side, QFN-16 7 x 7 mm.
// Core supply 1.8 V (VDD/VSS), pad supply 3.3 V (IOVDD/IOVSS).
//
// The SCL I/O library is under NDA, so the pads below use placeholder
// modules (scl_pad_*.v in this folder, behavioural only). Once the SCL PDK
// is available, replace each placeholder with the matching SCL I/O cell:
//   scl_pad_in      -> SCL 3.3 V input pad with level shifter to 1.8 V core
//   scl_pad_out     -> SCL 3.3 V output pad, 4 mA (or the smallest drive offered)
//   scl_pad_vdd/vss -> SCL core power / ground pads
//   scl_pad_iovdd/iovss -> SCL I/O ring power / ground pads
//   (plus the SCL corner and filler cells, placed by the floorplan script)
// The core (rtl/ in the repository root) is unchanged from the IHP version.
`default_nettype none

module aurora_nano_u_scl_chip (
    inout wire clk_PAD,
    inout wire rst_n_PAD,
    inout wire spi_sck_PAD,
    inout wire spi_cs_n_PAD,
    inout wire spi_mosi_PAD,
    inout wire spi_miso_PAD,
    inout wire irq_done_PAD,
    inout wire busy_PAD
);
    wire clk, rst_n, spi_sck, spi_cs_n, spi_mosi;
    wire spi_miso, irq_done, busy;

    // ---------------- input pads ----------------
    scl_pad_in  u_pad_clk      (.PAD(clk_PAD),      .Y(clk));
    scl_pad_in  u_pad_rst_n    (.PAD(rst_n_PAD),    .Y(rst_n));
    scl_pad_in  u_pad_spi_sck  (.PAD(spi_sck_PAD),  .Y(spi_sck));
    scl_pad_in  u_pad_spi_cs_n (.PAD(spi_cs_n_PAD), .Y(spi_cs_n));
    scl_pad_in  u_pad_spi_mosi (.PAD(spi_mosi_PAD), .Y(spi_mosi));

    // ---------------- output pads ----------------
    scl_pad_out u_pad_spi_miso (.PAD(spi_miso_PAD), .A(spi_miso));
    scl_pad_out u_pad_irq_done (.PAD(irq_done_PAD), .A(irq_done));
    scl_pad_out u_pad_busy     (.PAD(busy_PAD),     .A(busy));

    // ---------------- power pads (one pair of each per two sides) ----------------
    (* keep *) scl_pad_vdd   u_pad_vdd_0   ();
    (* keep *) scl_pad_vdd   u_pad_vdd_1   ();
    (* keep *) scl_pad_vss   u_pad_vss_0   ();
    (* keep *) scl_pad_vss   u_pad_vss_1   ();
    (* keep *) scl_pad_iovdd u_pad_iovdd_0 ();
    (* keep *) scl_pad_iovdd u_pad_iovdd_1 ();
    (* keep *) scl_pad_iovss u_pad_iovss_0 ();
    (* keep *) scl_pad_iovss u_pad_iovss_1 ();

    // ---------------- core ----------------
    aurora_nano_u u_core (
        .clk(clk), .rst_n(rst_n),
        .spi_sck(spi_sck), .spi_cs_n(spi_cs_n), .spi_mosi(spi_mosi), .spi_miso(spi_miso),
        .irq_done(irq_done), .busy(busy)
    );
endmodule

`default_nettype wire
