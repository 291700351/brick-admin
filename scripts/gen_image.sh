#!/bin/sh
# 生成并构建 apps/<服务>/<类型> 的镜像。Makefile 只负责发现服务、把名字传进来。
#
# 为什么逻辑不在 Makefile 里：几段 for / if / { ... } 混着反斜杠续行，make 自己跑没问题，
# 但 IDE 的 Makefile 解析器会报一堆 "('(', chars or '{' expected" / "'m' unexpected"。
# 挪进脚本，Makefile 只剩一行调用，两边都干净。
#
# 用法：scripts/gen_image.sh <服务>-<类型>        例如 admin-api
# 环境：IMAGE_PREFIX（默认 brick-admin）、IMAGE_TAG（默认 dev）
#
# 三条规矩，每条都踩过：
#   1. goctl 的 CreateIfNotExist 遇到已存在的 Dockerfile 直接报 "already exist"，不是覆盖，
#      所以每次都要先删。
#   2. 构建上下文只能是仓库根：goctl 只认 go.mod 不认 go.work，在模块目录构建会丢掉
#      go.work 里的同仓模块。它打印的 "run docker build in dir: apps/x/y" 是错的。
#   3. --exe / --port 必须传：不传二进制就叫 main 文件名（和 ENTRYPOINT 对不上），
#      EXPOSE 也不会渲染。
#
# 只依赖 POSIX sh + awk + tr（macOS 自带），不用 GNU 的 xargs -r 之类。

set -eu

name=${1:?用法: scripts/gen_image.sh <服务>-<类型>}
prefix=${IMAGE_PREFIX:-brick-admin}
tag=${IMAGE_TAG:-dev}

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$root"

# 1) 名字 -> 目录。发现规则和 Makefile 一致：apps/*/*/go.mod，名字 = 路径里的 / 换成 -
dir=
for gm in apps/*/*/go.mod; do
	[ -f "$gm" ] || continue
	rel=${gm#apps/}          # admin/api
	rel=${rel%/go.mod}
	[ "$(printf '%s' "$rel" | tr '/' '-')" = "$name" ] && dir=apps/$rel
done
if [ -z "$dir" ]; then
	echo "没有 $name 这个服务，可选：" >&2
	for gm in apps/*/*/go.mod; do
		[ -f "$gm" ] || continue
		rel=${gm#apps/}
		printf '%s ' "$(printf '%s' "${rel%/go.mod}" | tr '/' '-')" >&2
	done
	echo >&2
	exit 1
fi

svc=${dir#apps/}
svc=${svc%%/*}
kind=${dir##*/}
tpl=template/$kind

# 2) 模板按类型走：新增第三种类型（不是 api/rpc）时先 cp -r template/api template/<类型>
if [ ! -f "$tpl/docker/docker.tpl" ]; then
	echo "缺模板 $tpl/docker/docker.tpl（类型 $kind 还没模板），先 cp -r template/api $tpl" >&2
	exit 1
fi

# 3) 入口：package main 放在模块根，取第一个
main=$(cd "$dir" && grep -l '^package main' ./*.go 2>/dev/null | head -1 || true)
if [ -z "$main" ]; then
	echo "$dir 里没有 package main" >&2
	exit 1
fi

# 4) 配置：<服务>-<类型>.yaml -> <服务>.yaml -> etc 下第一个。
#    不能直接取第一个：rpc 的 etc 里可能还留着 admin2.yaml 这种残留。
cfg=
for c in "$svc-$kind.yaml" "$svc.yaml"; do
	if [ -f "$dir/etc/$c" ]; then
		cfg=$c
		break
	fi
done
if [ -z "$cfg" ]; then
	first=$(ls "$dir"/etc/*.yaml 2>/dev/null | head -1 || true)
	[ -n "$first" ] && cfg=$(basename "$first")
fi
if [ -z "$cfg" ]; then
	echo "$dir/etc 里没有 yaml" >&2
	exit 1
fi

# 5) 端口：api 在 Port，rpc 在 ListenOn 的末段（0.0.0.0:8080）；读不到就是 0，不渲染 EXPOSE
port=$(awk -F': *' '/^(Port|ListenOn):/{print $NF; exit}' "$dir/etc/$cfg" | tr -d ' \r')
[ -n "$port" ] || port=0

printf '%-24s dir=%-18s cfg=%-18s port=%s\n' "$name" "$dir" "$cfg" "$port"

# 6) 渲染 Dockerfile：先删，goctl 只创建不覆盖
rm -f "$dir/Dockerfile"
(cd "$dir" && goctl docker \
	--go "$(basename "$main")" \
	--home "$root/$tpl" \
	--exe "$name" \
	-tz Asia/Shanghai \
	--port "$port")

# 7) 构建：上下文是仓库根，服务位置和配置文件靠 build-arg 进模板
docker build \
	--build-arg SVC_DIR="$dir" \
	--build-arg SVC_CFG="$cfg" \
	-f "$root/$dir/Dockerfile" \
	-t "$prefix/$name:$tag" \
	"$root"