// Code scaffolded by goctl. Safe to edit.

package logic

import (
	"admin_rpc_server/internal/authz"
	"context"

	"admin_rpc_server/internal/svc"
	"admin_rpc_server/protocol/admin"

	"github.com/291700351/brick-go/pkg/xerr"
	"github.com/zeromicro/go-zero/core/logx"
)

type CheckPermLogic struct {
	ctx    context.Context
	svcCtx *svc.ServiceContext
	logx.Logger
}

func NewCheckPermLogic(ctx context.Context, svcCtx *svc.ServiceContext) *CheckPermLogic {
	return &CheckPermLogic{
		ctx:    ctx,
		svcCtx: svcCtx,
		Logger: logx.WithContext(ctx),
	}
}

// CheckPerm 权限校验：api 层中间件每个请求调一次，策略只在 rpc 里存一份
func (l *CheckPermLogic) CheckPerm(in *rpc.CheckPermReq) (*rpc.CheckPermResp, error) {

	l.Errorf("CheckPerm: userId=%d, perm=%s", in.UserId, in.Perm)

	if in.UserId <= 0 || in.Perm == "" {
		return nil, xerr.New(xerr.CodeParamMissing, "userId 和 perm 不能为空")
	}
	e := authz.Get()
	if e == nil {
		return nil, xerr.New(xerr.CodeInternal, "授权组件未初始化")
	}
	allowed, err := e.Enforce(authz.UserSubject(in.UserId), in.Perm)
	if err != nil {
		return nil, xerr.WithCause(xerr.ErrInternal, err)
	}
	return &rpc.CheckPermResp{Allowed: allowed}, nil

}
