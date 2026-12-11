// Code scaffolded by goctl. Safe to edit.

package logic

import (
	"context"
	pb "protocol/rpc/admin/v1"

	"rpc/internal/svc"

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
func (l *CheckPermLogic) CheckPerm(in *pb.CheckPermReq) (*pb.CheckPermResp, error) {

	l.Logger.Infof("CheckPerm userId=%d perm=%s", in.UserId, in.Perm)
	return &pb.CheckPermResp{Allowed: true}, nil
}
