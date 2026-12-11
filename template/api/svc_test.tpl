// Code scaffolded by goctl. Safe to edit.
// goctl {{.version}}

package svc

import (
	"testing"

	"{{.projectPkg}}/internal/config"

	"github.com/291700351/brick-go/pkg/xdao"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// 只有配了 DB.Dsn 才构造 ServiceContext：构造本身不连库（xdao 是懒连接），
// 但下面的 xdao.Default() 会真的去连，Dsn 是占位值时别让测试卡在超时上。
// CI 上没有库就自动跳过，别把测试写死成"必须有 MySQL"。
func TestNewServiceContext(t *testing.T) {
	c := config.Config{}
	if c.DB.Dsn == "" {
		t.Skip("未配置 DB.Dsn，跳过 ServiceContext 构造")
	}

	svcCtx := NewServiceContext(c)
	require.NotNil(t, svcCtx)
	assert.Equal(t, c, svcCtx.Config)
	// 第一次 Default() 才会真正连库；验证配置能被 xdao 解析成可用连接
	assert.NotNil(t, xdao.Default())
}
