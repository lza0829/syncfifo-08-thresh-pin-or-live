#!/bin/sh
# Policy pack: thresh_pin（钉锁）
# 以钉锁权威重走同一条改阈轨迹：灯只认上电/复位当时的旧阈值，侧口再跳不跟。
# 产物：data/runs/thresh_pin.log / thresh_pin.vcd
set -e
PACK_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
ROOT="$(CDPATH= cd -- "$PACK_DIR/../../.." && pwd)"
exec sh "$ROOT/scripts/run_thresh.sh" pin
