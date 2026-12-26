# 活动规则与执行

在「我的」顶部开启「每天 23:00 自动领取」，客户端会在北京时间 23:00 依次为已登录的本地账号执行当前启用的活动。定时执行与首页「领取当前账号」共用执行流程，保持当前选中的账号，并分别保存战报。Windows 窗口隐藏到系统托盘时，客户端仍可定时领取。双击托盘图标恢复窗口，右键图标后选「退出」可结束客户端。23:00 时已有任务或应用刚恢复，可在当晚 23:00 至午夜之间补跑。每个账号在配置文件中记录已开始定时执行的日期，重启客户端也会沿用当天的记录。

Windows 用户可另外在「我的」开启「开机自动启动」，登录 Windows 后客户端自动驻留系统托盘；本地定时领取仍由独立的 23:00 开关控制。

[`activity_models.dart`](../lib/domain/models/activity_models.dart) 定义 `ActivityConfig` 和 `ActivityStep`。活动有稳定的 `id`、分类、启用状态、可选截止时间 `expiresAt`（`YYYY-MM-DD` 或 ISO 时间，按北京时间解释，留空表示长期有效）和有序步骤。每个步骤按 `StepKind` 选择相应的配置。当前类型包括 AMS、IDE、IDE 绑角、心悦 Ceiba、编年、助手活动（`helper_act`，支持日常/周常任务、快速抽奖、累计奖励与按账号持久化的截断式优先级兑换）和通用 HTTP。结果模型、设置默认值及旧 JSON 的兼容读取见 [`run_models.dart`](../lib/domain/models/run_models.dart)。

新增或删除具体限时活动优先只维护服务端 [`cloud/default_activities.json`](../cloud/default_activities.json)，客户端与云端引擎只扩充通用基础能力；玩家的兑换优先级偏好按账号保存在 `AccountProfile.exchangePriorities`，云端下发更新规则时不会覆盖，同步云端托管时随账号配置一并上传。

到期活动会在启动加载、云端/JSON 导入、执行前、应用恢复前台及后台定时器触发时自动清理并写回配置；旧版未带 `expiresAt` 字段但标题含 `(12.23止)` 等截止标记的活动会在升级迁移或兼容导入时自动补全截止日期。采集页的内置活动入口也会自动隐藏已过期条目。

## 规则来源与持久化

| 来源 | 代码与行为 |
| --- | --- |
| 客户端内置 | [`builtin_activities.dart`](../lib/data/services/builtin_activities.dart) 为首次启动与本地迁移提供默认规则。[`ConfigStore`](../lib/data/services/config_store.dart) 中的 `kDataVersion` 控制现有用户何时刷新内置规则。 |
| 用户编辑或导入 | [`AppController`](../lib/ui/app_controller.dart) 接收编辑页的改动和 JSON 导入。导入支持活动数组或包含 `activities` 数组的对象。 |
| 活动采集器 | [`SnifferPage`](../lib/ui/features/sniffer/sniffer_page.dart) 与 [`request_analyzer.dart`](../lib/data/services/request_analyzer.dart) 生成步骤草稿，可保存为活动或追加到现有活动。 |
| 云端下发 | [`CloudSyncService`](../lib/data/services/cloud_sync_service.dart) 拉取活动。`ConfigStore.applyCloudActivities()` 以云端活动列表为基准，保留同 ID 的本地活动开关与云端未包含的 `captured-` 活动。发布会替换其他未被返回的本地活动。 |

当存量配置的版本低于 `kDataVersion` 时，本地迁移会重新生成内置活动，并保留 ID 不与内置规则冲突的非模板活动。只修改内置定义时，已持久化的规则会继续按原配置加载，直到触发迁移、导入或云端刷新。

[`cloud/default_activities.json`](../cloud/default_activities.json) 是云端初始化和恢复默认规则的来源。修改两端共用的内置活动时，应核对 Dart 内置规则和这份 JSON。现有云端数据卷继续读取其 `activities.json`，通过控制台更新或恢复默认规则后才会采用新内容。

## 本地执行链路

1. 首页由 `AppController.runAll()` 或 `runSingle()` 进入 `_runTargets()`。批量运行选择已启用的活动与步骤。单项运行允许临时运行关闭的活动，仍会跳过关闭的步骤。
2. [`activity_runner.dart`](../lib/data/services/activity_runner.dart) 顺序调度，维护进度、日志、取消状态和重试。开启 `stopOnAuthExpired` 时，失效会结束当前活动的剩余步骤，随后继续处理其他活动。
3. [`ams_engine.dart`](../lib/data/services/ams_engine.dart) 分发 `executeActivityStep()`，处理普通请求与特殊步骤。编年逻辑在 [`chronicle_engine.dart`](../lib/data/services/chronicle_engine.dart)。[`DirectHttpClient`](../lib/data/services/direct_http_client.dart) 负责传输和 Cookie 更新，[`response_parser.dart`](../lib/data/services/response_parser.dart) 归类响应并提取奖励。
4. 控制器将进度、日志和 `RunSummary` 提供给首页，完成后保存到本地历史。变更结果分类时，应同时核对本地 UI、云端统计和推送文字。

## 修改落点

- 修改活动名称、顺序或预设步骤时，先定位规则来源，再检查旧存量配置会在哪次加载或同步中更新。
- 修改共享步骤字段或结果枚举时，核对 Dart JSON 读写和 [`cloud/engine.py`](../cloud/engine.py) 的读取与执行。过去的规则和战报应继续可读。
- 现有 Dart 测试位于 [`test/widget_test.dart`](../test/widget_test.dart)，覆盖规则解析、响应分类、配置合并及编年流程中的模拟请求。云端对应测试见 [`cloud/test_engine.py`](../cloud/test_engine.py)。
