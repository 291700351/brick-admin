// Code scaffolded by goctl. Safe to edit.
// goctl 1.9.2
//
// 本模板已接入 xresp：成功/失败都走统一响应体 {code,msg,data,requestId}。
// “解析 → new logic → 调方法 → 写响应”整条链路在 pkg/xhttp.Bind*，
// handler 只剩一条 return，避免每个接口复制一份骨架。

package healthz

import (
	"healthz/internal/logic/sys/v1/healthz"
	"net/http"

	"healthz/internal/svc"

	"github.com/291700351/brick-go/pkg/xhttp"
)

func CheckHealthzHandler(svcCtx *svc.ServiceContext) http.HandlerFunc {
	return xhttp.BindGet(svcCtx, healthz.NewCheckHealthzLogic, (*healthz.CheckHealthzLogic).CheckHealthz)
}
