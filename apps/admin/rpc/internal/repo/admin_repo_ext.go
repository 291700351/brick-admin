package repo

import (
	"rpc/internal/model"
	"rpc/internal/query"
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
