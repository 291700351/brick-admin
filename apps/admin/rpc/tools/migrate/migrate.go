package main

import (
	"admin_rpc_server/internal/model"
	"context"

	"github.com/291700351/brick-go/pkg/xdao"
)

func main() {
	config := xdao.Config{
		Driver:       "sqlite",
		Dsn:          "file:admin.db?_pragma=busy_timeout(5000)&_pragma=journal_mode(WAL)",
		MaxOpenConns: 100,
		MaxIdleConns: 20,
		LogLevel:     "info",
	}
	xdao.Init(config)
	err := xdao.DB(context.Background()).
		AutoMigrate(
			&model.Admin{},
			//&model.Role{},
			//&model.Permission{},
			//&model.AdminHasRole{},
			//&model.RoleHasPermission{},
		)
	if err != nil {
		panic(err)
	}

}
