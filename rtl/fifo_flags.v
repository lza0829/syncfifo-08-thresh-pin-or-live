// Occupancy lamps: full / empty / almost-full / almost-empty from live level.
//
// The almost-full side-port gear is runtime-programmable through af_thresh.
// The lamp authority is selected by AF_PIN_LOCK (compile-time policy, see
// fifo_params.vh / harness/policies):
//
//   AF_PIN_LOCK = 0  -> thresh_live（直播，默认）
//       almost_full compares level against the CURRENT af_thresh gear.
//       A side-port change takes effect on the next clock tick; there is no
//       sticky lamp and no latch.
//
//   AF_PIN_LOCK = 1  -> thresh_pin（钉锁）
//       The gear present while rst_n is low (power-on / reset gear) is
//       captured into af_pin_r and stays authoritative until the next reset.
//       Later side-port jumps never move the almost-full lamp.
//
// af_edge is a one-cycle pulse marking every side-port gear change on the
// waveform (current gear != registered previous gear). It is a combinational
// decode of two clocked registers, so synthesis infers no latch.
module fifo_flags #(
    parameter integer ADDR_W      = 4,
    parameter integer DEPTH       = 16,
    parameter integer AF_LEVEL    = 12,
    parameter integer AE_LEVEL    = 4,
    parameter integer AF_PIN_LOCK = 0
) (
    input  wire                 clk,
    input  wire                 rst_n,
    input  wire [ADDR_W:0]      level,
    input  wire [ADDR_W:0]      af_thresh,
    output wire [ADDR_W:0]      af_authority,
    output wire [ADDR_W:0]      af_lock,
    output wire                 af_edge,
    output wire                 full,
    output wire                 empty,
    output wire                 almost_full,
    output wire                 almost_empty
);
    localparam [ADDR_W:0] AF_DEFAULT = AF_LEVEL[ADDR_W:0];

    // Backward-compatible fallback for instantiations that leave the new
    // side-port input unconnected: an unconnected wire reads as Z, so fall
    // back to the static AF_LEVEL parameter — the original fixed-threshold
    // lamp rule.
    wire [ADDR_W:0] af_gear =
        (af_thresh === {(ADDR_W + 1){1'bz}}) ? AF_DEFAULT : af_thresh;

    reg [ADDR_W:0] af_pin_r;   // reset/power-on gear, pin-lock authority
    reg [ADDR_W:0] af_gear_d;  // previous gear for the edge marker

    // Synchronous reset capture: while rst_n is low, sample the side-port
    // gear at clock edges (the gear in effect at power-on / reset time).
    // After reset the pin register holds its captured value forever; the
    // previous-gear register keeps tracking for the edge marker. All storage
    // is clocked — no level-sensitive latch is inferred (a dynamic value in
    // an asynchronous reset branch would lower to a latch/async-load cell).
    always @(posedge clk) begin
        if (!rst_n) begin
            af_pin_r  <= af_gear;
            af_gear_d <= af_gear;
        end else begin
            af_gear_d <= af_gear;
            af_pin_r  <= af_pin_r;
        end
    end

    // Pin policy uses the captured reset gear; live policy uses the gear
    // driven on the side port right now.
    wire [ADDR_W:0] af_eff = AF_PIN_LOCK ? af_pin_r : af_gear;

    assign af_authority = af_eff;
    assign af_lock      = af_pin_r;
    assign af_edge      = (af_gear !== af_gear_d);

    assign full         = (level == DEPTH[ADDR_W:0]);
    assign empty        = (level == {(ADDR_W + 1){1'b0}});
    assign almost_full  = (level >= af_eff);
    assign almost_empty = (level <= AE_LEVEL[ADDR_W:0]);
endmodule
