#!/usr/bin/env bash
# 新建一个 api 服务：goctl api go 出骨架，契约留在 protocol/apis/<域>/v1/。
#
#   ./scripts/new-api.sh medic 8889
#
# 前提：protocol/apis/<域>/v1/<域>.api 已写好
# 在仓库根执行（make new/api NAME=medic 会调它）。
set -euo pipefail

NAME=${1:?用法: scripts/new-api.sh <域> [端口]}
PORT=${2:-8889}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
API=$ROOT/protocol/apis/$NAME/v1/$NAME.api
API_DIR=$ROOT/apps/$NAME/api

cd "$ROOT"

[ -f "$API" ] || { echo "缺契约：$API"; exit 1; }
[ -e "$API_DIR" ] && { echo "$API_DIR 已存在，先删掉或换个名字"; exit 1; }
command -v goctl >/dev/null || { echo "PATH 里没有 goctl"; exit 1; }

mkdir -p "$API_DIR"

# 先把 go.mod 写好：goctl 会拿 --dir 的 basename 当模块名（这里就是 api），
# apps/admin/api 已经叫 module api，重名之后 go.work 装不下，goctl 自己就会报
# "module api appears multiple times in workspace"。预置唯一名字，goctl 见文件已存在会跳过。
printf 'module %sapi\n\ngo 1.27.5\n' "$NAME" > "$API_DIR/go.mod"

goctl api go \
  --api "$API" \
  --dir "$API_DIR" \
  --style=go_zero \
  --home "$ROOT/template"

# etc：名称和端口（模板默认 8888）
YAML=$API_DIR/etc/$NAME-api.yaml
if [ -f "$YAML" ]; then
  sed -i "s|^Name: .*|Name: $NAME-api|" "$YAML"
  sed -i "s|^Port: .*|Port: $PORT|" "$YAML"
fi

# goctl 会把新目录加进 go.work，这里再确认一次（幂等）
go work use "./apps/$NAME/api" >/dev/null
( cd "$API_DIR" && GOWORK=off go mod tidy >/dev/null 2>&1 || true )

echo "✓ apps/$NAME/api 已生成，端口 $PORT"
echo "  下一步：写 internal/logic/*_logic.go，然后 make all"
