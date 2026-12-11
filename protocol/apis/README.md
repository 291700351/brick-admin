# apis

`.api` / `.proto` 定义放这里，目录结构自由——goctl 直接读你给的文件路径。

推荐按「域 / 版本」分目录：

```
apis/user/v1/user.api
apis/order/v1/order.proto
```

生成服务前先初始化模块并登记到 `../../go.work`，再从模块目录执行 goctl。这样生成代码使用的 import path
与模块声明一致，不会退回到 `api` 这类目录名：

```bash
mkdir -p apps/user/api && cd apps/user/api
go mod init github.com/you/myapp/apps/user/api
cd ../../.. && go work use ./apps/user/api && cd apps/user/api
goctl api go --api ../../../apis/user/v1/user.api --dir . --home ../../../template --test
```

把示例 module path 替换成自己的项目 module。rpc 生成流程见项目根 `../../README.md`。
注意 goctl 对已存在文件是 `exists, ignored generation`，重生成前先删目标文件。
