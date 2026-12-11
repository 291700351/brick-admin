// Code scaffolded by goctl. Safe to edit.

package logic

import (
	"context"
	pb "protocol/rpc/admin/v1"
	"rpc/internal/repo"

	"rpc/internal/svc"

	"github.com/291700351/brick-go/pkg/xerr"
	"github.com/zeromicro/go-zero/core/logx"
	"golang.org/x/crypto/bcrypt"
)

type LoginLogic struct {
	ctx    context.Context
	svcCtx *svc.ServiceContext
	logx.Logger
}

func NewLoginLogic(ctx context.Context, svcCtx *svc.ServiceContext) *LoginLogic {
	return &LoginLogic{
		ctx:    ctx,
		svcCtx: svcCtx,
		Logger: logx.WithContext(ctx),
	}
}

// Login 登录：校验账号密码，返回身份与权限码。
func (l *LoginLogic) Login(in *pb.LoginReq) (*pb.LoginResp, error) {

	if in.GetUsername() == "" || in.GetPassword() == "" {
		return nil, xerr.New(xerr.CodeParamMissing, "用户名或密码不能为空")
	}
	value, err := repo.NewAdminRepo(l.ctx).
		FindByUsername(in.GetUsername())
	if err != nil {
		return nil, xerr.New(xerr.CodeInvalidCred, "查询用户失败")
	}
	if value == nil {
		return nil, xerr.ErrInvalidCred
	}

	if err := bcrypt.CompareHashAndPassword(
		[]byte(value.Password),
		[]byte(in.GetPassword()),
	); err != nil {
		return nil, xerr.ErrInvalidCred
	}

	return &pb.LoginResp{
		User: &pb.User{
			Id:       value.Id,
			Username: value.Username,
			Nickname: value.Nickname,
			//Roles:    value.Roles,
		},
	}, nil
}
