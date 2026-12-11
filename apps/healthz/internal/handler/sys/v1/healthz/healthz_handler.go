// Code scaffolded by goctl. Safe to edit.
// goctl 1.9.2

package healthz

import (
	"net/http"

	"healthz/internal/logic/sys/v1/healthz"
	"healthz/internal/svc"

	"github.com/291700351/brick-go/pkg/xresp"
)

func HealthzHandler(svcCtx *svc.ServiceContext) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		l := healthz.NewHealthzLogic(r.Context(), svcCtx)
		resp, err := l.Healthz()
		xresp.ErrorHandlerCtx(r.Context(), err)
		if err != nil {
			xresp.Fail(w, r, err)
		} else {
			xresp.Ok(w, r, resp)
		}
	}
}
