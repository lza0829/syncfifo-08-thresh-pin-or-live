# 纹深（syncfifo）

同步队列器件观测台：波形仿真通过 ∧ 综合无锁存器 ∧ 读写对拍与满空灯位一致。

## 目录

- `rtl/` 器件与参数头（存储体、指针、灯位、顶层；将满侧口运行时可改档）
- `tb/` 主激励 + 水位刻度激励 + 改阈权威双档轨迹
- `scripts/` 仿真 / 综合 / 刻度 / 改阈双档 / 权威翻面脚本
- `harness/` 合取门禁、日志解析与 `thresh_gate.py` 双档裁决
- `harness/policies/thresh_live/`、`thresh_pin/` 灯位权威策略包（含 `policy.json` 与 `run.sh`）
- `backend/` 控制面（只回摘要字段）
- `frontend/` 中文观测页（含“改阈权威”页）
- `data/fixtures/` 水位真值与用例名
- `data/runs/` 运行日志、VCD 波形（挂载卷）

## 起栈

```bash
docker compose up -d --build
```

- 观测页 http://127.0.0.1:9800
- 控制面 http://127.0.0.1:14800/api/health

## 将满侧口改阈权威（live / pin）

同一条轨迹：旧阈 12 冲将满 → 运行中把将满侧口改到 14 → 水位停在两阈之间 13（停 8 拍）→ 改回 12；
另设乙队列（独立实例、侧口全程固定 12）核对不串动。

- **thresh_live（直播，默认）**：改侧口后下一拍起将满灯跟新阈值，中段向量 `00000000`（全灭）。
- **thresh_pin（钉锁）**：只认上电/复位当时捕获的 12 档，侧口后续跳变不跟，中段向量 `11111111`（全亮）。
- 两档中段逐拍相反；改回旧阈后两档均稳定回亮不抖；改沿在日志 `THRESH_EDGE` 与 VCD 的 `af_edge_A/af_thresh_A` 上可标；两种配置综合均无锁存。

```bash
scripts/run_thresh_both.sh          # 双档重走 + 逐拍对调裁决 -> data/runs/thresh_swap.log
scripts/run_thresh.sh live          # 只跑直播档
scripts/run_thresh.sh pin           # 只跑钉锁档（编译 -DTHRESH_POLICY_PIN）
scripts/flip_thresh_policy.sh pin   # 翻面：写 harness/policies/ACTIVE 并重走该档
```

## 导航

器件一览 · 波形节选 · 读写对拍 · 满空灯位 · 水位刻度 · 改阈权威 · 综合体检 · 合取总评 · 对照说明

## 范围约定

改阈权威只决定“将满灯采用哪一版阈值”；将满回落粘灯、接受未入体水位记账属于另外的题，不在本门禁内并题。
