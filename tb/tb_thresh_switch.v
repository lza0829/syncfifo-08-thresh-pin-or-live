`timescale 1ns/1ps
`include "../rtl/fifo_params.vh"

// Runtime almost-full side-port authority trajectory.
//
// Same physical trajectory under either authority (selected at compile time
// via THRESH_POLICY_PIN; see scripts/run_thresh.sh):
//
//   上电/复位侧口档位 OLD_GEAR = 12（旧阈，`FIFO_AF_LEVEL）
//   甲队列先充到 13 —— 已冲过旧阈 12，将满灯亮；
//   把将满侧口改到 NEW_GEAR = 14（另一档）；
//   水位停在两阈之间 MID_LEVEL = 13，连续停 MID_TICKS 拍；
//     * live（直播，默认）：下一拍起 af = (13 >= 14) = 0，中段整段灭；
//     * pin （钉锁）      ：权威仍是复位捕获的 12，af = (13 >= 12) = 1，
//                           中段整段亮。两档中段向量逐拍相反。
//   再把侧口改回 OLD_GEAR = 12，水位仍停 13：两档都应干净回到亮，
//   连续 BACK_TICKS 拍不允许跳变/抖动。
//
// 乙队列是独立 sync_fifo 实例，侧口全程固定 12：甲的两次改沿期间乙的
// 改沿标记必须为 0、灯位与权威阈值必须纹丝不动（防串动）。
//
// 所有逐拍记录都打 THRESH_SAMPLE 标记，改侧口沿打 THRESH_EDGE 标记，
// 并 dump VCD（+vcd=path），便于波形上标出改沿。
module tb_thresh_switch;
    localparam integer DATA_W    = `FIFO_DATA_W;
    localparam integer DEPTH     = `FIFO_DEPTH;
    localparam integer ADDR_W    = `FIFO_ADDR_W;
    localparam integer AE_LVL    = `FIFO_AE_LEVEL;
    localparam integer OLD_GEAR  = `FIFO_AF_LEVEL; // 12：上电/复位旧档
    localparam integer NEW_GEAR  = 14;             // 另一档（新阈）
    localparam integer MID_LEVEL = OLD_GEAR + 1;   // 13：严格停在 12 与 14 之间
    localparam integer MID_TICKS  = 8;            // 中段多停几拍
    localparam integer BACK_TICKS = 5;
    localparam integer SWEEP_TICKS = 3;
    localparam integer POLICY_PIN = `FIFO_AF_PIN_LOCK; // 0=live 1=pin

    reg         clk;
    reg         rst_n;

    // ---- 甲队列 A：本次改阈主角 ----
    reg  [DATA_W-1:0] wr_data_A;
    reg               wr_en_A;
    reg               rd_en_A;
    wire [DATA_W-1:0] rd_data_A;
    wire              full_A;
    wire              empty_A;
    wire              af_A;
    wire              ae_A;
    wire [ADDR_W:0]   level_A;
    reg  [ADDR_W:0]   af_thresh_A;
    wire [ADDR_W:0]   af_auth_A;
    wire [ADDR_W:0]   af_lock_A;
    wire              af_edge_A;

    // ---- 乙队列 B：侧口全程固定，验证不被甲串动 ----
    reg  [DATA_W-1:0] wr_data_B;
    reg               wr_en_B;
    reg               rd_en_B;
    wire [DATA_W-1:0] rd_data_B;
    wire              full_B;
    wire              empty_B;
    wire              af_B;
    wire              ae_B;
    wire [ADDR_W:0]   level_B;
    reg  [ADDR_W:0]   af_thresh_B;
    wire [ADDR_W:0]   af_auth_B;
    wire [ADDR_W:0]   af_lock_B;
    wire              af_edge_B;

    integer errors;
    integer tick_i;
    integer b_lev;
    integer b_i;
    integer a_lev;
    integer edge_cnt;
    integer mid_exp;
    integer back_first;
    reg [63:0]   policy_name;
    reg [1023:0] vcd_path;
    reg [MID_TICKS-1:0]   mid_vec;
    reg [BACK_TICKS-1:0]  back_vec;
    reg [SWEEP_TICKS-1:0] sweep_hi_vec;
    reg [SWEEP_TICKS-1:0] sweep_lo_vec;

    sync_fifo #(
        .DATA_W(DATA_W), .DEPTH(DEPTH), .ADDR_W(ADDR_W),
        .AF_LEVEL(OLD_GEAR), .AE_LEVEL(AE_LVL)
    ) u_A (
        .clk(clk), .rst_n(rst_n),
        .wr_en(wr_en_A), .wr_data(wr_data_A),
        .rd_en(rd_en_A), .rd_data(rd_data_A),
        .full(full_A), .empty(empty_A),
        .almost_full(af_A), .almost_empty(ae_A),
        .level(level_A),
        .af_thresh(af_thresh_A),
        .af_authority(af_auth_A), .af_lock(af_lock_A), .af_edge(af_edge_A)
    );

    sync_fifo #(
        .DATA_W(DATA_W), .DEPTH(DEPTH), .ADDR_W(ADDR_W),
        .AF_LEVEL(OLD_GEAR), .AE_LEVEL(AE_LVL)
    ) u_B (
        .clk(clk), .rst_n(rst_n),
        .wr_en(wr_en_B), .wr_data(wr_data_B),
        .rd_en(rd_en_B), .rd_data(rd_data_B),
        .full(full_B), .empty(empty_B),
        .almost_full(af_B), .almost_empty(ae_B),
        .level(level_B),
        .af_thresh(af_thresh_B),
        .af_authority(af_auth_B), .af_lock(af_lock_B), .af_edge(af_edge_B)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    initial begin
        if (!$value$plusargs("vcd=%s", vcd_path))
            vcd_path = "data/runs/thresh_switch.vcd";
        $dumpfile(vcd_path);
        $dumpvars(0, tb_thresh_switch);
    end

    task automatic push_A(input [DATA_W-1:0] d);
        begin
            @(posedge clk); #1;
            wr_data_A = d;
            wr_en_A = 1'b1;
            @(posedge clk); #1;
            wr_en_A = 1'b0;
        end
    endtask

    task automatic push_B(input [DATA_W-1:0] d);
        begin
            @(posedge clk); #1;
            wr_data_B = d;
            wr_en_B = 1'b1;
            @(posedge clk); #1;
            wr_en_B = 1'b0;
        end
    endtask

    task automatic pop_B;
        begin
            @(posedge clk); #1;
            rd_en_B = 1'b1;
            @(posedge clk); #1;
            rd_en_B = 1'b0;
        end
    endtask

    task automatic record_A(input [127:0] phase, input integer tick);
        begin
            $display("THRESH_SAMPLE q=A phase=%0s tick=%0d t=%0t level=%0d gear=%0d eff=%0d lock=%0d af=%b edge=%b full=%b empty=%b",
                     phase, tick, $time, level_A, af_thresh_A, af_auth_A, af_lock_A,
                     af_A, af_edge_A, full_A, empty_A);
        end
    endtask

    task automatic record_B(input [127:0] phase, input integer tick);
        begin
            $display("THRESH_SAMPLE q=B phase=%0s tick=%0d t=%0t level=%0d gear=%0d eff=%0d lock=%0d af=%b edge=%b full=%b empty=%b",
                     phase, tick, $time, level_B, af_thresh_B, af_auth_B, af_lock_B,
                     af_B, af_edge_B, full_B, empty_B);
        end
    endtask

    // Drive A's side port to newgear and check the waveform edge marker plus
    // B's immunity. Returns after the first settled tick following the edge.
    task automatic switch_A(input [ADDR_W:0] newgear, input integer eid);
        begin
            @(posedge clk); #1;
            $display("THRESH_EDGE q=A eid=%0d t=%0t old=%0d new=%0d policy=%0s",
                     eid, $time, af_thresh_A, newgear, policy_name);
            af_thresh_A = newgear;
            edge_cnt = edge_cnt + 1;
            #2;
            if (af_edge_A !== 1'b1) begin
                $display("FAIL edge marker A missing eid=%0d edge=%b", eid, af_edge_A);
                errors = errors + 1;
            end
            if (af_edge_B !== 1'b0) begin
                $display("FAIL B edge pulse disturbed by A switch eid=%0d edge_B=%b", eid, af_edge_B);
                errors = errors + 1;
            end
            if (af_B !== 1'b1 || af_auth_B !== OLD_GEAR[ADDR_W:0] ||
                af_thresh_B !== OLD_GEAR[ADDR_W:0]) begin
                $display("FAIL B lamp/threshold串动 during A edge eid=%0d afB=%b authB=%0d gearB=%0d",
                         eid, af_B, af_auth_B, af_thresh_B);
                errors = errors + 1;
            end
            @(posedge clk); #1;
            if (af_edge_A !== 1'b0) begin
                $display("FAIL edge marker A stuck high eid=%0d edge=%b", eid, af_edge_A);
                errors = errors + 1;
            end
            if (af_edge_B !== 1'b0) begin
                $display("FAIL B edge still disturbed after A edge eid=%0d edge_B=%b", eid, af_edge_B);
                errors = errors + 1;
            end
        end
    endtask

    // Every B sample in the isolation window must match its fixed gear 12.
    task automatic check_B_fixed(input [127:0] phase, input integer tick);
        integer exp_af_b;
        integer exp_ae_b;
        begin
            exp_af_b = (level_B >= OLD_GEAR);
            exp_ae_b = (level_B <= AE_LVL);
            if (af_thresh_B !== OLD_GEAR[ADDR_W:0] ||
                af_auth_B  !== OLD_GEAR[ADDR_W:0] ||
                af_lock_B  !== OLD_GEAR[ADDR_W:0]) begin
                $display("FAIL B threshold not fixed phase=%0s tick=%0d gear=%0d auth=%0d lock=%0d",
                         phase, tick, af_thresh_B, af_auth_B, af_lock_B);
                errors = errors + 1;
            end
            if ((af_B !== 1'b1 && exp_af_b != 0) ||
                (af_B !== 1'b0 && exp_af_b == 0) ||
                (ae_B !== 1'b1 && exp_ae_b != 0) ||
                (ae_B !== 1'b0 && exp_ae_b == 0)) begin
                $display("FAIL B lamp truth phase=%0s tick=%0d level=%0d af=%b/%0d ae=%b/%0d",
                         phase, tick, level_B, af_B, exp_af_b, ae_B, exp_ae_b);
                errors = errors + 1;
            end
            if (af_edge_B !== 1'b0) begin
                $display("FAIL B unexpected edge phase=%0s tick=%0d edge=%b", phase, tick, af_edge_B);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        errors = 0;
        edge_cnt = 0;
        tick_i = 0;
        policy_name = POLICY_PIN ? "pin" : "live";
        mid_vec = {MID_TICKS{1'b0}};
        back_vec = {BACK_TICKS{1'b0}};
        sweep_hi_vec = {SWEEP_TICKS{1'b0}};
        sweep_lo_vec = {SWEEP_TICKS{1'b0}};

        wr_en_A = 1'b0; rd_en_A = 1'b0; wr_data_A = 8'h00;
        wr_en_B = 1'b0; rd_en_B = 1'b0; wr_data_B = 8'h00;
        af_thresh_A = OLD_GEAR[ADDR_W:0];
        af_thresh_B = OLD_GEAR[ADDR_W:0];
        rst_n = 1'b0;
        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk); #1;

        $display("THRESH_POLICY_BEGIN policy=%0s macro_lock=%0d old=%0d new=%0d mid_level=%0d",
                 policy_name, POLICY_PIN, OLD_GEAR, NEW_GEAR, MID_LEVEL);

        // ------------------------------------------------------------------
        // 乙队列：整个运行期侧口从不改，走完整 0..DEPTH 刻度并核对原灯规。
        // ------------------------------------------------------------------
        for (b_lev = 0; b_lev <= DEPTH; b_lev = b_lev + 1) begin
            record_B("FIXED", b_lev);
            check_B_fixed("FIXED", b_lev);
            if (b_lev == 0 && !empty_B) begin
                $display("FAIL B empty lamp at 0"); errors = errors + 1;
            end
            if (b_lev == DEPTH && !full_B) begin
                $display("FAIL B full lamp at DEPTH"); errors = errors + 1;
            end
            if (b_lev < DEPTH)
                push_B(b_lev[DATA_W-1:0] ^ 8'h1B);
        end
        // Drain B from full down to MID_LEVEL (16 -> 13); then park there.
        for (b_i = 0; b_i < (DEPTH - MID_LEVEL); b_i = b_i + 1)
            pop_B();
        @(posedge clk); #1;
        if (level_B != MID_LEVEL || af_B !== 1'b1) begin
            $display("FAIL B park setup level=%0d af=%b exp_level=%0d", level_B, af_B, MID_LEVEL);
            errors = errors + 1;
        end

        // ------------------------------------------------------------------
        // 甲队列：按旧阈 12 充到 13 —— 旧阈冲将满（12 灯亮），再多一档
        // 停在新旧阈之间。
        // ------------------------------------------------------------------
        for (a_lev = 0; a_lev <= MID_LEVEL; a_lev = a_lev + 1) begin
            record_A("FILL", a_lev);
            if (a_lev >= OLD_GEAR && af_A !== 1'b1) begin
                $display("FAIL A old-gear AF should be on at level=%0d af=%b", a_lev, af_A);
                errors = errors + 1;
            end
            if (a_lev < OLD_GEAR && af_A !== 1'b0) begin
                $display("FAIL A old-gear AF should be off at level=%0d af=%b", a_lev, af_A);
                errors = errors + 1;
            end
            if (a_lev < MID_LEVEL)
                push_A(a_lev[DATA_W-1:0] ^ 8'hA5);
        end
        @(posedge clk); #1;
        record_A("PRE", 0);
        if (level_A != MID_LEVEL || af_A !== 1'b1 ||
            af_auth_A !== OLD_GEAR[ADDR_W:0] || af_lock_A !== OLD_GEAR[ADDR_W:0]) begin
            $display("FAIL A pre-switch anchor level=%0d af=%b auth=%0d lock=%0d",
                     level_A, af_A, af_auth_A, af_lock_A);
            errors = errors + 1;
        end

        // ------------------------------------------------------------------
        // 改侧口 12 -> 14；水位停在 13，连续 MID_TICKS 拍。
        // 直播：灯整段灭；钉锁：灯整段亮；两档逐拍相反。
        // ------------------------------------------------------------------
        switch_A(NEW_GEAR[ADDR_W:0], 1);
        mid_exp = POLICY_PIN ? 1 : 0;
        for (tick_i = 0; tick_i < MID_TICKS; tick_i = tick_i + 1) begin
            record_A("MID", tick_i);
            record_B("MID", tick_i);
            if (af_A !== (mid_exp ? 1'b1 : 1'b0)) begin
                $display("FAIL A MID policy=%0s tick=%0d af=%b expected=%0d level=%0d eff=%0d",
                         policy_name, tick_i, af_A, mid_exp, level_A, af_auth_A);
                errors = errors + 1;
            end
            if (af_A === 1'bx) begin
                $display("FAIL A MID lamp X at tick=%0d", tick_i);
                errors = errors + 1;
            end
            if (af_auth_A !== (POLICY_PIN ? af_lock_A : NEW_GEAR[ADDR_W:0])) begin
                $display("FAIL A authority mismatch MID tick=%0d auth=%0d lock=%0d policy=%0s",
                         tick_i, af_auth_A, af_lock_A, policy_name);
                errors = errors + 1;
            end
            mid_vec[tick_i] = af_A;
            check_B_fixed("MID", tick_i);
            if (tick_i < MID_TICKS - 1) begin
                @(posedge clk); #1;
            end
        end

        // ------------------------------------------------------------------
        // 改回旧阈 14 -> 12；水位仍停 13。两档都必须干净回到亮且不抖。
        // ------------------------------------------------------------------
        switch_A(OLD_GEAR[ADDR_W:0], 2);
        back_first = af_A;
        for (tick_i = 0; tick_i < BACK_TICKS; tick_i = tick_i + 1) begin
            record_A("BACK", tick_i);
            record_B("BACK", tick_i);
            if (af_A !== 1'b1) begin
                $display("FAIL A BACK should be on tick=%0d af=%b eff=%0d",
                         tick_i, af_A, af_auth_A);
                errors = errors + 1;
            end
            if (af_auth_A !== OLD_GEAR[ADDR_W:0]) begin
                $display("FAIL A BACK authority not old gear tick=%0d auth=%0d",
                         tick_i, af_auth_A);
                errors = errors + 1;
            end
            if (tick_i > 0 && af_A !== back_first[0]) begin
                $display("FAIL A BACK lamp jitter tick=%0d first=%b now=%b",
                         tick_i, back_first[0], af_A);
                errors = errors + 1;
            end
            back_vec[tick_i] = af_A;
            check_B_fixed("BACK", tick_i);
            if (tick_i < BACK_TICKS - 1) begin
                @(posedge clk); #1;
            end
        end

        // ------------------------------------------------------------------
        // 额外来回跳档：任何一拍都不许出现 X / 无纪律跳变。
        // ------------------------------------------------------------------
        switch_A(NEW_GEAR[ADDR_W:0], 3);
        for (tick_i = 0; tick_i < SWEEP_TICKS; tick_i = tick_i + 1) begin
            record_A("SWEEP_HI", tick_i);
            record_B("SWEEP_HI", tick_i);
            if (af_A !== (POLICY_PIN ? 1'b1 : 1'b0)) begin
                $display("FAIL A SWEEP_HI policy=%0s tick=%0d af=%b", policy_name, tick_i, af_A);
                errors = errors + 1;
            end
            sweep_hi_vec[tick_i] = af_A;
            check_B_fixed("SWEEP_HI", tick_i);
            if (tick_i < SWEEP_TICKS - 1) begin
                @(posedge clk); #1;
            end
        end

        switch_A(OLD_GEAR[ADDR_W:0], 4);
        for (tick_i = 0; tick_i < SWEEP_TICKS; tick_i = tick_i + 1) begin
            record_A("SWEEP_LO", tick_i);
            record_B("SWEEP_LO", tick_i);
            if (af_A !== 1'b1) begin
                $display("FAIL A SWEEP_LO should be on tick=%0d af=%b", tick_i, af_A);
                errors = errors + 1;
            end
            sweep_lo_vec[tick_i] = af_A;
            check_B_fixed("SWEEP_LO", tick_i);
            if (tick_i < SWEEP_TICKS - 1) begin
                @(posedge clk); #1;
            end
        end

        $display("THRESH_MID_VEC policy=%0s vec=%b", policy_name, mid_vec);
        $display("THRESH_BACK_VEC policy=%0s vec=%b", policy_name, back_vec);
        $display("THRESH_SWEEP_VEC policy=%0s hi=%b lo=%b", policy_name, sweep_hi_vec, sweep_lo_vec);
        $display("THRESH_EDGES count=%0d", edge_cnt);

        if (errors == 0 && edge_cnt == 4) begin
            $display("THRESH_POLICY_PASS policy=%0s old=%0d new=%0d mid_level=%0d mid_ticks=%0d mid_vec=%b back_vec=%b errors=0",
                     policy_name, OLD_GEAR, NEW_GEAR, MID_LEVEL, MID_TICKS, mid_vec, back_vec);
        end else begin
            $display("THRESH_POLICY_FAIL policy=%0s errors=%0d edge_cnt=%0d",
                     policy_name, errors, edge_cnt);
        end
        $display("THRESH_TB_DONE policy=%0s", policy_name);
        $finish;
    end
endmodule
