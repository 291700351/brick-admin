// Code scaffolded by goctl. Safe to edit.
// goctl {{.version}}
//
// 本模板已接入 xresp：成功/失败都走统一响应体 {code,msg,data,requestId}。
// “解析 → new logic → 调方法 → 写响应”整条链路在 pkg/xhttp.Bind*，
// handler 只剩一条 return，避免每个接口复制一份骨架。

package {{.PkgName}}

import (
	"net/http"

	"{{.projectPkg}}/internal/logic{{if ne .LogicName "logic"}}/{{.LogicName}}{{end}}"
	"{{.projectPkg}}/internal/svc"

	"github.com/291700351/brick-go/pkg/xhttp"
)

{{if .HasDoc}}{{.Doc}}{{end}}
func {{.HandlerName}}(svcCtx *svc.ServiceContext) http.HandlerFunc {
	return {{if .HasRequest}}{{if .HasResp}}xhttp.BindJSON(svcCtx, {{.LogicName}}.New{{.LogicType}}, (*{{.LogicName}}.{{.LogicType}}).{{.Call}}){{else}}xhttp.BindNoResp(svcCtx, {{.LogicName}}.New{{.LogicType}}, (*{{.LogicName}}.{{.LogicType}}).{{.Call}}){{end}}{{else}}{{if .HasResp}}xhttp.BindGet(svcCtx, {{.LogicName}}.New{{.LogicType}}, (*{{.LogicName}}.{{.LogicType}}).{{.Call}}){{else}}xhttp.BindEmptyNoResp(svcCtx, {{.LogicName}}.New{{.LogicType}}, (*{{.LogicName}}.{{.LogicType}}).{{.Call}}){{end}}{{end}}
}
