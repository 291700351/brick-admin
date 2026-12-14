// Code scaffolded by goctl. Safe to edit.
// goctl 1.11.0

package admin

import (
	rpc "admin_rpc_server/protocol/admin"
	"context"

	"api/internal/svc"
	"api/internal/types"

	"github.com/291700351/brick-go/pkg/xctx"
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

func (l *LoginLogic) Login(req *types.LoginReq) (resp *types.LoginResp, err error) {
	id := xctx.RequestId(l.ctx)
	l.Errorf("LoginLogic.Login: requestId=%s, username=%s", id, req.Username)

	r, err := l.svcCtx.AdminClient.
		Login(
			l.ctx,
			&rpc.LoginReq{
				Username: req.Username,
				Password: req.Password,
			},
		)
	// 跨进程的错误已经由客户端拦截器还原成 *xerr.Error（码在 status message 里），
	// 直接 return 就能保住 20002/20004 这些业务码，前端不用再猜。
	if err != nil {
		return nil, err
	}
	if r.GetAdmin() == nil {
		return nil, xerr.New(xerr.CodeInvalidCred, "用户名或密码错误")
	}

	// token 里只放 userId 和角色标签，不放权限码：
	// 权限随时可能被改，塞进 token 就要等过期才生效。
	role := ""
	if r.GetAdmin().IsSuper {
		role = "super"
	} else if len(r.GetAdmin().Roles) > 0 {
		role = r.GetAdmin().Roles[0]
	}

	token, err := l.svcCtx.JWT.Generate(r.GetAdmin().GetId(), role)
	if err != nil {
		l.Errorf("生成 token 失败: %v", err)
		return nil, xerr.WithCause(xerr.ErrInternal, err)
	}

	return &types.LoginResp{
		Token:    token,
		ExpireIn: int64(l.svcCtx.JWT.Expire().Seconds()),
	}, nil
}
