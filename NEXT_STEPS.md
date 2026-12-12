# 后续开发步骤

路线：`admin-api`（HTTP + JWT + 协议转换，不连库）→ `admin-rpc`（唯一连库进程，业务 + casbin）→ Flutter。
每步都带一条验收命令，跑通了再进下一步。

## 现在到哪了（已实测）

- rpc：`Login`（bcrypt 校验 + 统一错误码）、`CheckPerm`（casbin，策略存 `casbin_rule`）
- api：`POST /auth/login` 打通 api → rpc → sqlite → 签发 JWT；`/auth/me`、`/auth/menus` 已注册路由，logic 还是 `// todo`
- 数据：`t_admin`（种子账号 `admin / 123456`）、`casbin_rule`
- 两进程本地跑通：

```bash
# 终端 1
cd apps/admin/rpc && go run . -f etc/admin.yaml
# 终端 2
cd apps/admin/api && go run . -f etc/admin-api.yaml
# 终端 3
TOKEN=$(curl -s -X POST http://127.0.0.1:8888/sys/v1/admin/auth/login \
  -H 'Content-Type: application/json' -d '{"username":"admin","password":"123456"}' \
  | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["token"])')
curl -s http://127.0.0.1:8888/sys/v1/admin/auth/me -H "Authorization: Bearer $TOKEN"
```

## Day 3 — 菜单、角色落表

菜单字段按 Flutter 端要什么就存什么，别存前端用不上的东西。

`apps/admin/rpc/internal/model/menu.go`：

```go
type Menu struct {
	xdao.SnowflakeModel

	ParentId  int64  `gorm:"index;not null;default:0"`
	Type      int8   `gorm:"not null;default:1"` // 1 目录 2 菜单 3 按钮
	Name      string `gorm:"size:64;not null"`   // 前端路由 name，唯一
	Title     string `gorm:"size:64;not null"`   // 显示名
	Path      string `gorm:"size:128"`           // 前端路由 path
	Icon      string `gorm:"size:64"`            // 存 icon key，不存 svg
	Perm      string `gorm:"size:64"`            // system:user:save
	Sort      int    `gorm:"not null;default:0"`
	Hidden    bool
	KeepAlive bool
}

func (Menu) TableName() string { return "t_menu" }
```

再加 `role.go`（`t_role`）、`admin_role.go`（`t_admin_role`：admin_id + role_id 联合唯一）。
迁移加到 `tools/migrate`，种子加到 `internal/bootstrap`（幂等：先查再插）。

验收：

```bash
cd apps/admin/rpc && go run ./tools/migrate && go run .
sqlite3 admin.db ".tables"            # 应出现 t_menu / t_role / t_admin_role
sqlite3 admin.db "select count(*) from t_menu;"
```

## Day 4 — rpc 出菜单树

- proto 加 `Menus(MenusReq) returns (MenusResp)`、`MenusReq{int64 userId}`
- logic：一次查出用户可见菜单 → 内存组树，**不要**按 parent 逐层递归查库
- 重新生成统一走 `make admin/rpc`，它会重建 `pb/`、`adminrpc/`、`internal/server/` 并自动跑 `gen-check`；
  不要手敲 goctl 命令，pb 目录一离开 rpc 模块就会生成 `rpc/Users/...` 这种畸形 import

验收（`Mode: dev` 才有反射）：

```bash
grpcurl -plaintext -d '{"userId":1}' 127.0.0.1:8080 admin.Admin_Rpc/Menus
```

## Day 5 — api 侧 /me、/menus

- `MeLogic`：`xctx.UserID(l.ctx)` → rpc 取 user/perms/menus，一次组装返回
- `MenusLogic`：直接转 rpc `Menus`
- 两个都是"查一次 rpc + 拼结构"，不要在 api 里再查库

验收：带 token 返回非空 `menus`；不带 token 401。

## Day 6 — 用户 CRUD

- 打开 `protocol/apis/admin/v1/admin.api` 里 user 那段注释 → 重新生成（只新增 handler/logic，已有文件不会覆盖）
- rpc 补 `UserPage / UserUpsert / UserDelete / UserRoles / GrantUserRoles`
- 所有对外 ID 一律字符串（雪花 19 位超过 2^53，Flutter Web 会丢精度），`types` 里已经是 `string`

验收：新建用户 → 列表能查到 → 删除返回 `{"ok":true}`；用新用户登录失败（还没设密码逻辑就先验 400）。

## Day 7 — 角色 CRUD + 授权写 casbin

- rpc 补 `RoleList / RoleUpsert / RoleDelete / RolePerms / GrantRolePerms`
- 授权落库：`role:` 前缀防串号，改完 `SavePolicy` 让策略持久化
- 权限码约定 `system:<资源>:<动作>`，菜单表里的 `Perm` 与之一一对应

验收：给角色 grant `system:user:list`，重新登录该角色的用户，login 返回的 `perms` 里能看见。

## Day 8 — api 鉴权中间件（fail-closed）

- `internal/authz/routes.go`：手写 `method + path → 权限码` 注册表
- `internal/middleware/authz.go`：JWT 之后跑，调 `rpc.CheckPerm`；**没登记的路由直接 403**

验收：viewer 角色调 `DELETE /roles/:id` 得 403；把注册表里那条注释掉，admin 也 403——证明是白名单不是黑名单。

## Day 9 — Flutter 起步

- 页面：`/login`、`/shell`（左侧菜单 + 内容区）
- 登录存 token → 进 shell 先请求 `/auth/me` → 用 `menus` 动态渲染菜单，用 `perms` 控制按钮
- 网络层 dio 拦截器：401 跳登录，`code != 0` 统一弹错

验收：`flutter run -d chrome`，用 admin 登录能进 shell，菜单来自接口而不是写死。

## Day 10 — 收尾

- Makefile 的 `build` 各模块出 `apps/*/*/bin`
- nginx 反代 `/sys/v1/admin` → `127.0.0.1:8888`（rpc 8080 不对外）
- 备份：`sqlite3 admin.db ".backup 'backup-$(date +%F).db'"`
- `JwtAuth.AccessSecret` 换成随机串（现在是 `CHANGE_ME_jwt_secret`，启动会打 error 日志）

## 已知欠账

1. `apps/admin/api/go.mod` 仍只有 `module api` + `require protocol`，业务依赖（brick、go-zero）靠 `go.work` 的并集解析；要发布/`GOWORK=off` 就 `make tidy` 一次，把 require 补齐。
2. ~~proto service 名 `Admin_Rpc` 带下划线~~ 已改 `Admin`，生成 `AdminClient` / `RegisterAdminServer`；goctl 的客户端包装层已整体删除，调用方直接用 `adminv1.NewAdminClient(cli.Conn())`。
3. 契约与生成物都在 `pkg/protocol`（module `protocol`）：proto 在 `pkg/protocol/rpc/admin/v1/admin.proto`，`.api` 在 `pkg/protocol/apis/`。原来的 `apis/admin/v1/admin.proto`（`brick new` 留下的 Ping 骨架）已删。
4. `apps/admin/rpc/internal/server/admin_server.go` 是手写文件了（`--client-only` 不再生成），新加 rpc 方法要自己补 4 行转发。