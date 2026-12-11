// Code scaffolded by goctl. Safe to edit.
// goctl 1.9.2

package healthz

import (
	"context"

	"healthz/internal/svc"
	"healthz/internal/types"

	"github.com/zeromicro/go-zero/core/logx"
)

type CheckHealthzLogic struct {
	logx.Logger
	ctx    context.Context
	svcCtx *svc.ServiceContext
}

func NewCheckHealthzLogic(ctx context.Context, svcCtx *svc.ServiceContext) *CheckHealthzLogic {
	return &CheckHealthzLogic{
		Logger: logx.WithContext(ctx),
		ctx:    ctx,
		svcCtx: svcCtx,
	}
}

func (l *CheckHealthzLogic) CheckHealthz() (resp *types.HealthzResp, err error) {
	return &types.HealthzResp{
		Status: "ok",
	}, nil
}
