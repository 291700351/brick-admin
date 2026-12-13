package bootstrap

import (
	"admin_rpc_server/internal/authz"
	"admin_rpc_server/internal/model"
	"admin_rpc_server/internal/repo"
	"context"
	"status"

	"github.com/291700351/brick-go/pkg/xdao"
	"github.com/291700351/brick-go/pkg/xid"
	"golang.org/x/crypto/bcrypt"
)

func Init(ctx context.Context) error {

	err := autoMigrate()
	if err != nil {
		return err
	}

	hash, err := bcrypt.GenerateFromPassword(
		[]byte("123456"),
		bcrypt.DefaultCost,
	)
	if err != nil {
		return err
	}
	admin := &model.Admin{
		Id:       xid.NextInt64(),
		Username: "admin",
		Password: string(hash),
		Nickname: "超级管理员",
		Status:   status.ActivatedStatus,
	}
	entity, err := repo.NewAdminRepo(ctx).
		FindByUsername(admin.Username)
	if err != nil {
		return err
	}
	if entity != nil {
		return nil
	}

	err = initAdmin(ctx, admin)
	if err != nil {
		return err
	}

	err = initPerm(admin)
	if err != nil {
		return err
	}

	return nil
}

func autoMigrate() error {
	err := xdao.DB(context.Background()).
		AutoMigrate(
			&model.Admin{},
			//&model.Role{},
			//&model.Permission{},
			//&model.AdminHasRole{},
			//&model.RoleHasPermission{},
		)
	if err != nil {
		return err
	}
	return nil
}

// initAdmin 初始化超级管理员账号：如果已存在就不管了。
func initAdmin(ctx context.Context, admin *model.Admin) error {
	adminRepo := repo.NewAdminRepo(ctx)
	entity, err := adminRepo.FindByUsername(
		admin.Username,
	)
	if err != nil {
		return err
	}
	if entity != nil {
		return nil
	}
	err = adminRepo.Create(admin)
	if err != nil {
		return err
	}
	return nil
}

// initPerm 初始化权限策略：如果已存在就不管了。
func initPerm(admin *model.Admin) error {
	// 超管角色拥有全部权限，admin 挂上 super
	e := authz.Get()
	if _, err := e.AddPolicy(
		authz.RoleSubject("super"), "*",
	); err != nil {
		return err
	}
	return func() error {
		_, err := e.AddGroupingPolicy(
			authz.UserSubject(admin.Id),
			authz.RoleSubject("super"),
		)
		return err
	}()
}
