# 本项目由 brick new 生成：这里只有业务代码。
# 基础库（xdao / xhttp / xresp / xerr ...）是已发布的 Go module，
# 各服务的 go.mod 里 require 它们，不复制源码。
#
# 没有代码生成：api/rpc 用 goctl + template/，repo/dao 手写（xdao.DB(ctx)）。
#
# 自动发现所有模块：new-api.sh 建完服务之后不用回来改这里。
# 根目录的 go.mod（module brick_admin）只是占位，没有代码、也不在 go.work 的 use 列表里，
# 逐个模块跑 `go build ./...` 时它必然报 "does not contain modules listed in go.work"，
# 所以这里排掉根目录，只遍历真正装了服务的模块。
MODULES := $(shell find . -name go.mod -not -path './.git/*' -not -path './go.mod' \
	| sed -e 's|/go.mod$$||' -e 's|^\./||' | sort)

# ---- lint ---------------------------------------------------------------------
# 不要直接信任 PATH 里的 staticcheck：老版本（用 go1.22 编的）读不了新工具链的导出数据，
# 会刷一屏 "unsupported version: 5" / "Staticcheck was built with go1.22.6"。
# 这里固定版本、装到项目 bin/ 下，并用 go.work 声明的 toolchain 编译，第一次 make lint 自动装。
# 想换版本：改 STATICCHECK_VERSION 后先 rm bin/staticcheck（文件存在就不会重装）。
STATICCHECK_VERSION ?= v0.8.2
LOCALBIN            ?= $(CURDIR)/bin
STATICCHECK         ?= $(LOCALBIN)/staticcheck
GO_TOOLCHAIN        ?= go$(shell awk '/^go /{print $$2; exit}' go.work 2>/dev/null)
LINT_GOTOOLCHAIN    ?= $(if $(GO_TOOLCHAIN),GOTOOLCHAIN=$(GO_TOOLCHAIN),)

$(STATICCHECK):
	@mkdir -p $(LOCALBIN)
	@printf "install staticcheck %s (%s)\n" "$(STATICCHECK_VERSION)" "$(if $(GO_TOOLCHAIN),$(GO_TOOLCHAIN),local toolchain)"
	@$(LINT_GOTOOLCHAIN) GOBIN=$(LOCALBIN) go install honnef.co/go/tools/cmd/staticcheck@$(STATICCHECK_VERSION)

# ---- 依赖漏洞扫描 -------------------------------------------------------------
# govulncheck 走 Go 官方漏洞库（可执行性分析），和 IDE 里 Mend/Qodana 的名单不总一致：
# 它只报"真的能被执行到"的漏洞，噪音小。模块级扫描（-scan=module）连没调用的依赖一起看，
# 适合当升级清单用。
GOVULNCHECK_VERSION ?= v1.10.0
GOVULNCHECK         ?= $(LOCALBIN)/govulncheck

$(GOVULNCHECK):
	@mkdir -p $(LOCALBIN)
	@printf "install govulncheck %s (%s)\n" "$(GOVULNCHECK_VERSION)" "$(if $(GO_TOOLCHAIN),$(GO_TOOLCHAIN),local toolchain)"
	@$(LINT_GOTOOLCHAIN) GOBIN=$(LOCALBIN) go install golang.org/x/vuln/cmd/govulncheck@$(GOVULNCHECK_VERSION)

# ---- go.work 自检 -------------------------------------------------------------
# go.work 里列了不存在的模块（删了服务目录却没 dropuse 就会这样）时，所有 go 命令都会失败，
# 而且每个模块报的错还不一样。这里先统一查一遍，给出能直接抄的修复命令。
work-check:
	@missing=$$(go work edit -json 2>/dev/null | sed -n 's/.*"DiskPath": *"\([^"]*\)".*/\1/p' \
		| while read -r p; do [ -f "$$p/go.mod" ] || printf '%s\n' "$$p"; done); \
	if [ -n "$$missing" ]; then \
		echo "go.work 引用了不存在的模块："; echo "$$missing" | sed 's/^/  /'; \
		echo "修复：恢复目录，或 go work edit -dropuse <上面的路径>（可写多个）"; \
		exit 1; \
	fi

.PHONY: help all build vet lint vuln work-check fmt tidy test clean gen gen-check admin/rpc admin/api health http image image-only

