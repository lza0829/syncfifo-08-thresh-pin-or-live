#!/bin/sh
# Policy pack: thresh_live（直播）
# 以直播权威重走同一条改阈轨迹：改侧口后下一拍起将满灯跟新阈值。
# 产物：data/runs/thresh_live.log / thresh_live.vcd
set -e
PACK_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
ROOT="$(CDPATH= cd -- "$PACK_DIR/../../.." && pwd)"
exec sh "$ROOT/scripts/run_thresh.sh" live
