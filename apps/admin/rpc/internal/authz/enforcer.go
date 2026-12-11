package authz

import (
	"fmt"
	"strconv"
	"sync"

	"github.com/casbin/casbin/v3"
	"github.com/casbin/casbin/v3/model"
	gormadapter "github.com/casbin/gorm-adapter/v3"
	"gorm.io/gorm"
)

// ModelText 只有两列：sub（谁）和 obj（哪个权限码）。
// 没有 act 列，因为 system:user:save 本身已经是原子操作，不需要再拆动词。
const ModelText = `
[request_definition]
r = sub, obj

[policy_definition]
p = sub, obj

[role_definition]
g = _, _

[policy_effect]
e = some(where (p.eft == allow))

[matchers]
m = g(r.sub, p.sub) && permMatch(r.obj, p.obj)
`

var (
	once     sync.Once
	enforcer *casbin.SyncedEnforcer
	initErr  error
)

func Init(db *gorm.DB) (*casbin.SyncedEnforcer, error) {
	once.Do(func() {
		m, err := model.NewModelFromString(ModelText)
		if err != nil {
			initErr = fmt.Errorf("casbin model: %w", err)
			return
		}
		adapter, err := gormadapter.NewAdapterByDB(db)
		if err != nil {
			initErr = fmt.Errorf("casbin adapter: %w", err)
			return
		}
		e, err := casbin.NewSyncedEnforcer(m, adapter)
		if err != nil {
			initErr = fmt.Errorf("casbin enforcer: %w", err)
			return
		}
		// casbin 内置的 keyMatch 按 "/" 分段，对 system:user:save 这种冒号码不生效
		e.AddFunction("permMatch", func(args ...any) (any, error) {
			if len(args) != 2 {
				return false, nil
			}
			obj, _ := args[0].(string)
			pat, _ := args[1].(string)
			return PermMatch(obj, pat), nil
		})
		if err := e.LoadPolicy(); err != nil {
			initErr = fmt.Errorf("casbin load: %w", err)
			return
		}
		enforcer = e
	})
	return enforcer, initErr
}

func Get() *casbin.SyncedEnforcer { return enforcer }

// RoleSubject 角色和用户必须加前缀区分，否则"角色码 1001"和"用户 id 1001"会互相串权限。
func RoleSubject(code string) string { return "role:" + code }
func UserSubject(uid int64) string   { return strconv.FormatInt(uid, 10) }