help:
	@echo "make all      # 所有模块 build + vet"
	@echo "make build    # 逐个模块 go build ./..."
	@echo "make vet      # 逐个模块 go vet ./..."
	@echo "make lint     # 逐个模块 staticcheck（首次自动装到 bin/）"
	@echo "make vuln     # 逐个模块 govulncheck（首次自动装到 bin/）"
	@echo "make fmt      # gofmt -w 全仓 .go"
	@echo "make tidy     # 逐个模块 go mod tidy（拉 brick pkg 依赖）"
	@echo "make test     # 逐个模块 go test"
	@echo "make http     # 按 protocol/ 模块生成 .http（已存在的跳过），HTTP_OUT / HTTP_FORCE 可控"
	@echo "make image    # 为 apps/*/* 每个服务生成 Dockerfile 并构建镜像（需要 docker）"
	@echo "make image/admin-api  # 只构建一个服务"
	@echo "make gen      # 重跑 goctl 生成 api / rpc 代码"

all: work-check build vet

build:
	@set -e; for d in $(MODULES); do \
		printf "build %-24s" $$d; \
		if ( cd "$$d" && go build ./... ); then echo " ok"; \
		else echo " failed"; exit 1; fi; \
	done

vet:
	@set -e; for d in $(MODULES); do \
		printf "vet   %-24s" $$d; \
		if ( cd "$$d" && go vet ./... ); then echo " ok"; \
		else echo " failed"; exit 1; fi; \
	done

vuln: work-check $(GOVULNCHECK)
	@set -e; for d in $(MODULES); do printf "vuln  %-18s" $$d; \
		( cd $$d && GOWORK=off $(GOVULNCHECK) -scan=module ) >/tmp/govuln.$$$$ 2>&1 \
		&& { if grep -q "Vulnerability #" /tmp/govuln.$$$$; then echo " 有漏洞"; cat /tmp/govuln.$$$$; rm -f /tmp/govuln.$$$$; exit 1; fi; echo " ok"; } \
		|| { echo " 扫描失败"; cat /tmp/govuln.$$$$ 2>/dev/null; rm -f /tmp/govuln.$$$$; exit 1; }; \
		rm -f /tmp/govuln.$$$$; done

lint: work-check $(STATICCHECK)
	@set -e; for d in $(MODULES); do \
		printf "lint  %-18s" $$d; \
		if ( cd "$$d" && $(STATICCHECK) ./... ); then echo " ok"; \
		else echo " failed"; exit 1; fi; \
	done

fmt:
	@gofmt -w $$(find . -name '*.go' -not -path './.git/*')
	@echo "gofmt done"

tidy:
	@set -e; for d in $(MODULES); do \
		printf "tidy  %-24s" $$d; \
		if ( cd "$$d" && GOWORK=off go mod tidy ); then echo " ok"; \
		else echo " failed"; exit 1; fi; \
	done

test:
	@set -e; for d in $(MODULES); do ( cd $$d && go test ./... ); done

clean:
	@rm -rf bin apps/*/*/bin

# ---- 代码生成 -----------------------------------------------------------------
# 生成命令有两条硬约束，违反了就会生成 "rpc/Users/IceLee/.../pb" 这种畸形 import：
#
#   1. pb 输出目录必须在 --zrpc_out 模块目录里面的某个位置。
#      goctl 拼 client 里 pb 的 import 时是这么算的（rpc/generator/mkdir.go）：
#          filepath.Join(modulePath, strings.TrimPrefix(pbDir, moduleRoot))
#      pb 落在模块外面时 TrimPrefix 失配，pbDir 还是绝对路径，
#      Join 之后就变成 "模块名 + 绝对路径"。所以 pb 放 apps/admin/rpc/pb，
#      不放 pkg/protocol —— 那是另一个 module，goctl 拼不出相对路径。
#      （消费方 import "rpc/pb" 就行，pb 跟着 rpc 模块走也是 brick 的约定。）
#
#   2. 必须在 proto 所在目录执行。
#      --go_opt=paths=source_relative 是按"proto 相对当前工作目录的路径"铺开输出的：
#      在仓库根跑，输出会变成 pb/protocol/rpc/admin/v1/admin.pb.go 这种嵌套结构。
#
# 另外 --style 是 go_zero（下划线命名），写成 gozero 会生成 pinghandler.go 这种连写文件名。
#
# 会覆盖的文件只有 pb/、admin/、internal/server/ 这三处生成物；
# admin.go（main）、internal/logic、internal/svc、etc 都是手写的，重跑不会被动。
ROOTDIR       := $(CURDIR)

# 镜像名和标签可在命令行覆盖：make image IMAGE_PREFIX=registry.example.com/brick IMAGE_TAG=v1
IMAGE_PREFIX ?= brick-admin
IMAGE_TAG    ?= dev

