package repo

import (
	"admin_rpc_server/internal/model"
	"admin_rpc_server/internal/query"
)

func (r *AdminRepo) FindByUsername(username string) (*model.Admin, error) {
	value, err := r.Query().
		Where(query.Admin.Username.Eq(username)).
		First()
	if err != nil {
		return nil, err
	}
	return value, nil

}
