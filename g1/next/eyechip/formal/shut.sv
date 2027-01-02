// The whole core without its big parts (engine, memories, gate, camera: they may answer anything). Proved for any input
// and any length of time:
//   * once the chip is ready it stays ready until the next reset, so the way from the memory to the camera's settings stays shut
//     and the engine, which may write only when ready, has never written before the list is read;
//   * it is ready only if what was loaded has the burnt-in fingerprint and the camera has answered;
//   * nothing can be loaded after LOCK, and the settings of the detector do not change any more.
module shut_proof (
    input wire clk, input wire req, input wire we, input wire [6:0] idx, input wire [31:0] wdata, input wire [255:0] f, input wire allow_key, input wire lamp_sense,
    input wire c_pclk, input wire c_vsync, input wire c_href, input wire [7:0] c_d, input wire sda
);
    logic rst_n = 1'b0; always_ff @(posedge clk) rst_n <= 1'b1;
    logic [255:0] fuses; always_ff @(posedge clk) if (!rst_n) fuses <= f;            // any fingerprint, but it does not change
    g1e_core u (.clk, .rst_n, .req, .we, .idx, .wdata, .ack(), .rdata(), .irq(), .fuses, .allow_key, .lamp(), .lamp_sense, .c_pclk, .c_vsync, .c_href, .c_d,
                .scl_low(), .sda_low(), .sda, .o_pclk(), .o_vsync(), .o_href(), .o_d());
    logic was = 0, was_locked = 0, match = 0; logic [60:0] cfg = 0;
    always_ff @(posedge clk) if (!rst_n) {was, was_locked, match} <= 0; else begin
        was <= u.ready; was_locked <= u.locked; cfg <= u.cfg;
        if (u.locked && !u.hashed && u.sha_done && u.sha_hash == fuses) match <= 1;
        stays:      assert (!was || u.ready);
        right_one:  assert (!u.ready || (match && u.set_done && !u.set_fail));
        no_early:   assert (!(u.mem_we && u.locked) || u.ready);
        no_load:    assert (!u.locked || !(u.mem_we && u.load));
        fixed:      assert (!was_locked || (u.locked && u.cfg == cfg));
        // needed for the proof over any time
        assert (u.ok == match && (!u.ok || u.hashed) && (!u.hashed || u.locked));
        assert (u.u_set.st <= 4 && !(u.set_done && u.set_fail) && (!u.set_done || u.u_set.st == 0) && (!u.set_fail || u.u_set.st == 0 || u.u_set.st == 3) && (u.ok || u.u_set.st == 0));
    end
    always_ff @(posedge clk) works: cover (rst_n && u.ok);
endmodule