# 一条命令生成全部服务代码
gen: admin/api admin/rpc http

# 畸形 import 自检：生成物里出现绝对路径片段就报错，别等 go build 才发现
gen-check:
	@bad=$$(grep -rnE '"(rpc|api)/(Users|home|private|var|opt|tmp|root)/' \
		--include='*.go' apps pkg 2>/dev/null || true); \
	if [ -n "$$bad" ]; then \
		echo "生成物里有畸形 import（pb 目录跑到 rpc 模块外面了？）："; \
		echo "$$bad"; exit 1; \
	fi
	@echo "gen-check: ok"
	@if [ -d apps/admin/rpc/admin ]; then \
		echo "goctl 又生成了客户端包装层 apps/admin/rpc/admin（package admin / type Admin，读不出是客户端）"; \
		echo "删掉即可：调用方直接用 pb.NewAdminClient(cli.Conn()) 和 pb.AdminClient"; \
		exit 1; \
	fi
	@stale=$$(grep -rn '"rpc/admin"' --include='*.go' apps 2>/dev/null || true); \
	if [ -n "$$stale" ]; then \
		echo "还有代码在 import 包装层 rpc/admin，改成 pb rpc/pb："; \
		echo "$$stale"; exit 1; \
	fi

# 生成物目录一并删掉再重生成，避免旧 pb 残留（goctl 对已存在文件是跳过，不是覆盖）
# 生成完顺手删掉 admin/：那是 goctl 的客户端包装层，命名不受控（包名被绑成 service 名），
# api 直接用 pb.NewAdminClient 就行，多这一层只会多一个"这到底是客户端还是服务"的疑问。
admin/rpc:
	goctl rpc protoc \
		protocol/admin/admin.proto \
		--go_out=apps/admin/rpc \
		--go_opt=paths=source_relative \
		--go-grpc_out=apps/admin/rpc \
		--go-grpc_opt=paths=source_relative \
		--zrpc_out=apps/admin/rpc \
		--client=false \
		--module=admin_rpc_server \
		--style=go_zero \
		--home=./template \

	@$(MAKE) --no-print-directory gen-check

# api 生成会重写 internal/types/types.go 和 internal/handler/routes.go，
# 这两个文件里手写的改动（比如 jwtRoutes）重跑前先确认一遍
admin/api:
	goctl api go \
		--api $(ROOTDIR)/protocol/admin/v1/admin.api \
		--dir $(ROOTDIR)/apps/admin/api \
		--style=go_zero \
		--home=$(ROOTDIR)/template

health:
	goctl api go \
		--api $(ROOTDIR)/protocol/healthz/healthz.api \
		--dir $(ROOTDIR)/apps/healthz/api \
		--style=go_zero \
		--home=$(ROOTDIR)/template



