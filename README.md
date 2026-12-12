# brick-admin

由 `brick new` 生成，module 为 `github.com/291700351/brick-admin`。

## 这个仓库里有什么

只有业务侧的东西：构建脚本、goctl 模板、手写的 repo。建服务、生成 pb 都由 goctl 完成，
brick 只做骨架和依赖版本管理，**不做代码生成**。

**基础库不在这个仓库里。** `xdao` / `xhttp` / `xresp` / `xerr` 等是已发布的
Go module（`github.com/291700351/brick-go/pkg/...`），各服务在自己的 `go.mod` 里 require。
升级基础库就是 `go get ...@latest`，不用同步源码、也不用跟着上游 rebase。

```
brick-admin/
├── Makefile             build / vet / test / tidy
├── go.work               工作区，新建服务后 go work use ./apps/user/api
├── apis/                 .api / .proto 放这里（位置自由，goctl 直接读）
└── template/             goctl 模板（xresp / DB 懒连接 / 事务 / model 等）
```

## 建 api 服务

```bash
mkdir -p apps/user/api && cd apps/user/api
go mod init github.com/291700351/brick-admin/apps/user/api

cd ../../..
go work use ./apps/user/api      # 先登记，保证 goctl 读取到正确的 module path
cd apps/user/api

goctl api go --api ../../../apis/user/v1/user.api --dir . --home ../../../template --test

cd ../../..
brick deps apps/user/api        # 钉住 pkg 版本 + tidy
vi apps/user/api/internal/model/user.go
vi apps/user/api/internal/repo/user_repo.go    # 手写 repo（见下节）
make all
```

`--home` 必须指到本项目的 `template/`，否则用的是 goctl 自带模板（没有 xresp、DB、事务）。
goctl 对已存在文件不会覆盖（`exists, ignored generation`），要重生成先删文件。

## 建 rpc 服务

契约（proto + pb）统一放 `pkg/protocol`，它是一个独立 module，只 require grpc + protobuf。
业务服务只 require 契约，不 require 对方的 rpc 模块——否则调一次 user rpc 就要把
casbin / gorm / go-zero 整棵依赖树拖进自己的构建。

admin 这个服务的契约已经在了，照它的结构抄：

```
pkg/protocol/rpc/admin/v1/admin.proto     # 唯一事实源
pkg/protocol/rpc/admin/v1/admin.pb.go     # 生成物，package adminv1
pkg/protocol/rpc/admin/v1/admin_grpc.pb.go
```

生成命令在 Makefile 的 `proto` 目标里，关键三段：

```bash
cd pkg/protocol/rpc/admin/v1 && goctl rpc protoc admin.proto \
  --client-only \
  --go_out=$(CONTRACT_DIR)/rpc/admin/v1 --go_opt=paths=source_relative \
  --go-grpc_out=$(CONTRACT_DIR)/rpc/admin/v1 --go-grpc_opt=paths=source_relative \
  --zrpc_out=$(CONTRACT_DIR) --home=$(ROOTDIR)/template
rm -rf $(CONTRACT_DIR)/admin   # goctl 的客户端包装层会把 go-zero 拖进契约模块
```

`--zrpc_out` 指契约模块根目录（不是 `--module` 参数），goctl 才把 import 前缀算成 `protocol`；
`--client-only` 只出 pb，不出 main/server/logic。rpc 的 `internal/server/admin_server.go`
因此是手写文件：加一个方法 = 4 行转发 + logic 实现。

proto 里 `package <域>.v1;` + `option go_package = "protocol/rpc/<域>/v1;<域>v1";`，
生成出来的包名就是 `adminv1` / `userv1`——每个模块一个名字，调用点不用别名也分得清是哪个服务。

业务服务 `go.mod` 里引用契约：

```
require protocol v0.0.0
replace protocol => ../../../pkg/protocol
```

（`protocol` 是不带域名的模块名，单独 `require` 会被 go 判成 "missing dot"，
必须配 `replace` 指到本地目录；仓库内靠 `go.work` 也能解析，但 `make tidy` 是
`GOWORK=off` 跑的，少了 replace 就 tidy 不过。）
rpc 模板已对齐 api：`main` 挂 `xrpc.UnaryServerInterceptor()`（xerr → gRPC status、panic 兜底、
requestId 进 ctx），`internal/svc` 只放配置——DB 用 `xdao.Init` 登记成懒连接，
`Dsn` 留空就不连库，只做转发的服务不用配库。

业务错误直接 `return nil, xerr.New(xerr.CodeNotFound, "xxx 不存在")`。

## repo 手写，只吃 ctx

没有生成器，`internal/repo` 里就是普通 Go 代码：构造只吃 `ctx`，连接从 `xdao.DB(ctx)` 取。

```go
type UserRepo struct{ ctx context.Context }

func NewUserRepo(ctx context.Context) *UserRepo { return &UserRepo{ctx: ctx} }

func (r *UserRepo) FindById(id int64) (*model.User, error) {
    var u model.User
    if err := xdao.DB(r.ctx).First(&u, id).Error; err != nil {
        return nil, xdao.TranslateGormErr(err)   // ErrRecordNotFound / ErrConflict 自动归一
    }
    return &u, nil
}

func (r *UserRepo) List(status *int8, page, size int) ([]*model.User, int64, error) {
    q := xdao.DB(r.ctx).Model(&model.User{})
    if status != nil {
        q = q.Where("status = ?", *status)
    }
    var total int64
    if err := q.Count(&total).Error; err != nil {
        return nil, 0, xdao.TranslateGormErr(err)
    }
    var list []*model.User
    err := q.Order("id DESC").Offset((page - 1) * size).Limit(size).Find(&list).Error
    return list, total, xdao.TranslateGormErr(err)
}
```

事务：`xdao.RunTx(ctx, func(ctx context.Context) error { ... })`——回调里重新
`repo.NewUserRepo(ctx)` 构造的 repo 自动落到这个事务；外层已有事务会直接复用，不嵌套。
多库：`xdao.Register("order", db)` 登记，读请求用 `xdao.WithDB(ctx, "order")` 选库，
repo 一行都不用改。

几条约定：logic 里不出现 `*gorm.DB`；repo 不返回 gorm 原生错误（一律过
`xdao.TranslateGormErr`）；查询条件写在 repo，不在 logic 里拼。

## 版本与补全

```bash
brick version              # 用 go install ...@vX.Y.Z 装就显示 vX.Y.Z（本地 go build 显示 commit）
source <(brick completion bash)                     # bash
brick completion zsh > "${fpath[1]}/_brick"         # zsh
brick completion fish > ~/.config/fish/completions/brick.fish
```

## 依赖与代理

服务 `go.mod` 里出现的就是 brick 基础库的版本号；`make tidy` 逐个模块 tidy
（显式 `GOWORK=off`，因为 `go mod tidy` 不认 workspace）。

国内网络建议（`goproxy.cn` 对刚发布的版本经常还没索引，阿里云镜像能立刻拿到）：

```bash
go env -w GOPROXY=https://mirrors.aliyun.com/goproxy,https://goproxy.cn,direct
go env -w GONOSUMDB=github.com/291700351/*
```

如果 `make tidy` 报 `no matching versions for query "latest"`、或者 `xctx` 被解析回 `v0.1.1`
（旧 module path），跑一次 `brick deps`：它扫出各服务实际 import 的 brick 包、摘掉旧 require、
按识别到的版本重新 `go get` 并 tidy。
