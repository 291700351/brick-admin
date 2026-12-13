// Code scaffolded by goctl. Safe to edit.
//
// 本模板已接入 xrpc：服务端统一把 xerr 转成 gRPC status、panic 兜成 Internal、
// requestId 写进 ctx；DB 懒连接，只做计算/转发的服务不配 Dsn 也不会连库。

package main

import (
	"admin_rpc_server/internal/authz"
	"admin_rpc_server/internal/bootstrap"
	"admin_rpc_server/internal/query"
	"context"
	"flag"

	"admin_rpc_server/internal/config"
	"admin_rpc_server/internal/server"
	"admin_rpc_server/internal/svc"
	"admin_rpc_server/protocol/admin"

	"github.com/291700351/brick-go/pkg/xdao"
	"github.com/291700351/brick-go/pkg/xrpc"
	"github.com/zeromicro/go-zero/core/conf"
	"github.com/zeromicro/go-zero/core/logx"
	"github.com/zeromicro/go-zero/core/service"
	"github.com/zeromicro/go-zero/zrpc"
	"google.golang.org/grpc"
	"google.golang.org/grpc/reflection"
)

var configFile = flag.String("f", "etc/admin.yaml", "the config file")

func main() {
	flag.Parse()

	var c config.Config
	conf.MustLoad(*configFile, &c)

	// 与 api 模板同一套 xdao.Config 字段。Init 只登记配置不连库：
	// 只做计算/转发的 rpc 不配 Dsn 也能启动，真用到 DAO 时才连接。
	xdao.Init(c.DB)
	query.SetDefault(xdao.Default())
	//初始化 authz
	if _, err := authz.Init(xdao.Default()); err != nil {
		panic(err)
	}
	// 初始化数据库表：表不存在就建表，表存在就不动。只在本服务启动时做一次。
	if err := bootstrap.Init(context.Background()); err != nil {
		panic(err)
	}

	ctx := svc.NewServiceContext(c)

	s := zrpc.MustNewServer(c.RpcServerConf, func(grpcServer *grpc.Server) {
		rpc.RegisterAdminServer(grpcServer, server.NewAdminServer(ctx))
		if c.Mode == service.DevMode || c.Mode == service.TestMode {
			reflection.Register(grpcServer)
		}
	})
	// 必须在 Start 之前加：业务错误、panic、requestId 都在这里统一。
	s.AddUnaryInterceptors(xrpc.UnaryServerInterceptor())
	defer s.Stop()

	logx.Infof("Starting rpc server at %s...", c.ListenOn)
	s.Start()
}
