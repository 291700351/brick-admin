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

.PHONY: help all build vet lint vuln work-check fmt tidy test clean gen gen-check proto admin/api health

help:
	@echo "make all      # 所有模块 build + vet"
	@echo "make build    # 逐个模块 go build ./..."
	@echo "make vet      # 逐个模块 go vet ./..."
	@echo "make lint     # 逐个模块 staticcheck（首次自动装到 bin/）"
	@echo "make vuln     # 逐个模块 govulncheck（首次自动装到 bin/）"
	@echo "make fmt      # gofmt -w 全仓 .go"
	@echo "make tidy     # 逐个模块 go mod tidy（拉 brick pkg 依赖）"
	@echo "make test     # 逐个模块 go test"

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
# 契约（.proto / .api）与生成物都住在 pkg/protocol，它是一个独立的 Go module：
#
#   pkg/protocol/            module protocol，只 require grpc + protobuf
#     apis/admin/v1/*.api
#     rpc/admin/v1/admin.proto + admin.pb.go + admin_grpc.pb.go（package adminv1）
#
# 为什么单独成模块：pb 里带着 grpc 的 client 接口（adminv1.AdminClient），
# 任何服务要调 admin-rpc，require protocol 就够了。pb 若留在 rpc 模块里，
# 调用方会被迫引入 casbin / gorm / go-zero 整棵依赖树。
#
# goctl 生成有两条硬约束，违反了就会生成 "rpc/Users/IceLee/.../pb" 这种畸形 import：
#
#   1. --zrpc_out 必须指向契约模块根目录。goctl 拼 import 是这么算的
#      （rpc/generator/mkdir.go）：filepath.Join(modulePath, TrimPrefix(pbDir, moduleRoot))，
#      modulePath 取 --zrpc_out 所属 module 的名字（protocol），不是 --module 参数。
#
#   2. 必须在 proto 所在目录执行。--go_opt=paths=source_relative 按
#      "proto 相对当前工作目录的路径" 铺输出，在仓库根跑会多套一层目录。
#
# --client-only：只生成 pb + client 包装，不生成 main/server/logic/svc。
# 生成完把 adminrpc/ 删掉——那层包装 import 了 zrpc，留着会把 go-zero（k8s/etcd/otel）
# 拉进契约模块的 go.mod，等于绕回"引整个 rpc 模块"。
#
# 代价：rpc 的 internal/server/admin_server.go 从此是手写文件（goctl 不再生成）。
# 加一个 rpc 方法 = server 里 4 行转发 + logic 实现。
ROOTDIR       := $(CURDIR)
ADMIN_RPC_DIR := $(ROOTDIR)/apps/admin/rpc
ADMIN_API_DIR := $(ROOTDIR)/apps/admin/api
CONTRACT_DIR  := $(ROOTDIR)/pkg/protocol

# 一条命令生成全部代码
gen: proto admin/api health

# 自检：生成物不许带畸形 import、不许把 go-zero 依赖带进契约模块
gen-check:
	@bad=$$(grep -rnE '"(rpc|api|protocol)/(Users|home|private|var|opt|tmp|root)/' \
		--include='*.go' apps pkg 2>/dev/null || true); \
	if [ -n "$$bad" ]; then \
		echo "生成物里有畸形 import（pb 目录跑出 --zrpc_out 模块了？）："; \
		echo "$$bad"; exit 1; \
	fi
	@if [ -d $(CONTRACT_DIR)/adminrpc ] || [ -d $(CONTRACT_DIR)/admin ]; then \
		echo "goctl 的客户端包装层 $(CONTRACT_DIR)/adminrpc 又出现了"; \
		echo "删掉：它 import zrpc，会把 go-zero 整棵依赖拉进契约模块"; exit 1; \
	fi
	@if [ -d $(ADMIN_RPC_DIR)/pb ]; then \
		echo "rpc 模块里又出现了 pb/ —— 契约必须只在 pkg/protocol"; exit 1; \
	fi
	@dep=$$(cd $(CONTRACT_DIR) && go list -deps ./... 2>/dev/null \
		| grep -E 'zeromicro/go-zero|casbin|gorm' || true); \
	if [ -n "$$dep" ]; then \
		echo "契约模块被拽进了业务依赖（只允许 grpc + protobuf）："; echo "$$dep"; exit 1; \
	fi
	@echo "gen-check: ok"

<<<<<<< HEAD
# 生成物目录一并删掉再重生成，避免旧 pb 残留（goctl 对已存在文件是跳过，不是覆盖）
# 生成完顺手删掉 admin/：那是 goctl 的客户端包装层，命名不受控（包名被绑成 service 名），
# api 直接用 pb.NewAdminClient 就行，多这一层只会多一个"这到底是客户端还是服务"的疑问。
admin/rpc:
	rm -rf $(ADMIN_RPC_DIR)/pb $(ADMIN_RPC_DIR)/admin $(ADMIN_RPC_DIR)/internal/server
	cd protocol/rpc/admin/v1 && goctl rpc protoc admin.proto \
		--go_out=$(ADMIN_RPC_DIR)/pb \
		--go_opt=paths=source_relative \
		--go-grpc_out=$(ADMIN_RPC_DIR)/pb \
		--go-grpc_opt=paths=source_relative \
		--zrpc_out=$(ADMIN_RPC_DIR) \
=======
# 契约生成：pb 直接落在 pkg/protocol/rpc/admin/v1，package adminv1
# 先删目录再生成：goctl 对已存在的文件是跳过，不是覆盖，残留会比没生成更难查
proto:
	rm -rf $(CONTRACT_DIR)/rpc/admin/v1/*.pb.go
	cd $(CONTRACT_DIR)/rpc/admin/v1 && goctl rpc protoc admin.proto \
		--client-only \
		--go_out=$(CONTRACT_DIR)/rpc/admin/v1 --go_opt=paths=source_relative \
		--go-grpc_out=$(CONTRACT_DIR)/rpc/admin/v1 --go-grpc_opt=paths=source_relative \
		--zrpc_out=$(CONTRACT_DIR) \
>>>>>>> refactor(protocol): 契约独立成 pkg/protocol 模块，包名 adminv1
		--style=go_zero \
		--home=$(ROOTDIR)/template
	@rm -rf $(CONTRACT_DIR)/adminrpc $(CONTRACT_DIR)/admin
	@cd $(CONTRACT_DIR) && go build ./... && echo "protocol build ok"
	@$(MAKE) --no-print-directory gen-check

# api 生成会重写 internal/types/types.go 和 internal/handler/routes.go，
# 这两个文件里手写的改动（比如 jwtRoutes）重跑前先确认一遍
admin/api:
	goctl api go \
		--api $(CONTRACT_DIR)/apis/admin/v1/admin.api \
		--dir $(ADMIN_API_DIR) \
		--style=go_zero \
		--home=$(ROOTDIR)/template

health:
	goctl api go \
		--api $(CONTRACT_DIR)/apis/healthz/healthz.api \
		--dir $(ROOTDIR)/apps/healthz \
		--style=go_zero \
		--home=$(ROOTDIR)/template
