#!/usr/bin/env bash
# 新建一个 rpc 服务：goctl 出骨架，pb 归 pkg/protocol，源码契约留在 protocol/。
#
#   ./scripts/new-rpc.sh user 8081
#
# 前提：protocol/rpc/<域>/v1/<域>.proto 已写好，package 是 <域>.v1
# 在仓库根执行（make new/rpc NAME=user 会调它）。goctl 1.9+ 均可。
set -euo pipefail

NAME=${1:?用法: scripts/new-rpc.sh <域> [端口]}
PORT=${2:-8081}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
RPC_DIR=$ROOT/apps/$NAME/rpc
PROTO_DIR=$ROOT/protocol/rpc/$NAME/v1
PROTO=$PROTO_DIR/$NAME.proto
OUT_DIR=$ROOT/pkg/protocol/rpc/$NAME/v1
PKG=${NAME}v1

cd "$ROOT"

[ -f "$PROTO" ] || { echo "缺契约：$PROTO（package 应为 $NAME.v1）"; exit 1; }
[ -e "$RPC_DIR" ] && { echo "$RPC_DIR 已存在，先删掉或换个名字"; exit 1; }
command -v goctl >/dev/null || { echo "PATH 里没有 goctl"; exit 1; }

# 1) 建模块。模块名不能叫 rpc —— go.work 里已经有一个 module rpc 了
mkdir -p "$RPC_DIR"
( cd "$RPC_DIR" && go mod init "${NAME}rpc" >/dev/null )

# 2) goctl 出骨架。它有两个限制，所以喂一份临时契约：
#    a. pb 必须在 --zrpc_out 的模块里，否则拼畸形 import；这里先让 pb 落在模块内
#    b. 它拿 proto 的 package 当文件名，package user.v1 会生成 user.v1.go / user.v1.yaml
#    临时契约：package 去掉版本后缀、go_package 指向模块内的 pb。用完即弃。
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
sed -e "s|^option go_package.*|option go_package = \"${NAME}rpc/pb\";|" \
    -e "s|^package .*;|package ${NAME};|" "$PROTO" > "$TMP/$NAME.proto"

( cd "$TMP" && goctl rpc protoc "$NAME.proto" \
    --go_out="$RPC_DIR/pb" --go_opt=paths=source_relative \
    --go-grpc_out="$RPC_DIR/pb" --go-grpc_opt=paths=source_relative \
    --zrpc_out="$RPC_DIR" --style=go_zero --home="$ROOT/template" )

# 3) 丢掉临时 pb 和 goctl 的客户端包装层
#    pb 归 pkg/protocol；包装层 import zrpc，留着会把 go-zero 拖进契约模块
rm -rf "$RPC_DIR/pb" "$RPC_DIR/$NAME" "$RPC_DIR/${NAME}client"

# 4) 骨架里的 import 改成契约模块。包名由 go_package 后缀决定，正好是 <域>v1，不用别名
while IFS= read -r f; do
  sed -i "s|\"${NAME}rpc/pb\"|\"protocol/rpc/$NAME/v1\"|" "$f"
  sed -i "s/\bpb\./${PKG}./g" "$f"
done < <(grep -rl "\"${NAME}rpc/pb\"" "$RPC_DIR" --include='*.go')

# 5) 引契约模块：dotless 模块名必须配 replace，否则 GOWORK=off 报 missing dot
printf '\nrequire protocol v0.0.0\n\nreplace protocol => ../../../pkg/protocol\n' >> "$RPC_DIR/go.mod"

# 6) etc：对齐 admin 的写法（Etcd 默认注释掉，Sqlite WAL）
cat > "$RPC_DIR/etc/$NAME.yaml" <<YAML
Name: $NAME.rpc
ListenOn: 0.0.0.0:$PORT
Mode: dev

Log:
  ServiceName: "${NAME}_rpc"
  Encoding: plain

#Etcd:
#  Hosts:
#    - 127.0.0.1:2379
#  Key: $NAME.rpc

# Dsn 留空则不连库。字段就是 xdao.Config（与 api 模板同一份），时间要带单位。

DB:
  Driver: sqlite
  Dsn: "file:$NAME.db?_pragma=busy_timeout(5000)&_pragma=journal_mode(WAL)"
  MaxOpenConns: 100
  MaxIdleConns: 20
  ConnMaxLifetime: 1h
  ConnMaxIdleTime: 30m
  LogLevel: info
  SlowThreshold: 200ms
YAML

# 7) 契约 pb 落到 pkg/protocol（与 make proto 同一套命令）
mkdir -p "$OUT_DIR"
( cd "$PROTO_DIR" && rm -f "$OUT_DIR"/*.pb.go && protoc \
    --go_out="$OUT_DIR" --go_opt=paths=source_relative \
    --go-grpc_out="$OUT_DIR" --go-grpc_opt=paths=source_relative "$NAME.proto" )

# 8) 进 workspace、补依赖
go work use "./apps/$NAME/rpc" >/dev/null
( cd "$RPC_DIR" && GOWORK=off go mod tidy >/dev/null )

echo "✓ apps/$NAME/rpc 已生成，端口 $PORT"
echo "  下一步：写 internal/logic/*_logic.go，然后 make all"