# ---- .http 请求集 -------------------------------------------------------------
# 契约是唯一事实源：protocol/<模块>/ 下同时有 .api（REST）和 .proto（gRPC）。
# 每个模块产两份：<模块>.http（REST，走 api）和 <模块>.rpc.http（gRPC，直连 rpc）。
# 分成两份是因为 GRPC 请求行不是所有 IDE 版本都认，混在一起会让整份文件解析失败、
# 连 REST 都跑不了。
# 改完接口重跑一次，别在 .http 里手改（下次 make http 会整份覆盖）。
# 解析规则在 scripts/gen_http.pl 顶部，只依赖 core perl（macOS 自带），不额外装东西。
#
# 输出目录可改：make http HTTP_OUT=docs/http（默认仓库根）。
# 只想重跑一个模块：make http/admin。
HTTP_OUT ?= .
# 模块名 = protocol/ 下的一级目录（只匹配目录；notdir 对尾部带 / 的路径会返回空，
# 所以先 patsubst 去掉斜杠再取名字），新增模块不用回来改这里。
HTTP_MODULES := $(sort $(notdir $(patsubst %/,%,$(wildcard protocol/*/))))

http: $(addprefix http/,$(HTTP_MODULES))

# 已存在的 .http 不覆盖：里面的 @token 是手填的，重生成一次就白填了。
# 契约改了要重生成，就删掉那个文件，或者显式 make http HTTP_FORCE=1。
HTTP_FORCE ?=

http/%:
	@srcs=$$(find protocol/$* \( -name '*.api' -o -name '*.proto' \) | sort); \
	if [ -z "$$srcs" ]; then echo "跳过 protocol/$*：没有 .api / .proto"; exit 0; fi; \
	if [ -z "$(HTTP_FORCE)" ] && { [ -f "$(HTTP_OUT)/$*.http" ] || [ -f "$(HTTP_OUT)/$*.rpc.http" ]; }; then \
		echo "跳过 $(HTTP_OUT)/$*.http（已存在；要重生成：rm 掉它或 make http/$* HTTP_FORCE=1）"; exit 0; \
	fi; \
	perl scripts/gen_http.pl --out "$(HTTP_OUT)/$*.http" $$srcs

# ---- 镜像 ---------------------------------------------------------------------
# apps/<服务>/<类型>/ 下有 go.mod 就算一个镜像，新加服务不用回来改 Makefile：
#   make image             # 全部
#   make image/admin-api   # 单个（服务名-类型）
# Dockerfile 依然不手写：由 goctl docker 渲染 template/<类型>/docker/docker.tpl 得到。
# 三条规矩，每条都踩过：
#   1. 生成前必须删旧 Dockerfile。goctl 的 CreateIfNotExist 遇到已存在文件直接报
#      "xxx already exist"，不是覆盖；删了才会重新渲染。
#   2. 构建上下文只能是仓库根。goctl 打印的 "run docker build in dir: apps/x/y" 是错的——
#      它只认 go.mod 不认 go.work，在模块目录构建会丢掉 go.work 里的同仓模块。
#   3. --exe / --port 必须传：不传二进制就叫 main 文件名（和 ENTRYPOINT 对不上），EXPOSE 也不渲染。
# 服务路径不进模板：goctl 的 .GoRelPath 是"相对模块根"（恒为 .），模板拿不到 apps/x/y，
# 所以路径走 build-arg（SVC_DIR / SVC_CFG），一份模板对所有服务通用。
APP_MODULES := $(patsubst apps/%/go.mod,%,$(wildcard apps/*/*/go.mod))
IMAGE_NAMES := $(subst /,-,$(APP_MODULES))

image:
	@set -e; for n in $(IMAGE_NAMES); do $(MAKE) --no-print-directory -s image-only SVC=$$n; done

image/%:
	@$(MAKE) --no-print-directory -s image-only SVC=$*

# 一条命令干完：查目录 -> 找 main -> 定配置 -> 生成 Dockerfile -> 构建。
# 只在 image-only 里实现一次，image 和 image/<名字> 都走它，改规则不用改两处。
image-only:
	@set -e; \
	 : "$(SVC)"; \
	 dir=""; svc=""; kind=""; \
	 for m in $(APP_MODULES); do \
	   [ "$$(echo $$m | tr '/' '-')" = "$(SVC)" ] && { dir=apps/$$m; svc=$${m%%/*}; kind=$${m##*/}; }; \
	 done; \
	 [ -n "$$dir" ] || { echo "没有 $(SVC) 这个服务，可选：$(IMAGE_NAMES)"; exit 1; }; \
	 tpl=$(ROOTDIR)/template/$$kind; \
	 [ -f $$tpl/docker/docker.tpl ] || { echo "缺模板 $$tpl/docker/docker.tpl（类型 $$kind 还没模板）"; exit 1; }; \
	 cd $(ROOTDIR)/$$dir; \
	 main=$$(grep -l '^package main' *.go | head -1); \
	 [ -n "$$main" ] || { echo "$$dir 里没有 package main"; exit 1; }; \
	 cfg=""; \
	 for c in $$svc-$$kind.yaml $$svc.yaml; do [ -f etc/$$c ] && { cfg=$$c; break; }; done; \
	 [ -n "$$cfg" ] || cfg=$$(ls etc/*.yaml 2>/dev/null | head -1 | xargs -r basename); \
	 [ -n "$$cfg" ] || { echo "$$dir/etc 里没有 yaml"; exit 1; }; \
	 port=$$(awk -F': *' '/^(Port|ListenOn):/{print $$NF; exit}' etc/$$cfg | tr -d ' \r'); \
	 [ -n "$$port" ] || port=0; \
	 rm -f Dockerfile; \
	 printf '%-24s dir=%-18s cfg=%-18s port=%s\n' "$(SVC)" "$$dir" "$$cfg" "$$port"; \
	 goctl docker --go $$main --home $$tpl --exe $(SVC) -tz Asia/Shanghai --port $$port; \
	 docker build \
	   --build-arg SVC_DIR=$$dir \
	   --build-arg SVC_CFG=$$cfg \
	   -f $(ROOTDIR)/$$dir/Dockerfile \
	   -t $(IMAGE_PREFIX)/$(SVC):$(IMAGE_TAG) $(ROOTDIR)
