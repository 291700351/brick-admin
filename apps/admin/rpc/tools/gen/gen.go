package main

import (
	"admin_rpc_server/internal/model"

	"github.com/291700351/brick-go/pkg/xgen"
)

func main() {

	xgen.MustRun(
		[]any{
			&model.Admin{},
			//&model.Role{},
			//&model.Permission{},
			//&model.AdminHasRole{},
			//&model.RoleHasPermission{},
		},
	)
}
