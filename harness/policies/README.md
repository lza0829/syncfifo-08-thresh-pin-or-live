# 将满侧口权威策略包（thresh authority policies）

运行中把“将满侧口”改到另一档、水位停在新旧阈值之间时，将满灯听哪条权威，
由这里的两个策略包显式定义。同一条轨迹（旧阈 12 冲将满 → 侧口改到 14 →
水位停在两阈之间 13，停 8 拍 → 改回 12）在两档下各重走一遍，中段灯态
必须逐拍相反：

| 策略包 | 权威语义 | 编译选择 | 中段向量（水位 13） |
| --- | --- | --- | --- |
| `thresh_live/`（默认） | **直播**：侧口改完后下一拍起，将满灯跟新阈值 | 不带宏（或 `-DTHRESH_POLICY_LIVE`） | `00000000`（全灭，13 < 14） |
| `thresh_pin/` | **钉锁**：只认上电/复位当时生效的那一版阈值，侧口后续怎么跳都不跟，直到复位 | `-DTHRESH_POLICY_PIN`（别名 `-DTHRESH_PIN` / `-DAF_PIN_LOCK`） | `11111111`（全亮，权威仍是旧阈 12） |

## 翻面重走

```sh
# 双档都跑，并由 harness/thresh_gate.py 做逐拍对调裁决
scripts/run_thresh_both.sh

# 只跑某一档
scripts/run_thresh.sh live
scripts/run_thresh.sh pin

# 翻面：写入 ACTIVE 标记并用该档重走（run_thresh.sh 也认 THRESH_POLICY 环境变量）
scripts/flip_thresh_policy.sh pin
scripts/flip_thresh_policy.sh live
```

每个策略目录里的 `run.sh` 是该策略包的固定入口，等价于对应
`scripts/run_thresh.sh <policy>`；`policy.json` 是策略描述与期望向量。

## 产物与核对

- `data/runs/thresh_live.log` / `thresh_pin.log`：逐拍 `THRESH_SAMPLE`、
  改沿 `THRESH_EDGE`、横幅 `THRESH_POLICY_PASS`。
- `data/runs/thresh_live.vcd` / `thresh_pin.vcd`：波形，含 `af_thresh_A`
  （侧口档位）与 `af_edge_A`（改沿一拍脉冲），改侧口沿可在波形上标出。
- `data/runs/thresh_swap.log`：双档对调、改回不抖、乙队列隔离、沿标记的
  合取裁决；`python3 -m harness.thresh_gate` 可单独复跑。

约束：钉锁的捕获与改沿检测全部是时钟寄存器 + 组合比较，综合不产生锁存器
（见 `scripts/run_synth.sh` 的默认与 pin 两次体检）。本策略只决定“将满灯
用哪一版阈值”，不涉及将满回落粘灯，也不涉及未入体水位记账。
