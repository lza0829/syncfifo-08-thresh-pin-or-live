// Top-level synchronous queue: storage + pointers + occupancy lamps.
`include "fifo_params.vh"

module sync_fifo #(
    parameter integer DATA_W      = `FIFO_DATA_W,
    parameter integer DEPTH       = `FIFO_DEPTH,
    parameter integer ADDR_W     = `FIFO_ADDR_W,
    parameter integer AF_LEVEL   = `FIFO_AF_LEVEL,
    parameter integer AE_LEVEL   = `FIFO_AE_LEVEL,
    // 0 = thresh_live: lamp follows the runtime side-port gear (default).
    // 1 = thresh_pin:  lamp locks to the gear captured at reset/power-on.
    // The compile-time policy macro in fifo_params.vh seeds this default.
    parameter integer AF_PIN_LOCK = `FIFO_AF_PIN_LOCK
) (
    input  wire                 clk,
    input  wire                 rst_n,
    input  wire                 wr_en,
    input  wire [DATA_W-1:0]    wr_data,
    input  wire                 rd_en,
    output wire [DATA_W-1:0]    rd_data,
    output wire                 full,
    output wire                 empty,
    output wire                 almost_full,
    output wire                 almost_empty,
    output wire [ADDR_W:0]      level,
    // Runtime almost-full side port: current threshold gear, switchable at
    // any time. The lamp authority (live vs pin) is set by AF_PIN_LOCK.
    input  wire [ADDR_W:0]      af_thresh,
    // Observation hooks for the threshold-change trajectory / waveform mark.
    output wire [ADDR_W:0]      af_authority,
    output wire [ADDR_W:0]      af_lock,
    output wire                 af_edge
);
    wire [ADDR_W-1:0] wptr;
    wire [ADDR_W-1:0] rptr;
    wire              we;
    wire              ptr_full;
    wire              ptr_empty;

    assign we = wr_en & ~ptr_full;

    fifo_ptr #(
        .DEPTH(DEPTH),
        .ADDR_W(ADDR_W)
    ) u_ptr (
        .clk   (clk),
        .rst_n (rst_n),
        .push  (wr_en),
        .pop   (rd_en),
        .wptr  (wptr),
        .rptr  (rptr),
        .count (level),
        .full  (ptr_full),
        .empty (ptr_empty)
    );

    fifo_mem #(
        .DATA_W(DATA_W),
        .DEPTH (DEPTH),
        .ADDR_W(ADDR_W)
    ) u_mem (
        .clk   (clk),
        .we    (we),
        .waddr (wptr),
        .wdata (wr_data),
        .raddr (rptr),
        .rdata (rd_data)
    );

    fifo_flags #(
        .ADDR_W      (ADDR_W),
        .DEPTH       (DEPTH),
        .AF_LEVEL    (AF_LEVEL),
        .AE_LEVEL    (AE_LEVEL),
        .AF_PIN_LOCK (AF_PIN_LOCK)
    ) u_flags (
        .clk          (clk),
        .rst_n        (rst_n),
        .level        (level),
        .af_thresh    (af_thresh),
        .af_authority (af_authority),
        .af_lock      (af_lock),
        .af_edge      (af_edge),
        .full         (full),
        .empty        (empty),
        .almost_full  (almost_full),
        .almost_empty (almost_empty)
    );
endmodule
