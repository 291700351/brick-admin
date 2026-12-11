Name: {{.serviceName}}.rpc
ListenOn: 0.0.0.0:8080
Mode: dev

Etcd:
  Hosts:
    - 127.0.0.1:2379
  Key: {{.serviceName}}.rpc

# Dsn 留空则不连库。字段就是 xdao.Config（与 api 模板同一份），时间要带单位。
DB:
  Driver: mysql
  Dsn: ""
  MaxOpenConns: 100
  MaxIdleConns: 20
  ConnMaxLifetime: 1h
  ConnMaxIdleTime: 30m
  LogLevel: info
  SlowThreshold: 200ms
