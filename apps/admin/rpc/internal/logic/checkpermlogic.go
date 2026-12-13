package logic

import (
	"context"

	"admin_rpc_server/internal/svc"
	"admin_rpc_server/protocol/admin"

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
	// todo: add your logic here and delete this line

	return &rpc.CheckPermResp{}, nil
}
