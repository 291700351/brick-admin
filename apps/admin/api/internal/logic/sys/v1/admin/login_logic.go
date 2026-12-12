// Code scaffolded by goctl. Safe to edit.
// goctl 1.9.2

package admin

import (
	"context"

	"api/internal/svc"
	"api/internal/types"

	adminv1 "protocol/rpc/admin/v1"

	"github.com/291700351/brick-go/pkg/xerr"
	"github.com/zeromicro/go-zero/core/logx"
)

type LoginLogic struct {
	logx.Logger
	ctx    context.Context
	svcCtx *svc.ServiceContext
}

func NewLoginLogic(ctx context.Context, svcCtx *svc.ServiceContext) *LoginLogic {
	return &LoginLogic{
		Logger: logx.WithContext(ctx),
		ctx:    ctx,
		svcCtx: svcCtx,
	}
}

// Login：api 不查库、也不碰密码。校验账号密码是 rpc 的事，
// api 只管三件：转发 → 把错误码透出 → 签 token。
func (l *LoginLogic) Login(req *types.LoginReq) (resp *types.LoginResp, err error) {
	// 入参必须用 adminv1.LoginReq（protobuf 生成的类型），不能用 types.LoginReq：
	// 两个包各自声明了一份结构体，字段一样但类型不同，Go 不做隐式转换。
	r, err := l.svcCtx.AdminClient.Login(l.ctx, &adminv1.LoginReq{
		Username: req.Username,
		Password: req.Password,
	})
	// 跨进程的错误已经由客户端拦截器还原成 *xerr.Error（码在 status message 里），
	// 直接 return 就能保住 20002/20004 这些业务码，前端不用再猜。
	if err != nil {
		return nil, err
	}
	if r.User == nil {
		return nil, xerr.New(xerr.CodeInvalidCred, "用户名或密码错误")
	}

	// token 里只放 userId 和角色标签，不放权限码：
	// 权限随时可能被改，塞进 token 就要等过期才生效。
	role := ""
	if r.User.IsSuper {
		role = "super"
	} else if len(r.User.Roles) > 0 {
		role = r.User.Roles[0]
	}

	token, err := l.svcCtx.JWT.Generate(r.User.Id, role)
	if err != nil {
		return nil, xerr.WithCause(xerr.ErrInternal, err)
	}

	return &types.LoginResp{
		Token:    token,
		ExpireIn: int64(l.svcCtx.JWT.Expire().Seconds()),
	}, nil
}
