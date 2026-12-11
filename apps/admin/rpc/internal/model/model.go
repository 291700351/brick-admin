package model

import (
	"status"

	"github.com/291700351/brick-go/pkg/xdao"
)

type Admin struct {
	xdao.SnowflakeModel

	Username string        `gorm:"size:64;uniqueIndex;not null"`
	Password string        `gorm:"size:100;not null"`
	Nickname string        `gorm:"size:64"`
	Status   status.Status `gorm:"not null;default:1"`
}

func (Admin) TableName() string { return "t_admin" }
