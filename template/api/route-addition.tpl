	server.AddRoutes(
		{{if .jwt}}jwtRoutes(serverCtx, {{end}}{{.routes}}{{if .jwt}}),{{end}} {{.signature}} {{.prefix}} {{.timeout}} {{.maxBytes}} {{.sse}}
	)
