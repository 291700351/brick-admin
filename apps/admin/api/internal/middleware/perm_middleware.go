// Code scaffolded by goctl. Safe to edit.
// goctl 1.11.0

package middleware

import (
	rpc "admin_rpc_server/protocol/admin"
	"net/http"

	"github.com/291700351/brick-go/pkg/xctx"
	"github.com/291700351/brick-go/pkg/xerr"
	"github.com/291700351/brick-go/pkg/xresp"
)

type PermMiddleware struct {
	adminClient rpc.AdminClient
}

func NewPermMiddleware(
	adminClient rpc.AdminClient,
) *PermMiddleware {
	return &PermMiddleware{
		adminClient: adminClient,
	}
}

func (m *PermMiddleware) Handle(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		uid := xctx.UserID(r.Context())
		if uid <= 0 {
			xresp.Fail(
				w, r,
				xerr.ErrUnauthorized,
			)
			return
		}

		req := &rpc.CheckPermReq{
			UserId: uid,
			//Perm:   string(m.code),
		}
		resp, err := m.adminClient.CheckPerm(r.Context(), req)
		if err != nil {
			xresp.Fail(w, r, err)
			return
		}
		if !resp.GetAllowed() {
			xresp.Fail(
				w, r,
				xerr.ErrForbidden,
			)
			return
		}
		next(w, r)
	}
}
