package authz

import "strings"

// PermMatch 权限码通配：支持完全相等、末尾 *、以及单独的 *。
func PermMatch(obj, pattern string) bool {
	if pattern == "*" || obj == pattern {
		return true
	}
	if before, ok := strings.CutSuffix(pattern, "*"); ok {
		return strings.HasPrefix(obj, before)
	}
	return false
}
