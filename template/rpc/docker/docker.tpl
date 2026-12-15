# 构建上下文是仓库根，不是本目录：go.work 要求 apps/ 与 pkg/ 同时在上下文里。
# 用法：make image/rpc（先删旧 Dockerfile 再生成，最后用仓库根做构建上下文）。
FROM golang:1.27-alpine AS builder

ENV CGO_ENABLED=0 \
    GOOS=linux \
    GOPROXY=https://goproxy.cn,direct

WORKDIR /src

# go.work 里 use 的模块目录必须同时存在，缺一个 go 命令就报 "does not exist"，
# 所以 apps 和 pkg 整体拷，不能只拷 apps/admin/rpc。
COPY go.work go.work.sum ./
COPY apps ./apps
COPY pkg ./pkg

RUN go build -trimpath -ldflags="-s -w" -o /app/app ./apps/admin/rpc


FROM alpine:3.21

RUN apk add --no-cache ca-certificates tzdata
ENV TZ={{.Timezone}}

WORKDIR /app
# sqlite 不会自动建目录：Dsn 指向 data/admin.db 时，这里不建就起不来。
RUN mkdir -p /app/data
COPY --from=builder /app/app ./app
COPY apps/admin/rpc/etc ./etc

VOLUME ["/app/data"]

{{if .HasPort}}EXPOSE {{.Port}}
{{end}}ENTRYPOINT ["./app"]
CMD ["-f", "etc/admin.yaml"]
