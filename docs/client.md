# 客户端、账号与区服

Windows、Android 和 HarmonyOS 客户端从 [`lib/main.dart`](../lib/main.dart) 进入 `DnfHelperApp`。根组件持有一个 [`AppController`](../lib/ui/app_controller.dart)，通过 `ListenableBuilder` 响应主题和初始化状态，再显示 [`AppShell`](../lib/ui/features/shell/app_shell.dart)。`AppShell` 根据窗口宽度选择侧栏或底部导航。同一个控制器供首页、活动采集器和「我的」页使用。

## 启动与页面

1. `AppController.init()` 获取 `getApplicationSupportDirectory()`，读入 `ConfigStore` 的账号列表，加载上次选中的账号及其 Cookie，再构造该账号的 HTTP、登录和区服服务。
2. 控制器加载活动、设置和历史并通知 UI。配置了云端地址时会后台刷新规则，随后刷新登录状态并加载区服。
3. 首页和战报在 [`dashboard_page.dart`](../lib/ui/features/dashboard/dashboard_page.dart)，活动编辑在 [`activity_editor_sheet.dart`](../lib/ui/features/dashboard/activity_editor_sheet.dart)，主题组件在 [`app_theme.dart`](../lib/ui/core/theme/app_theme.dart)。

Windows 版「我的」顶部的开机自动启动开关，通过平台 MethodChannel 调用 [`windows/runner/startup.cpp`](../windows/runner/startup.cpp) 管理当前 Windows 用户的 Startup 文件夹快捷方式。此设置读取系统启动项配置，适用于本机全部 QQ 账号。登录 Windows 后以 `--start-in-tray` 参数启动，托盘不可用时显示主窗口。手动再次启动时恢复当前窗口，避免重复实例并发执行。移动应用所在目录后，可关闭再开启开机启动以更新快捷方式目标。Windows 系统启动应用设置也可控制该快捷方式是否执行。

## 登录、区服和角色

| 职责 | 入口 |
| --- | --- |
| 发起登录、显示官网与助手状态、保存大区和角色 | [`AccountPage`](../lib/ui/features/account/account_page.dart) |
| 平台 WebView 登录页面和回调 | [`QqLoginWebViewPage`](../lib/ui/features/auth/qq_login_webview_page.dart) |
| WebView 环境与 Cookie 同步 | [`webview_cookie_sync.dart`](../lib/ui/core/webview_cookie_sync.dart) |
| 登录结果换取、账号状态汇总、退出 | [`AuthService`](../lib/data/services/auth_service.dart) |
| 区服元数据、单区查询、全服找角色 | [`DnfGameDataService`](../lib/data/services/server_role_service.dart) |
| 账号与角色序列化 | [`account_models.dart`](../lib/domain/models/account_models.dart) |

`AuthSnapshot` 向 UI 提供官网/心悦与助手两个通道的在线验证状态。助手登录态过期时可使用已有 QQ 授权静默续期，续期及状态检查均绑定原账号的会话。区服列表在初始化时加载，查询角色和全服扫描由控制器检查官网登录状态。保存的默认大区和角色进入 `AccountProfile`，本地执行和云端账号同步都使用该模型。修改登录或角色字段时，检查旧 JSON 的读入、账号状态展示与云端同步载荷。

首页通过账号下拉入口切换或新增账号。「我的」在宽屏布局显示账号列表与详情，小屏从底部弹出账号列表。新增和重新登录先在独立 WebView 会话中收集登录态，通过身份校验后再保存。Windows 为每个网页会话创建临时 WebView2 环境，使用共享 WebView 存储的移动端在新会话开始前清理应用内 WebView Cookie 和存储。同一 QQ 再次添加会更新原有记录。切换账号后，已开始的任务继续使用发起时的 Cookie、角色及执行设置，战报也记入原账号。

账号列表中的「编年搭档互绑」入口使用独立的双账号选择对话框。用户确认后，控制器按两个稳定账号 ID 加载对应会话、验证助手登录并发起官方绑定，期间锁定账号操作和本地领取。绑定结果由服务器上的双方搭档状态确认。「我的搭档」位于所选 QQ 账号详情内，进入「我的」、切换账号或绑定关系更新时通过对应账号会话查询，并提供手动刷新。查询期间可以切换其他账号，已发出的请求仍归原账号，登录、退出、移除和绑定在修改该账号前等待其查询完成。按官方助手用户 ID 匹配本地 QQ 账号，第三方搭档显示官方昵称，无法查询时显示待确认状态。详见[活动规则与执行](activities.md)。

## 本地数据

应用数据以 `getApplicationSupportDirectory()` 的返回值为准。控制器的 `dataPath` 指向配置文件。当前 Windows runner 的公司名和产品名对应 `%APPDATA%\com.timeeternal\dnf_helper`，使用同一组 Windows 应用元数据的调试版与发布版会共用这个目录。

| 文件 | 内容与所有者 |
| --- | --- |
| `dnf-helper-data.json` | `ConfigStore` 保存当前账号 ID、账号列表、全局活动与主题设置。角色、云端配置和最近 30 次执行摘要归各自账号。版本 4 的账号、设置及历史会迁入第一个账号。 |
| `cookies.json`、`accounts/<账号 ID>/cookies.json` | 原有账号继续使用原 Cookie 文件。新账号各自使用独立 Cookie 文件。 |
| `logs/`、`accounts/<账号 ID>/logs/` | `FileLogger` 按账号保存应用日志和最近一次领取日志。 |

配置和日志可能含个人信息，文档和测试样本应使用构造的账号及凭据。与活动 JSON 及本地历史有关的改动见[活动规则与执行](activities.md)。
