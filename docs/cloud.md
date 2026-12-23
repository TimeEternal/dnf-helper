# 云端托管

[`cloud/app.py`](../cloud/app.py) 创建 FastAPI 服务，根路径提供 [`static/index.html`](../cloud/static/index.html) 控制台。`CloudRuntime` 在应用启动时初始化存储和 APScheduler，按 `Asia/Shanghai` 解释定时配置。客户端在「我的 → 云端定时托管」通过 [`CloudSyncService`](../lib/data/services/cloud_sync_service.dart) 接入。

## 客户端与服务端边界

| 接口 | 用途 |
| --- | --- |
| `GET /api/health`、`GET /api/activities` | 公开健康检查与规则读取。发布活动 JSON 时应只含可公开的规则。 |
| `POST /api/hosting/sync`、`DELETE /api/accounts/{uin}` | 同步账号与托管凭据、删除托管账号。 |
| `POST /api/run`、`GET /api/status`、`GET /api/history` | 手动触发执行、查询实时进度和查看批次战报。 |
| `PUT /api/settings`、`PUT /api/activities`、`POST /api/activities/reset` | 更新定时参数、发布规则和恢复默认规则。 |

除公开路由外，管理 API 使用 `X-API-Key`。保存客户端服务器配置会拉取规则，点「同步凭据并启动托管」才会提交账号和 Cookie。API 请求或响应字段变化涉及 `app.py`、客户端 `CloudSyncService` 和网页控制台时，应一起核对。

## 调度与战报

`CloudRuntime.run_hosted_accounts()` 是定时和手动触发的共同入口。单个进程通过 `asyncio.Lock` 串行执行批次，逐一处理目标账号，并把进度放在内存中供控制台查询。完整批次结束后写入历史。活动请求、结果归类和执行在 [`engine.py`](../cloud/engine.py)，对应客户端的活动执行模块。

编年有礼任务 043 使用与客户端一致的动态资讯频道、正文与阅读记录请求，提交后有限次查询官方任务状态，确认可领取时领取经验。具体接口及结果判定见[活动规则与执行](activities.md)。

[`iyuu.py`](../cloud/iyuu.py) 按账号配置的 IYUU Token 归组战报。推送模式由全局设置控制，接收端由账号自己的 Token 决定。修改战报结构时，核对进度、历史、控制台和 IYUU 格式化。

## 数据目录

[`CloudStorage`](../cloud/storage.py) 在 `DATA_DIR` 下管理 JSON，容器内默认 `/data`。第一次启动生成 API Key，并从 [`default_activities.json`](../cloud/default_activities.json) 初始化规则。

| 文件 | 内容 |
| --- | --- |
| `config.json` | API Key、定时时刻、执行选项和推送模式。 |
| `accounts.json` | 托管账号、角色、Cookie、账号的 IYUU Token 和最近运行状态。 |
| `activities.json` | 当前发布的规则及版本元数据。 |
| `history.json` | 最近 60 个运行批次。 |

本地调试可使用空的 `cloud/data/dev`，该目录已被 Git 忽略。首次启动和 API 回归步骤见[开发环境](development.md)。
