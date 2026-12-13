// Code scaffolded by goctl. Safe to edit.
//
// 本模板已接入 brick：requestId 在 main 里；
// DB 由 xdao.Init 登记成懒连接，repo 手写在 internal/repo，只吃 ctx。
// internal/query、internal/dao 属于生成物，需要时再在 logic 里 import，
// goctl 的 rpc 模板拿不到模块路径，不能替你写这条 import。

package svc

import (
	"admin_rpc_server/internal/config"
)

// ServiceContext 全局依赖容器：只放长生命周期的东西（配置）。
// 请求级的东西（连接、事务）一律按 ctx 现取，不落到字段上——字段缓存会串请求。
type ServiceContext struct {
	Config config.Config
}

func NewServiceContext(c config.Config) *ServiceContext {
	// 连接池由 main 里的 xdao.Init 登记，是懒连接：不用库的服务启动时不会连库。
	return &ServiceContext{Config: c}
}
