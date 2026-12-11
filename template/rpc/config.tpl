// Code scaffolded by goctl. Safe to edit.

package config

import (
	"github.com/zeromicro/go-zero/zrpc"

	"github.com/291700351/brick-go/pkg/xdao"
)

type Config struct {
	zrpc.RpcServerConf

	// DB 直接嵌 xdao.Config：字段、默认值、yaml 标签都在基础库里，与 api 模板完全一致。
	// Dsn 留空时服务不连库（只做计算/转发的 rpc 可以不动这段）。
	DB xdao.Config
}
