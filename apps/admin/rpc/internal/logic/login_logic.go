// Code scaffolded by goctl. Safe to edit.

package logic

import (
	"admin_rpc_server/internal/repo"
	"context"

	"admin_rpc_server/internal/svc"
	"admin_rpc_server/protocol/admin"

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
func (l *LoginLogic) Login(in *rpc.LoginReq) (*rpc.LoginResp, error) {
	if in.GetUsername() == "" || in.GetPassword() == "" {
		return nil, xerr.New(xerr.CodeParamMissing, "用户名或密码不能为空")
	}
	value, err := repo.NewAdminRepo(l.ctx).
		FindByUsername(in.GetUsername())
	// 查库失败是基础设施问题，不能伪装成"密码错误"：用户会一直重试密码，
	// 而真正的故障（库没连上、表没建）在日志里。
	if err != nil {
		return nil, xerr.WithCause(xerr.ErrInternal, err)
	}
	// 用户不存在和密码错误必须返回同一个码、同一句话，
	// 否则接口就成了账号枚举器（拿字典跑一遍就能筛出哪些用户名存在）。
	if value == nil {
		return nil, xerr.New(xerr.CodeInvalidCred, "用户名或密码错误")
	}

	if err := bcrypt.CompareHashAndPassword(
		[]byte(value.Password),
		[]byte(in.GetPassword()),
	); err != nil {
		return nil, xerr.New(xerr.CodeInvalidCred, "用户名或密码错误")
	}

	return &rpc.LoginResp{
		Admin: &rpc.AdminInfo{
			Id:       value.Id,
			Username: value.Username,
			Nickname: value.Nickname,
			//Roles:    value.Roles,
		},
	}, nil
}
