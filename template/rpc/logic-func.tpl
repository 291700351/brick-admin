{{if .hasComment}}{{.comment}}{{end}}
func (l *{{.logicName}}) {{.method}} ({{if .hasReq}}in {{.request}}{{if .stream}},stream {{.streamBody}}{{end}}{{else}}stream {{.streamBody}}{{end}}) ({{if .hasReply}}{{.response}},{{end}} error) {
	// todo: add your logic here and delete this line
	//
	// 业务错误直接返回 *xerr.Error，别再自己拼 status：
	//   return nil, xerr.New(xerr.CodeNotFound, "xxx 不存在")
	// 需要库：repo.NewXxxRepo(l.ctx)（internal/repo 手写；事务里会自动落到 tx）
	// 需要请求 id：xctx.RequestId(l.ctx)

	return {{if .hasReply}}&{{.responseType}}{},{{end}} nil
}
