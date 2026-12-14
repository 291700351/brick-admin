package perm

import "github.com/zeromicro/go-zero/core/logx"

type Code string

type ItemPerm struct {
	Code  string
	Name  string
	Group string
}

var all []ItemPerm

// def 是唯一的定义入口：每调用一次就登记一个权限点。
func def(code, name, group string) Code {
	for _, it := range all { // 重复 code 直接崩，别等到线上
		if it.Code == code {
			logx.Errorf(
				"[perm]: 重复的权限码 %s\n",
				code,
			)
			continue
		}
	}
	all = append(all,
		ItemPerm{
			Code:  code,
			Name:  name,
			Group: group,
		},
	)
	return Code(code)
}

func All() []ItemPerm {
	return all
}

var (
	AdminRead = def(
		"system:user:read",
		"用户管理-查看",
		"系统管理",
	)
	AdminSave = def(
		"system:user:save",
		"用户管理-新增/编辑",
		"系统管理",
	)
	RoleGrant = def(
		"system:role:grant",
		"角色管理-授权",
		"系统管理",
	)
)
