# 活动规则与执行

在「我的」顶部开启「每天自动领取」，点击「领取时间」右侧的时间按钮，可分别选择北京时间的时、分、秒（默认 23:00:00）。客户端到达该时间后依次为已登录的本地账号执行当前启用的活动。定时执行与首页「领取当前账号」共用执行流程，保持当前选中的账号，并分别保存战报。Windows 窗口隐藏到系统托盘时，客户端仍可定时领取。双击托盘图标恢复窗口，右键图标后选「退出」可结束客户端。如果到达领取时间时已有任务或应用稍后恢复，可在当天午夜前补跑。每个账号在配置文件中记录已开始定时执行的日期，重启客户端或调整领取时间后也会沿用当天的记录。

Windows 用户可另外在「我的」开启「开机自动启动」，登录 Windows 后客户端自动驻留系统托盘。本地定时领取由独立的自动领取开关和全局 `dailyClaimTimeSeconds` 设置控制，旧配置缺少该字段时使用 23:00:00。

## 编年有礼搭档

客户端账号列表的「编年搭档互绑」允许选择两条已保存且助手登录有效的 QQ 账号。控制器固定双方账号会话，通过 `chronicle_engine.dart` 共用编年请求签名，先查询活动资格、邀请标识（`getcheatguardbinding`）和搭档状态（`getusertasklist`），然后调用 `binduserpartner` 绑定，并再次查询双方关系。已有其他搭档时提示用户检查官方活动页面，重复操作已互绑的账号会确认当前关系。绑定由用户确认，官方保存搭档关系，后续本地和云端的编年领奖流程都使用服务器上的实际状态。

账号详情的「我的搭档」复用签名和 `getusertasklist` 查询所选账号的 `hasPartner`、`pUserId` 与 `pNickname`，支持自动更新与手动刷新，按助手用户 ID 匹配本地 QQ。登录态失效、网络异常等无法确认时显示待确认。

编年任务 043「浏览1篇内容」根据 DNF 助手官方 Android 4.15.0 的资讯页面请求执行。本地适配在 [`chronicle_content.dart`](../lib/data/services/chronicle_content.dart)，云端对应逻辑在 [`engine.py`](../cloud/engine.py)。

- `game/setting` 读取游戏菜单配置，定位资讯页按钮（类型 10002）；`game/newsconfig` 取得当前游戏及子频道。
- 官方原生请求包含稳定的 `cDeviceId` 和发行渠道 `cChannelId=2`。缺少 `cDeviceId` 时 `game/setting` 实际返回 `-20011`。客户端和云端使用稳定账号 ID 与助手用户 ID 派生客户端标识，避免读取本机硬件标识。补齐参数后，已通过匿名公开请求验证菜单、频道、内容列表与正文接口的真实返回。
- `game/listinfov2` 使用实际频道 ID 和频道类型查询内容，根据协议类型构造普通或推荐列表请求，从返回的 `list` 选取具备有效 `iInfoId` 的图文资讯。
- `report/reportexposure`（`info_click`）记录所选内容，`game/detailinfov2` 读取正文。读取后等待 5 秒并按实际经过的时间提交 `game/inforeportapp` 阅读记录，推荐频道的查看记录按频道配置提交，滚动字段保持为零。
- 正文读取失败时跳过该次行为上报；成功后上报任务 043，重新查询 `getusertasklist` 获取官方状态。仅在 `mStatus=2` 时领取经验，状态未完成或领取失败会在结果中提示。

回归测试使用模拟游戏菜单、频道与内容响应，覆盖成功领取、接口失败和官方仍未完成等情况，真实游戏账号需在客户端运行时验证。

[`activity_models.dart`](../lib/domain/models/activity_models.dart) 定义 `ActivityConfig` 和 `ActivityStep`。活动有稳定的 `id`、分类、启用状态和有序步骤。每个步骤按 `StepKind` 选择相应的配置。当前类型包括 AMS、IDE、IDE 绑角、心悦 Ceiba、编年和通用 HTTP。结果模型、设置默认值及旧 JSON 的兼容读取见 [`run_models.dart`](../lib/domain/models/run_models.dart)。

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
