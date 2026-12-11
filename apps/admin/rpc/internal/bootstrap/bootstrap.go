package bootstrap

import (
	"context"
	"rpc/internal/model"
	"rpc/internal/query"
	"status"

	"golang.org/x/crypto/bcrypt"

	"github.com/291700351/brick-go/pkg/xdao"
	"github.com/291700351/brick-go/pkg/xid"
)

func Init() error {
	db := xdao.DB(context.Background())

	query.SetDefault(db)

	var count int64
	if err := db.Model(&model.Admin{}).
		Count(&count).Error; err != nil {
		return err
	}
	if count > 0 {
		return nil
	}

	hash, err := bcrypt.GenerateFromPassword(
		[]byte("123456"),
		bcrypt.DefaultCost,
	)
	if err != nil {
		return err
	}
	return db.Create(&model.Admin{
		Id:       xid.NextInt64(),
		Username: "admin",
		Password: string(hash),
		Nickname: "超级管理员",
		Status:   status.ActivatedStatus,
	}).Error
}
