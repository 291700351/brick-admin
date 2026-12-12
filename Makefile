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

.PHONY: help all build vet lint vuln work-check fmt tidy test clean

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

# ---- 其他 ---------------------------------------------------------------------
# 1. 更具 .api文件生成 api/rpc 代码：brick new-api.sh
health:
	goctl api go \
 	--api protocol/apis/healthz/healthz.api \
 	--dir ./apps/healthz \
 	--style=go_zero \
 	--home=./template

admin/rpc:
	goctl rpc protoc \
 	protocol/rpc/admin/v1/admin.proto \
 	--go_out=./pkg \
 	--go_opt=paths=source_relative \
 	--go-grpc_out=./pkg \
 	--go-grpc_opt=paths=source_relative \
 	--zrpc_out=./apps/admin/rpc \
 	--style=go_zero \
 	--home=./template
admin/api:
	goctl api go \
 	--api protocol/apis/admin/v1/admin.api \
 	--dir ./apps/admin/api \
 	--style=go_zero \
 	--home=./template