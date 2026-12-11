// Code scaffolded by goctl. Safe to edit.
// goctl {{.version}}
//
// 集成测试：起真服务（真端口、真 svc），断言框架层错误和 requestId 都被统一处理。

package main

import (
	"fmt"
	"io"
	"net"
	"net/http"
	"testing"
	"time"

	"{{.projectPkg}}/internal/config"
	"{{.projectPkg}}/internal/handler"
	"{{.projectPkg}}/internal/svc"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"github.com/zeromicro/go-zero/core/conf"
	"github.com/zeromicro/go-zero/rest"
	"github.com/zeromicro/go-zero/rest/httpx"

	"github.com/291700351/brick-go/pkg/xerr"
	"github.com/291700351/brick-go/pkg/xhttp"
	"github.com/291700351/brick-go/pkg/xresp"
)

func TestServerIntegration(t *testing.T) {
	var c config.Config
	conf.MustLoad("etc/{{.serviceName}}.yaml", &c)

	// 先借一个空闲端口再还回去，避免和本地已起的服务撞车
	c.Host = "127.0.0.1"
	c.Port = freePort(t)
	c.JwtAuth.AccessSecret = "integration-test-secret"

	server := rest.MustNewServer(c.RestConf,
		rest.WithNotFoundHandler(xhttp.RequestId()(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			xresp.Fail(w, r, xerr.WithStatus(xerr.CodeNotFound, http.StatusNotFound, "接口不存在"))
		}))),
	)
	handler.RegisterHandlers(server, svc.NewServiceContext(c))
	server.Use(xhttp.RequestId())
	httpx.SetErrorHandlerCtx(xresp.ErrorHandlerCtx)
	go server.Start()
	defer server.Stop()

	base := fmt.Sprintf("http://%s:%d", c.Host, c.Port)
	waitReady(t, base)

	t.Run("未知路由也返回统一响应体", func(t *testing.T) {
		resp, err := http.Get(base + "/__not_exists__")
		require.NoError(t, err)
		defer resp.Body.Close()

		require.Equal(t, http.StatusNotFound, resp.StatusCode)
		assert.Equal(t, "application/json; charset=utf-8", resp.Header.Get("Content-Type"))
		assert.NotEmpty(t, resp.Header.Get(xresp.HeaderRequestId))

		body, err := io.ReadAll(resp.Body)
		require.NoError(t, err)
		assert.Contains(t, string(body), `"code":30001`)
		assert.Contains(t, string(body), `"msg"`)
		assert.Contains(t, string(body), `"requestId"`)
	})
}

func freePort(t *testing.T) int {
	t.Helper()
	l, err := net.Listen("tcp", "127.0.0.1:0")
	require.NoError(t, err)
	port := l.Addr().(*net.TCPAddr).Port
	require.NoError(t, l.Close())
	return port
}

func waitReady(t *testing.T, base string) {
	t.Helper()
	deadline := time.Now().Add(3 * time.Second)
	for time.Now().Before(deadline) {
		if resp, err := http.Get(base + "/__not_exists__"); err == nil {
			resp.Body.Close()
			return
		}
		time.Sleep(20 * time.Millisecond)
	}
	t.Fatalf("server not ready: %s", base)
}
