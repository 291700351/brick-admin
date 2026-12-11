package main

import (
	"context"
	"rpc/internal/model"

	"github.com/291700351/brick-go/pkg/xdao"
	"github.com/291700351/brick-go/pkg/xgen"
)

func main() {
	xdao.Init(xdao.Config{
		Driver:       "sqlite",
		Dsn:          "file:admin.db?_pragma=busy_timeout(5000)&_pragma=journal_mode(WAL)",
		MaxOpenConns: 100,
		MaxIdleConns: 20,
		LogLevel:     "info",
	})
	xgen.MustRun(
		[]any{
			&model.Admin{},
			//&model.Role{},
			//&model.Permission{},
			//&model.AdminHasRole{},
			//&model.RoleHasPermission{},
		},
	)

	err := xdao.DB(context.Background()).AutoMigrate()
	if err != nil {
		panic(err)
	}
}
