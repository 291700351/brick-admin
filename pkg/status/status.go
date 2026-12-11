package status

var (
	// CreatedStatus 创建待激活
	CreatedStatus Status = 1
	// ActivatedStatus 已激活
	ActivatedStatus Status = 2

	DisabledStatus Status = 3
	DeletedStatus  Status = 4
	// UnknowStatus 未知状态
	UnknowStatus Status = -128
)

type Status int8

func (s *Status) IsValid() bool {
	if s == nil {
		return false
	}
	switch *s {
	case CreatedStatus,
		ActivatedStatus,
		DisabledStatus,
		DeletedStatus:
		return true
	default:
		return false
	}
}

func (s *Status) String() string {
	if s == nil {
		return "<nil>"
	}
	switch *s {
	case CreatedStatus:
		return "待激活"
	case ActivatedStatus:
		return "已激活"
	case DisabledStatus:
		return "已禁用"
	case DeletedStatus:
		return "已删除"
	case UnknowStatus:
		return "未知"
	default:
		return "未知"
	}
}
