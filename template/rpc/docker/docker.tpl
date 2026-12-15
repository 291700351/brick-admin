# 构建上下文必须是仓库根：go.work 要求 apps/ 与 pkg/ 同时在上下文里。
# 服务路径不写死在模板里 —— goctl 的 .GoRelPath 是"相对模块根"（恒为 .），模板拿不到
# apps/<服务>/<类型>，所以由 make 用 build-arg 传进来，一份模板对所有服务通用。
# 生成：make image/<服务>-<类型>（goctl 渲染本模板），仓库里的 Dockerfile 不要手改。
FROM golang:1.27-alpine AS builder

ENV CGO_ENABLED=0 \
    GOOS=linux \
    GOPROXY=https://goproxy.cn,direct

WORKDIR /src
# go.work 里 use 的模块目录必须同时存在，缺一个 go 命令就报 "does not exist"，
# 所以 apps 和 pkg 整体拷，不能只拷当前服务目录。
COPY go.work go.work.sum ./
COPY apps ./apps
COPY pkg ./pkg

# SVC_DIR = apps/<服务>/<类型>；SVC_CFG = 该服务生效的那份 yaml。
ARG SVC_DIR
ARG SVC_CFG

WORKDIR /src/${SVC_DIR}
RUN test -f etc/${SVC_CFG} || { echo "SVC_CFG=${SVC_CFG} 在 etc 下不存在，检查 make image 的传参"; exit 1; }
RUN go build -trimpath -ldflags="-s -w" -o /app/{{.ExeFile}} .

# 配置统一改名 config.yaml：镜像的启动参数就不用跟着服务名变。
RUN cp etc/${SVC_CFG} /app/config.yaml


FROM alpine:3.21

RUN apk add --no-cache ca-certificates tzdata
{{if .HasTimezone}}ENV TZ={{.Timezone}}
{{end}}
WORKDIR /app
# sqlite 不会自动建目录：Dsn 指向 data/xxx.db 时，这里不建就起不来。
RUN mkdir -p /app/data
COPY --from=builder /app/{{.ExeFile}} ./{{.ExeFile}}
COPY --from=builder /app/config.yaml ./etc/config.yaml

VOLUME ["/app/data"]

{{if .HasPort}}EXPOSE {{.Port}}
{{end}}ENTRYPOINT ["./{{.ExeFile}}"]
CMD ["-f", "etc/config.yaml"]
