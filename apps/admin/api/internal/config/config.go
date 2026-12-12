// Code scaffolded by goctl. Safe to edit.
// goctl 1.9.2

package config

import (
	"github.com/291700351/brick-go/pkg/xdao"
	"github.com/zeromicro/go-zero/rest"
	"github.com/zeromicro/go-zero/zrpc"
)

type Config struct {
	rest.RestConf

	// token 由 pkg/xjwt 签发、pkg/xhttp.JWTAuth 校验。
	// AccessSecret 留空时，挂了 JWT 中间件的路由一律 401——不会"没配密钥就裸奔"。
	// 没有登录接口的服务可以不动这段。
	JwtAuth struct {
		AccessSecret string `json:",optional"`
		AccessExpire int64  `json:",default=86400"` // 秒
	}

	// DB 直接嵌 xdao.Config：字段、默认值、yaml 标签都在基础库里，不再抄一份。
	// 时间是 time.Duration，yaml 里必须带单位（1h / 200ms），写 3600 会报 expect string。
	// Dsn 留空时服务不连库（纯转发 rpc 的服务可以不配这段）。
	DB xdao.Config

	AdminRpc zrpc.RpcClientConf
}
