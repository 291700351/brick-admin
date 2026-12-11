// Code scaffolded by goctl. Safe to edit.
// goctl {{.version}}

package {{.PkgName}}

import (
	"bytes"
	{{if .HasRequest}}"encoding/json"{{end}}
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	{{.ImportPackages}}
)

{{if .HasDoc}}{{.Doc}}{{end}}
func Test{{.HandlerName}}(t *testing.T) {
	c := config.Config{}
	// handler 只把 svcCtx 透传给 logic，这里不连库：直接给个带 Config 的空壳
	svcCtx := &svc.ServiceContext{Config: c}

	tests := []struct {
		name       string
		reqBody    interface{}
		wantStatus int
		wantCode   string // 断言响应体里的业务码，格式统一由 xresp 保证
	}{
		{{if .HasRequest}}{
			name:       "invalid request body",
			reqBody:    "invalid",
			wantStatus: http.StatusBadRequest,
			wantCode:   `"code":10001`,
		},
		{{end}}		{
			name: "success",
			{{if .HasRequest}}reqBody: types.{{.RequestType}}{
				// TODO: 填上必填字段
			},
			{{end}}wantStatus: http.StatusOK,
			wantCode:   `"code":0`,
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			var reqBody []byte
			{{if .HasRequest}}var err error
			reqBody, err = json.Marshal(tt.reqBody)
			require.NoError(t, err){{end}}
			req, err := http.NewRequest("POST", "/ut", bytes.NewBuffer(reqBody))
			require.NoError(t, err)
			req.Header.Set("Content-Type", "application/json")

			rr := httptest.NewRecorder()
			{{.HandlerName}}(svcCtx).ServeHTTP(rr, req)
			t.Log(rr.Body.String())
			assert.Equal(t, tt.wantStatus, rr.Code)
			assert.Contains(t, rr.Body.String(), tt.wantCode)
		})
	}
}
