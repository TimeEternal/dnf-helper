<p align="center">
  <img src="./assets/icon.png" width="112" height="112" alt="DNF 蚊子腿领奖助手图标" />
</p>

# DNF 蚊子腿领奖助手 (DNF Helper)

[![License: CC BY-NC-SA 4.0](https://img.shields.io/badge/License-CC%20BY--NC--SA%204.0-lightgrey.svg)](https://creativecommons.org/licenses/by-nc-sa/4.0/)
[![Build Windows & Android](https://github.com/TimeEternal/dnf-helper/actions/workflows/build.yml/badge.svg)](https://github.com/TimeEternal/dnf-helper/actions/workflows/build.yml)
[![Flutter](https://img.shields.io/badge/Flutter-Windows%20%2B%20Android-02569B?logo=flutter&logoColor=white)](https://flutter.dev/)

一款基于 **Flutter（Windows + Android 双端共用一套代码）** 构建的 DNF（地下城与勇士）网页活动与 DNF 助手日常福利自动领取工具。  
本地模式下所有 QQ 登录凭据与 Cookie **仅保存在本机应用私有目录**，纯本地直连腾讯官方接口；同时也支持自建 **Docker 云端托管服务端（`cloud/`）**，实现每天定时自动领取、多账号分账户 IYUU 微信战报推送与活动规则下发。

---

## 界面预览

### 1. Windows 桌面端
| 一键领奖大厅 | 账号登录、角色绑定与云端托管 |
| :---: | :---: |
| <img src="./docs/screenshots/windows-dashboard.png" alt="Windows 一键领奖大厅" /> | <img src="./docs/screenshots/windows-account.png" alt="Windows 账号与角色绑定" /> |

### 2. Android 移动端
<p align="center">
  <img src="./docs/screenshots/android-dashboard.png" width="290" alt="Android 首页" />
  &nbsp;&nbsp;&nbsp;&nbsp;
  <img src="./docs/screenshots/android-account.png" width="290" alt="Android 我的与设置" />
</p>

### 3. 云端定时托管 Web 控制台（可选自建）
<p align="center">
  <img src="./docs/screenshots/cloud-console.png" alt="云端定时托管 Web 控制台" />
</p>

---

## 使用教程

> 首次使用请按 **「先登录 QQ → 再绑定角色 → 一键领奖」** 的顺序操作，全流程约 1 分钟即可完成。

### 第一步：下载与安装
1. 前往本仓库右侧或顶部导航进入 **[Releases](https://github.com/TimeEternal/dnf-helper/releases)**（或在 **[Actions](https://github.com/TimeEternal/dnf-helper/actions)** 最新绿色构建下载产物）：
   - **Windows 用户**：下载 Windows 压缩包，解压后双击 `dnf_helper.exe` 即可运行（依赖系统自带 WebView2 运行时，Windows 10/11 通常已预装）。
   - **Android 用户**：下载 `.apk` 安装包安装到手机即可。

### 第二步：登录 QQ（QQ 一码双登）
1. 打开应用后，点击左侧（桌面端）或底部（手机端）的 **「我的」** 进入账号页，或直接点击首页快捷入口 **「QQ 一码双登」**。
2. 在弹出的内置登录页中，使用 **手机 QQ 扫码确认**（一次扫码即可同时获取 **DNF 官网活动态** 与 **DNF 助手态**；手机端亦可按需切换快捷/账密登录）。
3. 授权完成后页面会自动关闭，账号卡片出现 **「官网活动 · 已连接」** 与 **「DNF助手 · 已连接」** 绿色标签即表示登录成功。
4. 在首页点击当前账号的头像或昵称，可切换账号或选择 **「添加账号」**。每个账号分别保存登录态、默认角色和战报，账号详情和移除操作在「我的」。
5. 如需将两个已登录助手的本地 QQ 账号设为编年有礼搭档，在账号列表点击 **「编年搭档互绑」**，分别选择账号并确认。绑定前会检查双方的活动资格和搭档状态。在「我的」选择 QQ 账号后，账号详情中的 **「我的搭档」** 会自动显示当前账号的绑定状态、搭档昵称和能匹配的本地 QQ 账号，也可以点击刷新图标。

> 小贴士：**「DNF 道聚城每日聚豆签到」** 若提示需传统 QQ 登录态（`skey/g_tk`），可在「我的」中通过「在线检测状态」检查登录态，或重新「QQ 一码双登」。

### 第三步：绑定默认大区与角色
1. 仍在 **「我的」** 页面，找到 **「默认大区与领奖角色」** 卡片：
   - 方式 A（推荐）：直接点击 **「全服自动找角色」**，自动并发扫描各大区并定位你名下的角色；
   - 方式 B：依次手动选择 **大区组 → 服务器 → 查询角色 → 选择角色**。
2. 选中常用大区和角色后，点击蓝色 **「保存角色」** 按钮（卡片下方会显示 `已保存：大区 · 角色名`）。

> 为什么建议先绑定角色？
> - 以前你在官网手动绑过角色的老活动会继续沿用原绑定角色；
> - **新上线的官网活动** 首次领奖时必须自动提交大区与角色绑定（`ide_bind`），未绑定角色会跳过并提示未保存默认角色；
> - **编年有礼 4.0** 虽会自动查助手主角色 `uniqueRoleId`，但保存默认大区与角色能让全部步骤参数更完整。

### 第四步：一键领奖
1. 返回 **「首页」**，确认顶部的当前账号，点击蓝色卡片 **「领取当前账号」** 执行该账号的已启用活动。切换账号后，已经开始的任务和战报仍归原账号。
2. 在「我的」顶部开启 **「每天自动领取」**，点击「领取时间」右侧的时间按钮设置北京时间的时、分、秒（默认 23:00:00），保持 Windows 客户端运行即可。点击窗口右上角的关闭按钮可将应用隐藏到系统托盘，双击图标恢复窗口，右键图标后点「退出」可关闭应用。到达设定时间后，应用会依次为已登录的账号执行当前启用的活动，结果记入各自的战报。同一个账号当天只会触发一次本地定时领取。
   - Windows 可同时开启 **「开机自动启动」**。登录 Windows 后，应用自动启动并驻留托盘。再次手动启动会恢复已运行的窗口。
3. 也可以按分类（官网活动 / 联动活动 / 心悦 / 道聚城 / DNF助手）筛选，点击任意活动卡片右上角的 **▶** 单独运行某一项活动。

### 第五步（可选）：配置云端定时托管与微信推送
如果你有一台云服务器（如 AWS / 轻量服务器等）并希望每天自动领奖 + 微信收战报：
1. 参考仓库内 [`cloud/`](./cloud) 目录部署 Docker 服务端（支持内置网页控制台管理密钥、定时触发时间与活动规则 JSON 下发）。
2. 打开客户端 **「我的 → 云端定时托管」**，点击 **「设置服务器」**，填写：
   - **服务器地址**（必填，如 `https://your-domain.example/dnf`）
   - **API Key**（必填，服务端 `config.json` 中的托管密钥）
   - **IYUU Token**（选填，按个人 QQ 绑定，用于微信推送该账号战报；留空则不推送）
3. 保存后客户端会自动拉取服务端统一下发的活动规则，点击 **「同步凭据并启动托管」** 即可交给云端每天定时（默认 `12:00 UTC+8`）自动执行；点击控制台里的单号/全量执行时，顶部与「执行战报」页均支持实时刷新查看当前步骤与完整奖励明细。

---

## 核心特性

- **Windows & Android 响应式双端 UI**：
  - **Windows 桌面端**：左侧极简圆润导航栏 + 多列自适应活动大厅 + 实时执行日志，支持窗口缩放；
  - **Android 移动端**：底部导航栏 + 活动分类筛选 + 可展开实时战报面板，单手即可一键领取；
  - 支持 **浅色 / 护眼深色 / 跟随系统** 三种主题切换。
- **QQ 一码双登**：通过内置 WebView 扫一次官方 QQ 二维码，同时完成 **DNF 官网活动（AMS / IDE）** 与 **DNF 助手（App）** 双端登录与本地 Cookie 持久化（Windows WebView2 采用独立可写数据目录并拦截外部 `auth://` Scheme，稳定不卡界面）。
- **区服与角色智能绑定**：自动同步官方全大区列表，支持级联选区选角及 **6 并发全服自动找角色**；执行需要绑角的网页活动时自动检测并绑定默认角色（`ide_bind`）。
- **DNF 助手 · 编年有礼 4.0 全自动**：
  - 自动解析助手 10 位 `uniqueRoleId`；
  - 自动上报未完成的非游戏内日常/周常行为任务（排行、圈子、分享、浏览等）；
  - 自动领取个人与搭档任务经验、助手每日签到礼包与月累签奖励；
  - 调用 `/peak/batchSend/basic` 一键领取全部已解锁等级奖励。
- **多协议通用领奖引擎**：支持 `AMS`、`IDE (x6m5/comm)`、`ide_bind`、`心悦 Ceiba`、`编年有礼 4.0 (dzhu.qq.com)` 以及自定义 `HTTP` 请求，自动计算动态 `g_tk` 与 HMAC-SHA1 签名，支持随机延迟与频控退避重试。
- **云端定时托管与规则下发（`cloud/`）**：基于 FastAPI + APScheduler 的轻量化 Docker 后端，支持多账号独立 IYUU 微信推送、网页控制台实时进度与日志查看、活动规则 JSON 在线热更新下发。
- **跨端内置活动采集器**：在 Windows（WebView2）与 Android（Android WebView）中均可直接打开任意 DNF 活动页，通过注入拦截器自动捕获 `iActivityId` / `iFlowId` / `iChartId` / `sIdeToken` / `Ceiba`，一键保存为可复用规则。

---

## 快速开始（本地开发与构建）

在项目根目录执行以下命令启动 Windows 客户端。当前源码的 Dart 约束为 `^3.14.3`，可以使用自带 Dart 3.14.3 的 Flutter 3.50.3。Windows 构建需要 Visual Studio「使用 C++ 的桌面开发」工作负载和支持创建符号链接的环境。

```powershell
flutter doctor -v
flutter pub get
flutter run -d windows
```

Android 使用 JDK 17 和 Android SDK。连接设备或启动模拟器后，从 `flutter devices` 的输出获取设备 ID，再执行 `flutter run -d <设备 ID>`。平台配置、发布构建、测试和云端本地调试命令见[开发环境](docs/development.md)。

### 模块维护文档

| 文档 | 修改入口 |
| --- | --- |
| [客户端、账号与区服](docs/client.md) | 首页和导航、WebView 登录、角色选择、本地数据 |
| [活动规则与执行](docs/activities.md) | 配置模型、规则来源、执行器、进度和战报 |
| [云端托管](docs/cloud.md) | 客户端接入、FastAPI、定时任务、数据文件和推送 |
| [开发环境](docs/development.md) | Windows、Android、云端环境和验证命令 |

### 云端 Docker 部署（`cloud/`）

```bash
cd cloud
docker build -t dnf-helper-cloud .
docker run -d --name dnf-helper-cloud --restart unless-stopped \
  -p 127.0.0.1:3080:8080 \
  -v /opt/dnf-helper-cloud/data:/data \
  dnf-helper-cloud
```

首次启动会在挂载目录 `/data/config.json` 中自动生成随机 `apiKey`，通过浏览器访问控制台并输入 `apiKey` 即可管理定时计划、账号推送 Token 与下发规则。

---

## 项目结构

```text
├── cloud/                            # 可选 Docker 云端定时托管服务端 (FastAPI)
│   ├── app.py                        # Web API、APScheduler 定时调度、实时进度上报
│   ├── engine.py                     # 云端 Python 协议引擎 (AMS/IDE/Ceiba/编年 4.0)
│   ├── iyuu.py                       # 按账号分组的 IYUU 微信战报格式化与推送
│   ├── storage.py                    # 配置、凭据、活动规则与最近 60 批次战报持久化
│   ├── default_activities.json       # 默认内置下发活动规则
│   ├── static/index.html             # 云端托管 Web 控制台单页应用
│   ├── test_engine.py                # 云端引擎与 API 单元测试
│   ├── Dockerfile & docker-compose.yml
├── lib/
│   ├── main.dart                     # 应用入口与主题切换
│   ├── domain/models/                # 账号、活动、步骤、执行结果领域模型
│   ├── data/services/
│   │   ├── gtk_utils.dart            # Times33 g_tk / hash33 / 模板变量插值
│   │   ├── cookie_jar_store.dart     # 本地持久化 CookieJar 与多域镜像同步
│   │   ├── direct_http_client.dart   # 直连 HttpClient（支持 UTF-8 / GBK 解码）
│   │   ├── auth_service.dart         # QQ 一码双登、OpenSDK 签名、pt4 静默换票
│   │   ├── server_role_service.dart  # 官方区服树解析、ACI 查角与全服并发扫描
│   │   ├── chronicle_engine.dart     # DNF 助手 · 编年有礼 4.0 全自动协议引擎
│   │   ├── ams_engine.dart           # 通用 AMS / IDE / ide_bind / Ceiba / HTTP 引擎
│   │   ├── activity_runner.dart      # 批量任务调度器（随机延迟、重试、中止）
│   │   ├── response_parser.dart      # 腾讯多网关响应归类与道具战报提取
│   │   ├── request_analyzer.dart     # 活动接口抓包规则识别器
│   │   ├── builtin_activities.dart   # 内置活动规则与常用官方入口
│   │   ├── cloud_sync_service.dart   # 云端服务器规则拉取与凭据托管同步
│   │   ├── config_store.dart         # 本地 JSON 配置与历史战报持久化
│   │   └── file_logger.dart          # 本地日志文件落盘
│   └── ui/
│       ├── app_controller.dart       # 统一状态管理（ChangeNotifier）
│       ├── core/                     # 设计系统主题、WebView Cookie 同步与抓包脚本
│       └── features/
│           ├── shell/                # 响应式双端导航壳层
│           ├── dashboard/            # 一键领奖大厅、实时日志与活动编辑器
│           ├── sniffer/              # 内置活动抓包采集器
│           ├── account/              # QQ 账号、角色绑定、云端设置与高级诊断
│           └── auth/                 # 内置 QQ 登录 WebView 页
└── docs/screenshots/                 # README 双端与云端控制台展示截图
```

---

## 开源协议（禁止商用）

本项目采用 **[知识共享 署名-非商业性使用-相同方式共享 4.0 国际许可协议 (CC BY-NC-SA 4.0)](./LICENSE)** 开源：
- 允许个人免费下载、使用、学习、修改与非商业性质分享；
- 严禁任何形式的商业用途（打包售卖、收费代领、闭源商业集成等）。
