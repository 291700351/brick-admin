// Code scaffolded by goctl. Safe to edit.
// goctl 1.9.2
//
// 本模板已接入 xresp：框架内部错误（404/405、超时、熔断、限流、参数解析）也走统一响应体。

package main

import (
	"flag"
	"net/http"

	"healthz/internal/config"
	"healthz/internal/handler"
	"healthz/internal/svc"

	"github.com/zeromicro/go-zero/core/conf"
	"github.com/zeromicro/go-zero/rest"

	"github.com/291700351/brick-go/pkg/xerr"
	"github.com/291700351/brick-go/pkg/xhttp"
	"github.com/291700351/brick-go/pkg/xresp"
	"github.com/zeromicro/go-zero/core/logx"
	"github.com/zeromicro/go-zero/rest/httpx"
)

var configFile = flag.String("f", "etc/healthz-api.yaml", "the config file")

func main() {
	flag.Parse()

	var c config.Config
	conf.MustLoad(*configFile, &c)

	server := rest.MustNewServer(c.RestConf,
		// 路由没命中时 go-zero 默认吐纯文本 404，前端无法按 code 分支，
		// 这里换成统一响应体。NotFoundHandler 在 server.Use 中间件之前执行，
		// 所以要单独包 requestId 中间件。
		rest.WithNotFoundHandler(xhttp.RequestId()(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			xresp.Fail(w, r, xerr.WithStatus(xerr.CodeNotFound, http.StatusNotFound, "接口不存在"))
		}))),
	)
	defer server.Stop()
	server.Use(xhttp.RequestId())

	// 兜住框架自己产生的 error，保证响应体与业务接口同构
	httpx.SetErrorHandlerCtx(xresp.ErrorHandlerCtx)

	ctx := svc.NewServiceContext(c)
	handler.RegisterHandlers(server, ctx)

	// 走 logx，别用 fmt.Printf：服务日志要能带 requestId / 分级，也省掉 IDE 的 unhandled error 告警。
	logx.Infof("Starting server at %s:%d...", c.Host, c.Port)
	server.Start()
}
