// Code scaffolded by goctl. Safe to edit.
// goctl 1.11.0
//
// 本模板已接入 xresp：成功/失败都走统一响应体 {code,msg,data,requestId}。
// “解析 → new logic → 调方法 → 写响应”整条链路在 pkg/xhttp.Bind*，
// handler 只剩一条 return，避免每个接口复制一份骨架。

package admin

import (
	"net/http"

	"api/internal/logic/sys/v1/admin"
	"api/internal/svc"

	"github.com/291700351/brick-go/pkg/xhttp"
)

func LoginHandler(svcCtx *svc.ServiceContext) http.HandlerFunc {
	return xhttp.BindJSON(svcCtx, admin.NewLoginLogic, (*admin.LoginLogic).Login)
}
