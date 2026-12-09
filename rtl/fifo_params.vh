// Shared sizing for the synchronous queue stack.
`ifndef FIFO_PARAMS_VH
`define FIFO_PARAMS_VH
`define FIFO_DATA_W   8
`define FIFO_DEPTH    16
`define FIFO_ADDR_W   4
`define FIFO_AF_LEVEL 12
`define FIFO_AE_LEVEL 4

// ---------------------------------------------------------------------------
// 将满侧口（runtime almost-full side-port gear）灯位权威策略
//
//   thresh_live（直播，默认）：
//       侧口改到另一档之后，从下一拍起 almost_full 按当前 af_thresh 新档
//       比较，灯必须跟新阈值，不钉上电那一版。
//
//   thresh_pin（钉锁）：
//       只认上电 / 复位当时生效的那一版阈值（fifo_flags 内 af_pin_r 在
//       rst_n 有效期间捕获），之后侧口怎么跳，将满灯都不许跟，直到下次
//       复位。
//
// 编译期翻面（翻面后重走同一条改阈轨迹，中段灯态整段对调）：
//       iverilog -DTHRESH_POLICY_PIN ...   # 钉锁档
//       iverilog（不带宏）                  # 直播档（默认）
// 兼容别名宏：THRESH_PIN / AF_PIN_LOCK 同样选择钉锁。
// 测试台通过 `FIFO_AF_PIN_LOCK 读到同一选择，保证期望与 DUT 一致。
// ---------------------------------------------------------------------------
`ifdef THRESH_POLICY_PIN
  `define FIFO_AF_PIN_LOCK 1
`else
  `ifdef THRESH_PIN
    `define FIFO_AF_PIN_LOCK 1
  `else
    `ifdef AF_PIN_LOCK
      `define FIFO_AF_PIN_LOCK 1
    `else
      `define FIFO_AF_PIN_LOCK 0
    `endif
  `endif
`endif
`endif
