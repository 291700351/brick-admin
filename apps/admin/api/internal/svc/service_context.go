// Code scaffolded by goctl. Safe to edit.
// goctl 1.9.2
//
// 本模板已接入 brick：这里只登记 xdao 配置（懒连接，启动不建连接）；
// repo 手写在 internal/repo、只吃 ctx（事务与多库路由都从 ctx 走），跟 ServiceContext 无关，
// 所以本文件不放任何 DB 字段或仓储方法。
// 依赖 goctl >= 1.8 提供的 projectPkg 模板变量；低版本渲染会报 "map has no entry for key"。

package svc

import (
	"strings"
	"time"

	"api/internal/config"

	adminv1 "protocol/rpc/admin/v1"

	"github.com/291700351/brick-go/pkg/xdao"
	"github.com/291700351/brick-go/pkg/xhttp"
	"github.com/291700351/brick-go/pkg/xjwt"
	"github.com/291700351/brick-go/pkg/xrpc"
	"github.com/zeromicro/go-zero/core/logx"
	"github.com/zeromicro/go-zero/rest"
	"github.com/zeromicro/go-zero/zrpc"
)

// ServiceContext 全局依赖容器：只放长生命周期的东西（连接、配置、中间件）。
// 请求级的东西（dao、repo、事务）一律按 ctx 现取，不落到字段上——字段缓存会串请求。
type ServiceContext struct {
	Config config.Config

	// JWTAuth 校验 Authorization 头，并把 userId / role 写进 ctx：
	// logic 里 xctx.UserID(l.ctx)、xctx.Role(l.ctx) 直接取，不用再解一遍 token。
	// 只有 api 里声明 jwt: JwtAuth 的路由组会挂它。
	JWTAuth rest.Middleware

	// JWT 签发 token 用；校验在 JWTAuth 中间件里做，两者共用同一个 Manager 的密钥与有效期。
	JWT *xjwt.Manager

	// AdminClient 是 admin rpc 的客户端。直接用 pb 生成的那个类型，不套 goctl 的
	// 客户端包装层：那层的包名被绑成 service 名、导出名也叫 Admin，看不出是客户端。
	// 现在读作 adminv1.AdminClient ——pb 里带 Client 后缀的类型就是「可以被调用的那端」。
	AdminClient adminv1.AdminClient
}

func NewServiceContext(c config.Config) *ServiceContext {
	// Init 只登记配置、不建立连接：纯转发 rpc 的服务不配 DB.Dsn 也能启动，
	// 第一次真正用到 xdao.DB(ctx) / RunTx 时才连库。
	// 多库场景用 xdao.Register(name, db) 登记命名池，再用 xdao.WithDB(ctx, name) 选库。
	xdao.Init(c.DB)

	// etc 里的 AccessSecret 是占位值（CHANGE_ME 开头）或为空时，启动就喊出来：
	// 空值会让所有 JWT 路由 401，占位值则等于公开密钥——两种都不该带到线上。
	if strings.HasPrefix(c.JwtAuth.AccessSecret, "CHANGE_ME") || c.JwtAuth.AccessSecret == "" {
		logx.Errorf("JwtAuth.AccessSecret 还是占位值/为空：占位值等于公开密钥，空值会让 JWT 路由全部 401，部署前务必替换")
	}

	jwtManager := xjwt.NewManager(xjwt.Config{
		Secret: c.JwtAuth.AccessSecret,
		Expire: int64(time.Duration(c.JwtAuth.AccessExpire) * time.Second),
	})

	cli := zrpc.MustNewClient(c.AdminRpc,
		zrpc.WithUnaryClientInterceptor(
			xrpc.UnaryClientInterceptor()),
	)

	return &ServiceContext{
		Config: c,

		JWTAuth:     xhttp.JWTAuth(jwtManager, xhttp.ClaimsToCtx),
		JWT:         jwtManager,
		AdminClient: adminv1.NewAdminClient(cli.Conn()),
	}
}
