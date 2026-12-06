# BIT101 HarmonyOS Android Parity Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** 以 Android `909ef71`（1.4.6）为当前产品参考，保留已完成的 HarmonyOS 功能与验证证据，补齐独立登录、会话续期、学校业务同步和账号隔离的新差距，并完成原有发布、外观与设备验收收尾。

**Architecture:** 保留 HarmonyOS 的 ArkUI 页面和本地 JSON/preferences 存储。认证按 BIT101 社区与校园身份两个业务域建模；校园身份有 inner/webvpn 两种访问模式，Lexue/JXZX 是学校业务会话，不能将教务不可用等同于校园身份失败。新增能力优先落入现有 `services/<domain>`、`services/storage` 和对应页面；凭据及社区密码摘要使用现有安全存储，不照搬 Android 的 Hilt/Room/Compose 分层。

**Tech Stack:** ArkTS、ArkUI、RCP/现有网络封装、`@ohos.data.preferences`、HarmonyOS HUKS/安全凭据能力、Hypium、`devecocli`、现有 DebugCase 工具箱。

**历史交接（2026-12-05）：** [功能对齐交接快照与下一会话提示词](2026-12-05-android-parity-handoff.md)。主任务状态仍以本 Todo 为准，交接文件只记录工作区、证据和接续入口。

**当前执行约束（2026-12-06 更新）：** 用户已重新授权开始剩余真实账号验收，并更正指定测试账号。可使用本地调试凭据和用户提供的短信验证码；正式发布配置仍由用户后续确定。最新执行证据与尚未通过的边界见 [真实账号验收记录](2026-12-06-real-account-acceptance.md)。

**校园业务验收更新（2026-12-06）**　模拟器能访问真实服务时，登录、乐学和教务改动直接用指定账号运行对应 DebugCase，以业务断言和设备 HiLog 的 SUMMARY 验收。历史记录中的“真机后置”仅适用于当前模拟器无法覆盖的场景。本次校园直连已通过，详见 Task 14 的真实校园业务验收记录。

**真实账号批次（2026-12-06 23:50）**　`ACCOUNT_ACCEPTANCE passed=1 failed=0`；三条登录入口及社区统一认证短信接续成功，四域健康 valid。资料原值写回与两页文字显示、三类有内容消息、真实过滤/评论页读取通过；系统消息为空保留 fixture。实际后端暴露的错误分类、409 短信接续、`login_mode` 契约已修复。最终 `entry/build/parity/20261206-233618-805/result.json` passed：本地 589、设备 400、Web 脚本 14、界面集成 13 组，以及 debug/release/ohosTest、隔离、release 分享/话廊/主题通过，无新增崩溃。清单剩余 8 条未勾选（6 条真实场景、2 条延期发布配置）；边界和证据见上述验收记录。

---

## 1. 审计基线

- Android 当前产品基线：`origin/main@909ef7169c5ee1cf486011d4b602ab39ee86cae9`，版本 `1.4.6`（versionCode=12），提交时间 2026-10-27 01:45:45 +08:00。上游：<https://github.com/BIT101-dev/BIT101-Android>。
- Android 本地参考目录：`BIT101-Android/` 的工作分支仍为 `main@6d79f18`（1.4.0）；2026-12-05 仅 fetch 更新远端记录，未快进本地源码。查阅新版须使用 `git -C BIT101-Android show origin/main:<path>`，不能把本地旧文件当作 1.4.6。
- HarmonyOS 本次静态复核基线：`main@fb540aa`（2026-10-18），更新文档前主仓库工作区干净。原始计划基线为 `7f59c96`；历史机器配置和签名问题仅作为历史证据，不得覆盖现有本地配置。
- 本轮对照范围：页面/导航、认证与会话、BIT101 Web、话廊、用户资料、消息、课表/考试/DDL/空教室、地图、设置、版本更新、日志、发布配置和测试。
- 旧结论 `docs/plans/2026-05-29-android-parity-convergence-audit.md` 仅继续作为课表工具证据；其他领域以本文件和最新 Android 源码为准。
- 本轮是静态源码审计。设备验收采用“模拟器优先、真机后置”的统一口径，真机由后续集中回归完成。

### 验收口径（2026-10-17）

- 当前对照采用 Android 1.4.6 的源码、请求契约和状态行为；2026-10-18 及以前的完成记录对应 1.4.0。新增差距单独列出，不能因基线升级或暂时没有设备而回退已有实现证据。
- 有设备交互的功能优先使用 HarmonyOS 模拟器验证：冷启动、页面导航、主题/旋转、WebView 状态、文件选择、系统分享、外链跳转、缓存恢复和错误提示都应尽量建立模拟器证据。
- 模拟器无法覆盖的账号、短信、校园网络、传感器、系统权限和真实后端场景，统一标记为“真机后置”；这类项目不阻塞代码实现、单元测试、fixture 测试和构建检查。
- 真机验证集中在后续回归批次执行。Todo 中的“设备验收”表示模拟器优先的设备验证；只有明确写有“真机后置”的项目才要求用户后续统一补做。
- 构建验证必须区分 ArkTS 编译/打包/包检查与签名/安装：签名配置问题只能阻止设备运行，不能把已经通过的编译、测试和行为对齐标记为失败。
- 状态标记中，功能清单全部为 `[x]` 且本地测试/构建门禁已通过，即表示“实现完成”；模拟器和真机属于独立的设备验收状态，不因设备尚未运行而回退实现状态。

**签名恢复验证（2026-10-17）:** 用户在 DevEco Studio 重新签名后，`devecocli build` 和 `devecocli build --build-mode release` 均完整成功（含 SignHap）；先前 Task 9/12 中记录的 keystore 密码错误已解除，历史失败证据保留。Release 新包通过 `devecocli run --module entry --device 127.0.0.1:5555 --build-mode release --skip-build` 成功覆盖安装并启动到 Huawei_Phone 模拟器（HarmonyOS 5.1.1 API 19），未卸载旧应用；按包名查询未发现崩溃日志。构建、运行与日志证据为 `entry/build/signing-recheck-debug.log`、`signing-recheck-release.log`、`signing-recheck-run.log`、`signing-recheck-device.log`、`signing-recheck-crash.log`。本次仅验证签名构建和安装启动，Task 9/12 的功能交互验收仍待模拟器回归，真实账号和系统联动真机后置。

### Android 更新复核（2026-10-17，历史记录，对应 1.4.0）

本次使用 `git -c http.proxy= fetch origin main` 直连复核了 `BIT101-Android` 的远端分支（本机原代理端口不可用）、提交历史和工作区：当前 `origin/main` 仍为 `6d79f18`（2026-08-06，1.4.0），没有比本计划基线更新的安卓版提交，工作区也没有未提交改动。因此本轮没有新增独立的 Android 功能域或 Task 14，但把最近一批提交逐项映射到现有 Todo，后续实现以这些行为为准：

| Android 提交/更新 | 已确认的产品行为 | 鸿蒙 Todo 落点 |
| --- | --- | --- |
| `4bbae89`、`fa2d6cc`、`90b6fc3` | BIT-Login v4 迁移完成；乐学日历订阅改走 SSO，使用 BIT-Login 4.0.2 | Task 5、Task 6；不得回退到旧的独立登录协议 |
| `a910e33`、`86736e8`、`69e0921`、`f975d5d`、`5320289`、`38a040d` | 图片验证码/短信验证码共享请求总线；会话过期刷新，401 最多重试一次；刷新锁忙时返回 `BUSY`，不清理有效登录态 | Task 5、Task 6 |
| `f471136`、`7528bdb`、`7ef2658`、`b18ab0f`、`2f031fe` | 原生消息中心支持点赞、评论、关注、系统四类消息；横向分页；用户页入口和未读角标；通知顺序及角标显示规则 | Task 7 |
| `1d5fd50`、`9f7ee1f` | “我的关注/粉丝”列表；用户页收起时显示头像和昵称 | Task 8 |
| `e23711a` | 话廊横向滑动默认开启 | Task 9 的默认值与运行时设置 |
| `d1a776f` | 关于页导出应用日志，通过系统分享发送 | Task 10；同时落实敏感字段脱敏 |
| `6d79f18` | Android 版本升级至 1.4.0（`versionCode=6`） | Task 1/10 仅作为对照；鸿蒙必须使用自己的版本号和更新通道 |

当时复核结论：原 13 个任务覆盖了截至 2026-10-17 的 Android 1.4.0 行为。以下 2026-12-05 复核更新当前要求；原有消息分类/角标、横向分页、`BUSY` 刷新语义和日志分享证据继续有效。

### Android 更新复核（2026-12-05，当前基线 1.4.6）

已执行 `git -C BIT101-Android -c http.proxy= fetch origin --prune --tags`。本地 `HEAD...origin/main` 为 `0 5`，差异为 134 个文件、6523 行新增、2353 行删除；`v1.4.6` 标签指向 `909ef71`。本次同时核对了 GitHub Releases API：该仓库 latest Release 仍为 `v1.1.0`，不能将源码标签当作已发布 APK 的证明，更不能作为鸿蒙更新通道。

| 新提交 | 日期（北京时间） | 源码确认的变化 | Todo 落点 |
| --- | --- | --- | --- |
| `b7c7f39` | 2026-10-26 | 认证失败保留会话、关闭 401 响应后单次重试、登录防重复及取消处理 | Task 4/6/13 |
| `de594ca` | 2026-10-26 | 校园与社区独立登录/保存；社区密码与统一认证分流、续期退避；Web 独立 token 同步策略 | Task 3/4/6/13 |
| `8444ff4` | 2026-10-26 | 教学中心响应分类及会话恢复；课表/考试分步同步；DDL 事务、归属和并发保护；空教室当前校历 | 新增 Task 14，关联 Task 4/6/13 |
| `63cb261` | 2026-10-26 | 首次升级一次性重置旧学校会话并保留用户数据；平台/版本请求头；登录页避让状态栏 | Task 1/4/13 |
| `909ef71` | 2026-10-27 | 旧版数据库迁移、学校登录与课程同步兼容修复 | Task 1/14/13 |

证据入口（以下 Android 路径均相对仓库根目录，使用 `origin/main` 读取）：`data/src/main/java/cn/bit101/android/data/repo/{DefaultSchoolLoginRepo,DefaultCommunityLoginRepo,CommunitySessionPolicy,AccountSession,CourseSync,DefaultDDLScheduleRepo}.kt`、`api/src/main/java/cn/bit101/api/service/school/{SchoolLoginService,TeachingCenterResponse,TeachingCenterSession}.kt`、`data/src/main/java/cn/bit101/android/data/net/{DefaultAPIManager,Bit101AuthInterceptor}.kt`、`data/src/main/java/cn/bit101/android/data/database/Migrations.kt`、`features/web/src/main/assets/bit101-session.js`，以及各模块对应测试。

**基线复核范围：** 最初仅更新计划和静态差距；用户随后要求功能优先继续，已实施独立登录首批并执行新测试/构建/设备交互，详见 Task 4。旧完整门禁记录为 2026-10-18 的 311/97 项；本批测试为 335/109 项通过，但完整门禁因历史崩溃记录仍失败。旧 Task 6 的完成状态保留为“1.4.0 已完成”，新增续期要求另行待做；Task 4 改为按域提交，旧“两域都成功”要求明确停止沿用。

## 2. 当前差距总表

本表更新于 2026-12-05；“已实现”依据原任务证据与本次静态复核，“待审计”表示需要补充故障/并发证据，不能直接认定功能缺失。

| 领域 | HarmonyOS 当前状态 | Android 1.4.6 对照及剩余工作 | 落点 |
| --- | --- | --- | --- |
| 发布状态 | 已关闭默认 DebugCase、完成 release 门禁及品牌文案；仍为示例包名/1.0.0 | 正式身份/签名待定；新增平台与版本请求头、旧会话升级策略 | Task 1 |
| 登录与校园身份 | 仍先执行 BIT101 服务端认证，再登录 Lexue，两域都成功才提交 | 改为校园/社区独立入口、按域提交；学校身份与教学中心可用性分开 | Task 4 |
| 短信二次验证 | challenge、弹窗、协议测试及真实 WebVPN+SMS 登录已完成 | 取消和错误验证码的完整交互待验收；按新独立登录边界保留原会话 | Task 5 |
| 登录恢复 | HUKS、401 单次恢复、保守健康检查与登出清理已实现 | 新增社区密码/统一认证分流、JWT 到期策略、持久化退避与前台联网约束 | Task 6 |
| Web 会话 | 已从 TokenStore 安全注入、统一容器并清理登出状态 | 当前注入直接覆盖/删除网页 token；需保留网页独立登录、同账号续期提示 | Task 3 |
| 资料/消息/关注 | 真实资料请求、原生四类消息及角标、关注/粉丝分页已实现 | 设备验收及真实头像/消息/关注数据联动待完成 | Task 2/7/8 |
| 话廊 | 主流程、过滤设置、主评论分页和纯图片评论已实现；开关持久化已有部分设备证据 | 剩余真实内容、过滤、横滑、分页和图片评论交互验收 | Task 9 |
| 课表/考试 | 原生教务接口、缓存、系统日历及卡片已具备，已有 wdkbby 预热 | 同步原子性、写入失败传播、账号校验、考试失败保留需补齐；小数学分已为 number，补回归 | Task 14 |
| DDL/乐学 | 同步、CRUD、完成状态和保留策略已具备；订阅 URL 按用户缓存 | 原始 ICS/事件及 DdlStore 为全局存储；并行写入需改为一致提交、按校园账号隔离并保护并发编辑 | Task 14 |
| 空教室/教学中心 | 校区楼宇、状态/排序/阈值、缓存及预热已具备 | 统一响应分类/单次恢复、当前校历、取消/切号后发布保护需审计和回归 | Task 14 |
| 主页与外观 | 主页、顺序/隐藏、深浅模式、旋转持久化已实现并有部分模拟器证据 | 动态主题能力评估、剩余页面适配和传感器旋转验收 | Task 11 |
| 更新与日志 | 更新策略及设置已实现；日志脱敏/导出和 release 分享打开、取消、重试已有证据 | 鸿蒙独立更新通道待确认；UTF-8 附件及真实分享接收端待验收 | Task 10 |
| 地图/Web 体验 | 缓存、渲染倍率、统一 Web 和恢复策略已实现及自动化验证 | 离线瓦片、视口、Web 历史/滚动、文件选择和外链设备验收 | Task 12 |
| 自动化回归 | 历史完整门禁本地 311 项、设备 97 项通过 | 全 repository/跨域 UI 尚未全覆盖；新增 1.4.6 契约尚无执行证据 | Task 13 |

## 3. 优先级与依赖

2026-12-05 用户确认：功能对齐优先，发布相关需求统一最后处理。原有实现保留，先处理新增代码差距；debug/release 构建仍用于代码验证，不代表开始发布准备。

1. **P0 账号与认证边界**：Task 4 独立登录/按域提交与账号版本保护 → Task 6 社区续期分流和退避 → Task 3 Web 会话同步。Task 5 的短信取消语义随新边界复核。
2. **P0/P1 学校数据可靠性**：Task 14 先统一教学中心响应/恢复，再完成课表、DDL、空教室的提交与隔离；依赖 Task 4 的校园账号身份，但不依赖社区连接成功。
3. **P1 功能体验收尾**：Task 11 主题及剩余已实现功能的模拟器交互。学校账号数据兼容和清理属于 Task 14 的功能正确性，可随实现处理；正式发布迁移方案最后收口。
4. **设备验收**：Task 2/3/5/7/8/9/10/11/12 的可重复交互先跑模拟器；真实账号、校园网络及系统联动集中真机后置。
5. **持续门禁**：每批增量均纳入 Task 13，再运行相关测试、debug/release 构建和受影响的设备用例，不复用旧报告声明新需求通过。
6. **最后处理发布**：功能对齐及可自动化验证完成后，再处理 Task 1 正式包名/版本/签名、平台版本请求头和发布迁移配置，以及 Task 10 正式鸿蒙更新通道/下载地址；这些外部配置不阻塞功能实现。

`P0-B` 中的安全凭据设计是自动恢复的前置；在它完成前不得通过普通 preferences 或 AppStorage 保存明文密码。

## 4. Todo

### Task 1 [P0]: 清理发布阻断和产品身份

**Files:**

- Modify: `entry/src/main/ets/debug/DebugRunner.ts`
- Modify: `entry/src/main/ets/entryability/EntryAbility.ets`
- Modify: `entry/src/main/ets/utils/Logger.ts`
- Modify: `AppScope/app.json5`
- Modify: `entry/src/main/ets/pages/settings/Settings.ets`
- Modify: `entry/src/main/ets/pages/settings/AboutPage.ets`
- Test: `entry/src/test/DebugRunnerContract.test.ets`

**Todo:**

- [x] 先在 `DebugRunnerContract.test.ets` 增加失败用例：默认发布配置不得执行任何 DebugCase。
- [x] 导出纯函数 `shouldRunDebugTarget(target, isDebugBuild)`；只有 debug 构建且 target 非 `NONE` 时返回 true。
- [x] 将 `CURRENT_DEBUG_TARGET` 恢复为 `DebugTarget.NONE`，移除 `EntryAbility.isDebugMode(): true` 这一恒真实现。
- [x] 将 Logger 的调试开关和筛选模式与构建类型绑定；生产包保留 error/fatal，禁止 verbose 网络/认证日志。
- [ ] 确认正式 HarmonyOS `bundleName` 后替换 `com.example.bit101harmonyos`；同步真实 `versionCode/versionName`，不直接照抄 Android versionCode。
- [x] 修正设置页“关于BIT101-Android”、Android GitHub 链接和 Android 品牌文案为 HarmonyOS 项目实际信息。
- [x] 运行单测并用 `devecocli build --build-mode release` 验证 release HAP 不触发 `DebugRunner` 日志。

**1.4.6 增量（客户端实现及替身验证已完成）：**

- [x] 客户端统一添加 X-BIT101-Platform: harmonyos 和应用元数据中的 X-BIT101-Version。HttpClient、RCP、认证、上传及旧课表请求共用处理；学校和相似域移除这些头，社区请求不自动跨域重定向。后端平台名与正式更新契约留在 Task 10。
- [x] 设计版本化、幂等的旧学校会话迁移；只有确认旧 Cookie/预热状态不兼容时才一次性失效，不每次启动重置。迁移保留安全凭据、社区登录、设置、自定义日程和可确认归属的缓存；不可确认归属的数据按 Task 14 处理。补迁移失败/重启重入测试，采用鸿蒙现有 JSON/preferences 格式，不照搬 Room schema。（本轮只迁移无法确认路线和归属的旧 lexue_cookie_jar，保留现有 inner/webvpn 会话，不做全账号重置。）

**Progress (2026-08-31):** 门禁测试、本地测试、debug/release 构建已通过；release 产物元数据为 `buildMode=release, debug=false`。已在 `Huawei_Phone (127.0.0.1:5555)` 用 `devecocli run --build-mode release --uninstall --skip-build` 完成冷启动，HiLog 没有 `DebugRunner START`，也没有应用崩溃日志。现有调试签名 profile 明确绑定 `com.example.bit101harmonyos`，正式包名迁移必须先确定目标 bundleName 并重新申请匹配的签名 profile；当前真实鸿蒙版本仍为 `1.0.0`，未照抄 Android 版本号。

**Acceptance:** 冷启动不发起 debug 网络探测；release 日志中没有 `DebugIT_DebugRunner START`；应用包名、版本和关于页都指向 HarmonyOS 产品。

**Commit:** `fix(app): remove release debug behavior`

### Task 2 [P0]: 把账号资料编辑接到真实后端

**Files:**

- Modify: `entry/src/main/ets/services/user/UserModels.ts`
- Modify: `entry/src/main/ets/services/user/userRepository.ts`
- Modify: `entry/src/main/ets/pages/settings/AccountPage.ets`
- Reuse: `entry/src/main/ets/services/gallery/GalleryService.ts`
- Create: `entry/src/test/UserProfile.test.ets`

**Todo:**

- [x] 为 `PUT /user/info` 定义 `nickname`、`motto`、`avatar_mid` 请求模型和严格响应处理。
- [x] 为 `UserRepository` 增加可注入 HTTP 依赖，先写请求路径、方法、snake_case body 的失败测试。
- [x] 实现 `updateUserInfo()`；非 2xx 和网络错误抛出可展示错误；按 Android `Response<Unit>` 契约接受 2xx 空正文。
- [x] 头像沿用 `GalleryService.uploadImage()` 获取 `mid`，上传成功后再调用 `updateUserInfo()`。
- [x] 删除昵称/签名中的 `setTimeout` 模拟逻辑；只有服务器确认成功后才更新页面和 `TokenStore.user_info`。
- [x] 失败时保持旧头像/昵称/签名，显示“更新失败”并允许重试。
- [x] 把 `handlePickAvatar()` 的 `console.error` 改成已注册的 `Logger` 模块。
- [x] 在模拟器的实际账号组件中，用回环测试后端完成头像 multipart 上传、昵称与签名编辑，冷启动后重新请求并显示一致值。
- [x] [真实账号] 三项资料按原值 PUT 后 GET 核对一致，实际“我”和账号页昵称/签名与正式服务端一致（2026-12-06）；头像 mid 一致，本次未更换头像图片，上传交互沿用已有 fixture 证据。

**Progress (2026-08-27):** Android 参考目录已快进到 `main@6d79f18`。已新增 `UserProfile.test.ets`，覆盖 `PUT /user/info` 路径、方法、三项 snake_case body、`fake-cookie`、2xx 空响应、非 2xx、断网和缺登录态；完整本地测试、debug/release 构建均通过。头像上传现在接受完整 2xx 并销毁请求对象。当前 `devecocli device list` 无活动设备，三项资料和杀进程后的服务端一致性仍待真机验收。

**Acceptance:** 杀进程重启后资料仍为新值；断网修改不会提示成功；头像上传失败不会把本地 URI 当成远端头像持久化。

**Commit:** `fix(account): persist profile edits to backend`

### Task 3 [P0]: 修复 BIT101 Web 会话桥接和注入安全

**Files:**

- Modify: `entry/src/main/ets/components/web/WebPage.ets`
- Modify: `entry/src/main/ets/pages/ForumPage.ets`
- Modify: `entry/src/main/ets/pages/WebBrowserPage.ets`
- Modify: `entry/src/main/ets/services/storage/tokenStore.ts`
- Create: `entry/src/main/ets/components/web/WebSessionModel.ts`
- Create: `entry/src/test/WebSessionModel.test.ets`

**Todo:**

- [x] 写失败测试证明 `fake_cookie` 必须来自 `TokenStore`，不能依赖未初始化的 `AppStorage.fakeCookie`。
- [x] 新增 `WebSessionModel`，从真实 TokenStore 加载用户名、fake cookie 和可选安全凭据状态。
- [x] 使用 `JSON.stringify`/结构化参数生成注入脚本，禁止把 cookie、学号或密码直接拼进 JavaScript 字符串。
- [x] 页面开始加载前准备会话，页面完成后注入 `localStorage.store.fake_cookie`，再触发一次受控 reload 或站内状态刷新。
- [x] 无安全凭据时禁用成绩页密码自动填充，不使用空的 `AppStorage.password` 伪装此能力。
- [x] 合并 `WebPage` 与 `WebBrowserPage` 的公共能力：文件选择、外链判定、后退、加载/错误状态和统一域名策略。
- [x] 游客 BIT101 网页保活、Web 容器重建历史和滚动、系统文件选择、外链和下载路由均已设备验收；容器重建和文件流程使用本机网页，不注入正式账号。
- [ ] [真实账号] 验收 BIT101 网页独立登录态与成绩页的真实校园会话。

**1.4.6 增量（实现已完成，真实网页交互待验收）：**

- [x] 记录上次同步的原生账号/token 修订；原生会话未变化时保留网页独立登录、注册/找回密码获取的 token，也不重新注入网页已拒绝的旧 token。原生为空且未发生退出/切号时，不无条件删除网页登录态；保持可信同源限制和结构化注入。
- [x] 同账号原生续期提供刷新提示，由用户确认或下次整页加载时应用，保护未提交表单；原生退出/切号立即更新并重载，阻止旧账号内存状态继续使用。补独立网页 token、网页拒绝 token、续期、切号、登出与迟到注入的回归。

**Progress (2026-08-27):** 已新增 `WebSessionModel.test.ets`，覆盖 TokenStore 会话来源、恶意特殊字符安全编码、登出清理、无密码注入、可信域名防 substring 绕过和通用浏览器同源策略。`WebPage` 在会话准备后才创建 WebView，仅向 HTTPS `bit101.cn` 注入并受控刷新一次；`WebBrowserPage` 已复用相同容器。完整本地测试、debug/release 构建通过；当前无活动设备，登录态、文件选择、外链与成绩页仍待真机验收。

**1.4.6 Web 增量验证（2026-12-05 12:34）：** WebSessionModel 按社区账号读取 token，等待认证提交后再取一致快照。注入脚本在可信 HTTPS 页面内再次校验准确 origin，以持久 marker 和当前文档标记判断原生变化；原生未变时保留网页独立登录/注册/找回密码 token，网页已拒绝的 token 不再强灌，原生初始为空也不删除网页登录。TokenStore 持久化后发 CommunitySessionEvents 通知；同账号续期显示“登录状态已续期，刷新后生效”和“刷新”按钮，用户确认或整页加载时应用。账号变化/原生 token 移除立即同步、清历史并刷新；同步失败撤销当前 Web 并显示重试。重新进入时按账号/登出修订失效旧浏览快照，续期保留历史。注入前后核对页面、会话修订和加载代数，脚本拒绝迟到旧修订；登出等待存活及刚离开的页面已发送脚本完成，再清 WebStorage，防止旧写回。读取会话失败不创建 Web；多个文档共享 marker 已更新时，当前文档仍可收到续期提示/刷新。

最终证据：entry/build/parity/20261205-123108-907/。本地 **384 项**、Huawei_Phone 模拟器 **173 项**全部通过（Failure=0、Error=0、Ignore=0）；新增 scripts/Test-WebSession.cjs 已接入 Test-Parity，直接执行实际生成脚本的 **14 项**行为测试全部通过，覆盖独立网页 token、拒绝 token、续期/表单保留、多页面、换账号、token 清除、迟到脚本、坏存储和同源检查。debug/release/ohosTest 签名构建成功；release 进程 2455 存活，本次日志未命中 DebugRunner START/JSERROR/Uncaught/Fatal，分享两次打开/取消通过。完整 result.json 仍 **failed**，仅因既存 2026-10-18 LIFECYCLE_TIMEOUT；未清除/豁免历史记录。未输入真实密码、短信或清已有账号；全部代码仍未提交，正式发布配置未动。

设备 suite 覆盖原生会话/导航 fixture 和既有 UI，不将其冒充真实 WebView 登录/续期按钮交互验收；真实网页状态、文件选择和外链仍按上述设备项补验。过程批次 20261205-122826-550 有登录路径 UI 更新前即检查旧开关导致一失败一错误，已改为等待专属控件出现后再检查旧开关，并在最终批次通过；20261205-122458-760 是中间代码结果，不作为最终证据。

**Acceptance:** 登录后首次打开“网”即为已登录状态；特殊字符不会破坏注入脚本；登出后 Web localStorage/cookie 同步清理。

**Commit:** `fix(web): bridge persisted login into web sessions`

### Task 4 [P0]: 校园与社区独立登录、按域提交并区分失败类型

**Files:**

- Modify: `entry/src/main/ets/services/auth/LoginCoordinator.ts`
- Modify: `entry/src/main/ets/services/auth/bit101LoginFlow.ts`
- Modify: `entry/src/main/ets/services/auth/authRepository.ts`
- Modify: `entry/src/main/ets/services/auth/LoginHealthService.ts`
- Modify: `entry/src/main/ets/services/storage/tokenStore.ts`
- Modify: `entry/src/main/ets/services/storage/LexueCookieStore.ts`
- Modify: `entry/src/main/ets/services/storage/SchoolCookieStore.ts`
- Test: `entry/src/test/LoginCoordinator.test.ets`
- Test: `entry/src/test/LoginHealth.test.ets`

**1.4.0 历史完成项（不是当前两域绑定要求）：**

- [x] 写失败测试：学校登录失败、BIT101 登录失败、日历同步失败、教务预热失败分别应留下什么状态（按旧两域绑定策略，新增策略见下）。
- [x] 实现旧版 staging：BIT101 和 school 核心域均成功后一次性提交（1.4.6 已替代此产品策略，不继续作为验收要求）。
- [x] 实现旧版核心域失败回滚且保留登录前有效会话；新流程将此保护缩小到各自认证域。
- [x] 为错误增加 `invalid_credentials`、`sms_required`、`captcha_required`、`rate_limited`、`network_transient`、`server_transient` 分类。
- [x] 修改 `LoginHealthService.checkLogin()`：临时网络/DNS/5xx 只能报告 unknown/degraded，不能清空登录态。
- [x] 只有明确的 401/凭据失效或用户主动登出才清理对应域；JXZX 异常不得连带清空 BIT101/Lexue。
- [x] 给登录、健康检查和刷新增加单实例互斥，防止页面并发触发重复登录和状态覆盖。
- [x] 保留当前“日历同步/教务预热失败不阻断核心登录”的产品策略，并在测试中固化。

**1.4.6 增量（实现与替身验收已完成，真实账号集中后置）：**

- [x] 将校园身份、BIT101 连接状态及各自账号/凭据独立存储和展示；登录页提供校园账号、BIT101 统一认证、BIT101 密码登录路径。仅社区登录不解锁校园功能，社区失败不回滚校园身份。
- [x] 校园登录先直接验证学校身份并按域提交，再尝试连接社区；连接未结束时允许“进入校园”，取消该社区尝试且保留校园状态。BIT101 统一认证沿用服务端验证/注册链，不能额外执行本机学校登录或修改已存学校密码。
- [x] 独立表示“校园身份已验证、教学中心暂不可用”的部分成功；不再以 Lexue 完整会话或教务权限作为校园身份成功的唯一判据。仅有教务业务失败不允许伪造身份成功；认证已验证后才可保留身份/安全凭据并提供稍后重试。
- [x] 用账号修订号/取消信号保护所有登录、刷新及后台同步的提交；失败或取消保留原账号有效状态，退出/切号后旧请求不得覆盖新状态。同一域的提交和回滚仍须一致。
- [x] 登录页增加校园成功/社区连接中的明确反馈，验证加载及短信弹窗期间状态栏避让、防重复提交和取消行为。
- [x] 更新登录/健康检查/刷新测试：校园成功社区失败、仅社区登录、教务权限拒绝、取消社区连接、切号迟到结果、跨存储提交失败；记录可重复的模拟器证据，真实账号真机后置。

**Progress (2026-08-27):** 已完成 staging 登录结果、核心会话一次性提交与回滚、失败类型分类、保守健康检查清理和登录/健康检查 single-flight；`LoginPage` 现在只显示安全失败文案并按失败类型记录日志，不再展示原始异常或响应内容。新增/更新登录回归测试、完整本地测试、debug/release 构建均通过。当前无活动设备，真实账号登录、断网保留会话和跨存储故障回滚仍待真机/故障注入验收。

**独立登录首批进展（2026-12-05）：** 已接入校园账号、BIT101 统一认证、BIT101 密码三条入口。校园先认证并独立保存学校 Cookie/账号，社区失败仅返回未连接；社区登录仅写社区账号/token，不修改学校凭据。学校成功后先处理用户安全保存选择，再尝试社区连接；页面提供“进入校园”，取消后的社区结果不得提交。“我”页校园单独登录时显示社区未连接并保留退出入口。学校操作重试条件不再依赖社区连接；社区 401 普通密码恢复不再调用学校登录，社区凭据错误不删除学校安全凭据。增加 AuthenticationSession 修订与串行提交，退出使旧登录/健康检查结果失效；跨账号登录当前要求先退出，暂不支持直接切号。

- [x] 首批：三条登录入口、校园先提交、社区失败保留校园状态、独立社区账号/token 写入及学校操作解除社区依赖。
- [x] 首批：学校成功即可进入校园、取消后阻止迟到社区 token 提交、校园单独登录的个人页退出入口。
- [x] 首批：按恢复域分开调用学校/社区认证，社区密码失败不清学校凭据；退出修订号和持久化串行保护。

**首批验证（2026-12-05）：** `scripts/Test-Parity.ps1 -Device 127.0.0.1:5555` 的最新证据目录为 `entry/build/parity/20261205-101342-619/`。本地 335 项、设备 109 项全部通过（Failure=0、Error=0、Ignore=0）；debug/release 和 ohosTest 签名构建通过。Huawei_Phone（HarmonyOS 5.1.1 API 19）覆盖安装，保留已有登录账号；UI 验证校园/社区统一认证/社区密码入口切换、保存开关按路径显示及返回，未输入密码、未发送验证码。登录管理入口允许已有账号进入登录页，UI 套件和分享脚本兼容已登录的设置图标，未退出或清空已有会话。release 冷启动进程存活，无 DebugRunner START 或 JSERROR/Uncaught/Fatal 命中；系统分享两次打开/取消通过。

**门禁限制：** 最终 `result.json` 仍为 failed：崩溃检查返回模拟器内已有的 `sysfreeze-…-20261018132600`，故障时间 2026-10-18 13:26，原因 LIFECYCLE_TIMEOUT；未删除历史记录或降低判定规则，不将全流程称为 passed。当前启动阶段未见新崩溃命中。首轮 `20261205-100826-841` 及手动重试因旧 UI 套件假设游客页面，3 个 UI 用例失败；已修复已登录导航选择并在最新批次验证 109 项全部通过。独立本地+debug/release 门禁 `20261205-100627-001/result.json` 为 passed；设备批次各阶段以最新目录日志为准。未创建新 commit。

**身份/业务分离进展（2026-12-05）：** 新增 SchoolIdentityPolicy，只有可信 CAS TGC/CASTGC（域名和过期检查）或绑定预期 WebVPN callback 的 ST 才视为本次身份已验证；HTTP 200、JSESSIONID、未完成短信/图形验证和未知响应不得放行。SSO 身份验证与 Lexue 连接拆为两步；身份成功后独立提交并允许安全保存，即使 WebVPN 落地、乐学或教学中心暂不可用也返回业务警告，不回滚校园身份。账号页独立显示校园身份、BIT101、乐学和教务，业务健康失败不清校园身份。已保存身份表示上次认证成功，不表示学校所有业务会话当前有效；旧账号按已保存 username+mode 兼容。真实学校协议与启用 SMS 的现场回归仍后置。

- [x] 第二批：校园身份与 Lexue/教学中心可用性分离，业务失败保留身份及已选择保存的凭据，未知认证结果拒绝提交。
- [x] 第二批：账号页分域状态、仅社区登录时资料来源、检查失败保留状态，以及部分连接时的登录管理和退出入口。

**身份批次证据：** 本地 340 项通过；debug 和 ohosTest 构建通过。`entry/build/parity/20261205-103230-597/` 首轮设备套件因超过 60 秒没有最终汇总，未计为通过；以 180 秒时限复跑 `device-tests-retry.log`，111 项通过（Failure=0、Error=0、Ignore=0），执行 68 秒，包含账号页四状态和三种登录切换，未修改真实账号。脚本设备套件时限增至 180 秒，仍校验完整汇总，工具调用可返回 session ID。早期 339 项本地+debug/release 证据为 `20261205-103053-154/result.json`（passed）。

**2026-12-06 收口：** wdkbby 首页、配置、语言资源与目标应用均完成预检，业务 Cookie 仅在预检通过后持久化。登录按退出修订与认证域版本拒绝旧结果；跨存储提交逐步回滚，回滚单步失败仍继续恢复其余存储。上述实现与本机故障/设备替身已验收，真实账号端到端组合按下项后置。

- [x] [真实账号] 校园独立、社区密码、社区统一认证三入口及真实服务拒绝；统一认证短信成功后取得社区会话，四域健康均 valid，ACCOUNT_ACCEPTANCE passed=1 failed=0（2026-12-06）。
- [ ] [真实账号] 第二个可用账号切号后的端到端状态；现有旧模拟器账号已保留，未用无凭据的账号冒充切号成功。

**Acceptance（1.4.6）：** 校园与社区状态分别真实可见；校园成功且社区失败时可进入校园功能，仅社区成功不能访问校园功能。每个域的提交失败不污染已有会话，退出/切号后旧请求无权提交；断网健康检查保留状态，明确失效才按域恢复。

**Commit:** `fix(auth): make multi-domain login transactional`

### Task 5 [P0]: 支持学校短信二次验证

**Files:**

- Modify: `entry/src/main/ets/services/school/SchoolAuthService.ts`
- Modify: `entry/src/main/ets/services/lexue/BitSsoSession.ts`
- Modify: `entry/src/main/ets/services/lexue/BitSsoAuto.ts`
- Modify: `entry/src/main/ets/pages/LoginPage.ets`
- Modify: `entry/src/main/ets/pages/Index.ets`
- Create: `entry/src/main/ets/services/auth/SmsChallengeCoordinator.ts`
- Create: `entry/src/main/ets/services/school/SchoolSmsProtocol.ts`
- Create: `entry/src/main/ets/components/auth/SmsVerificationDialog.ets`
- Create: `entry/src/test/SmsChallengeCoordinator.test.ets`
- Create: `entry/src/test/SchoolSmsProtocol.test.ets`
- Extend debug: `entry/src/main/ets/debug/LoginCoordinatorCase.ts`

**Todo:**

- [x] 先对照 Android `SchoolLoginService.kt` 和 BIT-Login v4 行为，记录学校 SSO 触发 SMS 时的请求、掩码手机号、purpose、提交与取消协议；没有抓到协议证据前不猜接口。
- [x] 用可挂起的 `SmsChallengeCoordinator` 建立单个 pending request，写提交、取消、重复提交和并发请求测试。
- [x] 学校浏览器式 CAS 登录遇到 SMS challenge 时上抛结构化请求并等待输入，而不是要求用户预先填写固定验证码字段；inner 与 WebVPN 共用该协议。
- [x] 在应用根层挂载全局验证码对话框，使前台登录和后台恢复共用同一交互。
- [x] 区分 WebVPN 图片验证码与学校 SMS 验证码，重命名当前 LoginPage 字段和提示，避免概念混淆。
- [x] 后台静默恢复遇到 SMS 时返回 `interaction_required`，只在前台允许弹窗。
- [x] 用测试账号完成一次需要 SMS 的 WebVPN 设备登录，并验证 Lexue 日历导出可用。
- [x] 设备验证取消短信后未完成的认证域不提交新状态、旧账号有效状态保留；已独立成功的其他域按 Task 4 保留，不能再以“两域必须一起回滚”判断失败。（设备使用实际登录组件和本地认证替身，无真实短信发送。）
- [x] 验证错误短信验证码有明确反馈且允许安全重试。（设备使用实际登录组件和本地认证替身，无真实短信发送。）

**Acceptance:** 需要二次验证的账号可完成登录；取消、安全超时和错误验证码都有明确反馈；后台任务不会无界等待 UI。

- [x] [真实账号] 后端 409 短信挑战 → 原生弹窗 → 新验证码 → proof → 社区登录已通过；旧验证码提交失败后新一轮重试成功。
- [ ] [真实账号] 短信取消后的现场验证，以及明确 sms_rejected 错误的完整 UI；ACCOUNT_SMS 本次未再获得挑战而失败，不计通过。

**Progress (2026-08-31):** 已按 Android 与 BIT-Login 最新源码实现 `getPhoneNumberByUserId -> sendSmsCode -> checkToken -> 二次 CAS 表单`，混合加密使用 HarmonyOS `CryptoArchitectureKit` 的 `RSA2048|PKCS1` 与现有 AES/ECB/PKCS7；inner 和 WebVPN 首登均改走可识别 challenge 的浏览器式 CAS 协议。新增 coordinator 与协议测试，覆盖安全字段、提交、取消、空值、重复结算、并发拒绝、host 栈、超时、非交互快速失败、HTML 解析、相对 WebVPN callback、旧验证码仍有效响应、payload/form 构造和 CAS 401 失败分类；`Index` 根页和 `LoginPage` 均挂载全局宿主，UI 只接收掩码手机号，`LoginCoordinatorCase` 也会安全提示当前待输入的 purpose/掩码手机号。本地 `hvigorw test --no-daemon`、`devecocli build --build-mode debug`、`devecocli build --build-mode release` 均通过。2026-08-31 在 `Huawei_Phone (127.0.0.1:5555)` 运行普通 `LOGIN_COORDINATOR`，结果为 `bit101Ok=true`、`schoolOk=true`、`mode=inner`；随后在设备通过代理访问 WebVPN，并用启用 SMS 的测试账号完成真实短信输入，`BIT_SSO_LEXUE_WEBVPN` 日志为 `SUMMARY ... passed=1 failed=0 duration=6178ms`，`isFullyLoggedIn=true`，且成功导出以 `BEGIN:VCALENDAR` 开头的日历。另一次不输入验证码的运行在 120 秒后返回 `SmsChallengeTimeoutError`，验证了安全超时。验收中发现 `0x0 Blank` 宿主会被 ArkUI 裁掉，已改为透明、不可命中的稳定挂载节点。当前仍缺取消后无部分会话以及错误验证码的设备证据，因此 Task 5 尚不能整体勾选。

**Commit:** `feat(auth): support school sms verification`

### Task 6 [P0/P1]: 安全凭据与过期会话自动恢复（实现及替身验证完成，真实生命周期后置）

**Files:**

- Create: `entry/src/main/ets/services/storage/SchoolCredentialStore.ts`
- Create: `entry/src/main/ets/services/auth/LoginRefreshCoordinator.ts`
- Modify: `entry/src/main/ets/services/auth/LoginCoordinator.ts`
- Modify: `entry/src/main/ets/services/auth/LoginHealthService.ts`
- Modify: `entry/src/main/ets/core/network/bit101Session.ts`
- Modify: `entry/src/main/ets/pages/settings/AccountPage.ets`
- Create: `entry/src/test/LoginRefreshCoordinator.test.ets`
- Create: `entry/src/test/SchoolCredentialStoreContract.test.ets`

**Todo:**

- [x] 先用 HarmonyOS 官方安全存储/HUKS 能力完成最小 spike：密钥不可导出，备份排除的缓存文件中只保存密文、nonce 和版本（缓存清理后需重新登录）。
- [x] 实现 `save/get/clear`；凭据不得进入 AppStorage、普通 preferences、日志、dumpSnapshot 或备份。
- [x] 登录页明确告知并提供“安全保存用于自动恢复”开关；默认策略由产品确认，不能隐式降级成明文。
- [x] `LoginRefreshCoordinator` 实现 `SUCCESS/FAILED/INTERACTION_REQUIRED/BUSY`，并发时复用或快速返回。
- [x] 网络层仅在明确认证失败时触发一次刷新并重试一次，禁止无限重试。
- [x] 错误密码清凭据；网络超时、限流、服务端临时错误和 SMS 需求保留凭据。
- [x] 登出同时清理凭据、BIT101 token、学校 Cookie 和 Web 会话数据。
- [x] 将 `debug/local.secret.ts` 及其 DebugCase 依赖移出源码树并改为 debug 专用设备文件运行时读取，确保 Release HAP 不包含测试凭据字面量（2026-10-18 已完成隔离和产物扫描，见收尾记录）。

**1.4.6 增量（实现与替身验证已完成，依赖 Task 4）：**

- [x] 将社区恢复与校园恢复分开；现有 `BackgroundLogin` 调用全域 `LoginCoordinator` 的路径改为按失效域恢复，不因社区 401 重登学校/重拉课表。凭据清理仅作用于明确拒绝的对应域，不因社区密码错误删除校园密码。
- [x] 社区普通密码登录成功后才将其摘要视为“已验证社区密码”，通过 HUKS 安全存储保存；统一认证成功不证明学校密码等于既有社区密码。无摘要时可尝试学校密码摘要，普通失败不得自动切到服务端 WebVPN。
- [x] 按 JWT `exp` 安排续期：token 可用直接复用，不轮询 `/user/check`；到期不足 60 秒且有学校凭据时走统一认证。缺失/未知格式 token、未到期却收到 401 或无学校密码时走普通登录；JWT 仅用于时序判断，不代替服务端验证。
- [x] 持久化普通失败的 30 分钟/2 小时/24 小时退避，以及统一认证失败的 1/2/4/8 天退避；遵守更长 `Retry-After`。发请求前预留间隔，重启/取消不绕过冷却，已排定的统一认证续期在 token 被清后仍保留，成功统一认证后至少 24 小时再自动续期。手动操作可显式绕过冷却。
- [x] 自动检查只在前台且有网络时运行，定时器只判断本地条件；并发刷新共享一次认证和结果。401 业务最多重试一次，及时释放旧响应；检查认证与业务等待的资源隔离，避免调度资源耗尽。明确凭据/交互错误暂停自动尝试，500、超时、限流不得当作密码错误。
- [x] 用可注入时钟、网络/前后台状态与认证替身覆盖上述分流、冷却持久化、取消、并发、失败分类和退出/切号；保留 HUKS、单次重试及 release 凭据隔离门禁。

**Acceptance:** 会话过期后普通 API 操作最多自动修复一次；设备存储中搜不到明文密码；登出后无法恢复旧凭据。

**Commit:** `feat(auth): securely restore expired sessions`

**社区续期首批进展（2026-12-05）：** 新增 CommunitySessionPolicy 与 CommunityRecovery，接入现有 HttpClient 的 401 单次恢复入口。可读取的 JWT 到期不足 60 秒且有保存的学校密码时走统一认证；未知/缺失 token 或未到期却被 401 拒绝时走普通登录，无普通失败转统一认证的兜底。普通失败 30 分钟/2 小时/24 小时，统一认证 1/2/4/8 天，优先更长 Retry-After；发请求前持久化账号归属、次数、冷却及 renewalPending，重建恢复器仍遵守冷却，并发请求共享结果。成功统一认证保留至少 24 小时自动续期间隔。明确凭据/交互拒绝暂停；临时故障保留学校凭据，退出清 retry 状态，修订号拒绝迟到元数据。

- [x] 续期首批：JWT 时序判断、401 分流、两套失败计数/持久化冷却、Retry-After、请求前预留和并发共享。
- [x] 续期后续：已验证社区密码摘要通过 HUKS 独立缓存文件保存并优先用于普通续期；仅普通密码登录成功才保存，缺少学校凭据时也可独立恢复社区。登录页默认关闭的社区保存选择、退出清理、账号匹配和摘要不重复哈希均已接入。
- [x] 续期后续：EntryAbility 前台/后台/销毁连接每 30 秒检查；仅有经过系统验证的网络且处于前台才按本地到期/冷却策略续期。不轮询 `/user/check`；可用 token 不解密凭据、不发认证请求。手动登录暂停自动检查，退出或生命周期变化阻止旧结果及后续统一认证步骤。
- [x] 续期第三批：RCP bit101Session 接入社区 401 单次恢复；与 HttpClient 共用请求发出时的账号、登出修订和 rejected token 校验，同账号已更新 token 直接复用，退出/账号变化及恢复期间登出不重发旧请求。
- [x] 续期第三批：健康检查按修订与社区/学校版本共享，取快照等待正在提交的会话，旧检查不能清掉后来提交的新会话；不同账号/路径/凭据选择的登录不错误合并。
- [x] 登录、社区恢复、健康检查、学校同步及资料异步保存的账号/域版本和退出修订保护已覆盖；HUKS 密文经新进程读回验证。
- [ ] [真实账号] 集中验收真实 token 到期、交互验证码、凭据撤销及重登后的完整业务恢复。

**RCP / 请求账号边界与健康检查第三批（2026-12-05）：** `bit101Session` 复用 CommunityRecovery/AuthRetryHook，只有 HTTPS BIT101 的带凭据明确 401 才恢复，消费响应并关闭 RCP transport 后最多重试一次；保留 body/query/headers/timeout，不修改调用方 headers，不向学校和相似域自动注入社区凭据。HttpClient 与 RCP 在请求前记录账号、登出修订及 rejected token，恢复前后核对当前会话；同账号已更新 token 直接复用，不重复认证，退出再登录同账号也不能重发旧请求。CommunityRecovery 在解密凭据/预约冷却前再验证请求快照。

健康检查增加社区/学校写入版本，取快照先等待当前串行提交，网络等待不持有提交队列；仅同修订/版本检查共享结果，清理时逐域核对版本。旧失效结果不清掉后来提交的新 token 或学校 Cookie。LoginCoordinator 仅共享参数、路径和回调完全一致的请求，不将不同登录错误合并。新增 CommunityRequest fixture 直接覆盖两条请求封装及健康检查，另补恢复器请求快照和登录并发参数回归；未重写摘要存储与定时器。

**第三批最终验证：** `scripts/Test-Parity.ps1 -Device 127.0.0.1:5555`，证据 `entry/build/parity/20261205-115943-944/`。本地 **379 项**、Huawei_Phone 模拟器 **168 项**全部通过（Failure=0、Error=0、Ignore=0）；debug/release/ohosTest 签名构建通过。release 覆盖冷启动进程 7703 存活，本次日志无 DebugRunner START 或 JSERROR/Uncaught/Fatal 命中，分享面板两次打开/取消通过，未发送外部消息。最终 `result.json` 仍 **failed**：`release-crash.log` 返回既存 2026-10-18 13:26 LIFECYCLE_TIMEOUT；未删历史记录、未豁免门禁。覆盖安装保留已有账号，CURRENT_DEBUG_TARGET=NONE；未读取真实调试凭据、未执行真实密码/短信认证、未创建 commit，正式发布配置未改。首次新增 fixture 因 ArkTS 类型限制失败的 `20261205-115450-629` 及中间 377/166 项批次 `20261205-115546-396` 保留，均不作为最终代码的证据。Task 3 Web 独立 token/续期提示和 Task 14 学校同步/账号隔离尚未在本批实现。

**社区摘要与前台续期进展（2026-12-05）：** 新增 CommunityCredentialPolicy 与 CommunityAutoRefresh。普通密码登录完成社区 token 提交后，按页面独立默认关闭开关保存/清理社区密码摘要；独立文件 `cacheDir/secure-community-digest-v1.json` 沿用 HUKS AES-GCM 密文、原子替换及缓存不备份策略，统一认证路径不触发摘要保存。普通恢复优先同账号已验证摘要，其次使用用户已保存的学校密码摘要；只有普通请求成功才提升为已验证社区摘要。摘要直接发送协议值，不二次 MD5。安全存储读取故障各域独立处理，退出删除两套凭据，健康检查 token 失效保留社区账号及冷却以支持仅社区账号续期。

前台每 30 秒检查使用系统默认网络和 NET_CAPABILITY_VALIDATED；后台、销毁和手动登录暂停定时器，异步网络检查和后续认证步骤校验生命周期修订，防止后台继续验证/注册/提交。已发出的单个 HTTP 请求不能撤回，后续步骤和状态提交会被阻止；冷却预约保留。可用 token 的检查不读取解密凭据，也不访问 `/user/check`。本批未扩展 RCP 业务恢复，相关项继续未勾选。

**摘要/前台续期最终验证（2026-12-05）：** 最新批次 `entry/build/parity/20261205-110633-135/`：本地 356 项、Huawei_Phone（HarmonyOS 5.1.1 API 19）设备 145 项全部通过（Failure=0、Error=0、Ignore=0）。覆盖摘要密文存储契约、成功后保存/失败不提升、同账号优先/跨账号拒绝、普通续期不二次哈希、统一认证不覆盖摘要、前后台/网络状态、手动登录暂停、生命周期中断后停止 verify/register/提交，以及有效 token 不解密凭据。UI 验证社区保存开关仅在密码路径出现、默认关闭，切换不改变真实账号会话。现有 HUKS 设备加解密证据继续复用，本批未用真实密码执行登录或短信，也未现场写入用户摘要文件。debug/release/ohosTest 签名构建全部通过；release 覆盖冷启动进程 24171 存活，日志没有 DebugRunner START 或 JSERROR/Uncaught/Fatal 命中，系统分享两次打开/取消通过。最终 result.json 仍为 failed：崩溃检查返回既存 2026-10-18 13:26 LIFECYCLE_TIMEOUT；未清历史记录、未豁免门禁。未创建新 commit，正式发布配置未变。

**本批最终验证（2026-12-05）：** 最新证据 `entry/build/parity/20261205-105157-391/`：本地 346 项、Huawei_Phone（HarmonyOS 5.1.1 API 19）设备 135 项通过，Failure=0、Error=0、Ignore=0；包含身份 proof、部分成功、账号页四状态、社区续期分流/冷却持久化/并发/Retry-After/退出迟到保护，以及已有业务 fixture/UI。debug/release/ohosTest 签名构建通过。release 覆盖启动进程 10366 存活，日志无 DebugRunner START 或 JSERROR/Uncaught/Fatal 命中，系统分享两次打开/取消通过。最终 result.json 仍 failed：`release-crash.log` 返回既存的 2026-10-18 13:26 LIFECYCLE_TIMEOUT，未清除或豁免历史记录，不宣称完整门禁通过。未输入真实账号凭据、未触发短信、未创建新 commit。

**过程记录：** 新增续期 fixture 首次遇到 ArkTS 对对象展开和 Error 结构类型的限制，已修正并在上述 346/135 项批次通过；此前 `20261205-104914-459` 失败日志保留，后续 `20261205-105019-328` 的 344 项及 debug/release 为 passed，最终以上述更新批次为准。

**Task 6 基础进展（2026-10-17）:** 新增 SecureCredentialStore（加密后才写入、串行 save/get/clear、字节缓冲清零）、HuksCredentialCipher（HUKS 内 AES-256-GCM 密钥、随机 12 字节 nonce、固定 AAD、版本化密文）及缓存目录平台存储适配器（不参与备份，缓存淘汰后需重新登录）。新增 LoginRefreshCoordinator 和单次重试辅助函数：SUCCESS/FAILED/INTERACTION_REQUIRED/BUSY，仅显式 invalid_credentials 清凭据。尚未接入登录页面、网络层、登出或健康检查，未启用自动恢复；HUKS 实际设备往返、密钥不可导出和篡改拒绝尚待验证，故本任务不新增完成勾选。早期 4 项新增状态机测试使全套 299 项成功；新增存储测试后首次报告为 300 项中 1 Error（本地系统 UTF-8 桩返回空数据），测试改为注入独立 codec 后，连续两次运行均遇到测试运行器 No port available，报告时效门禁拒绝旧报告，最终全量测试尚未通过。最终 release 签名构建成功。证据：entry/build/credential-debug.log、credential-release.log、credential-tests.log。

**Task 6 基础复核（2026-10-17）:** 测试运行器端口问题本次未再复现，全套 300 项两次通过（Failure=0、Error=0、Ignore=0）。新增 CredentialCase，在 Huawei_Phone 模拟器执行实际 HUKS 加密/解密、重建适配器读取、随机 nonce、篡改拒绝和密钥导出拒绝断言全部通过。设备发现 isKeyItemExist 在密钥不存在时可能抛 12000011，已仅对该错误执行创建，其他错误继续上抛。平台工厂改为共享 store，确保多个调用者的 save/clear 共用串行队列。调试目标已恢复 NONE。设备证据：entry/build/credential-device-log.txt、credential-device-run.log；本地测试：credential-tests.log。凭据平台存储尚未在设备做完整文件写入/重启读取，登录/网络/登出仍未接入；不将整个安全存储或自动恢复标为完成。

**Task 6 登录接入进展（2026-10-17）:** 登录页新增默认关闭的安全保存开关，成功登录后先清旧账号凭据，再按选择保存；失败明确提示。初始化共享凭据仓库及非交互后台 LoginCoordinator。HttpClient 仅对 HTTPS bit101.flwfdd.xyz、带 fake-cookie 的明确 401 响应触发恢复，成功后换新 cookie 只重试一次；短信/验证码要求手动登录，BUSY 不清状态。手动登录和 TokenStore.clear 等待正在进行的刷新结束，避免刷新晚到覆盖退出；TokenStore.clear 同时删除安全凭据，“我”页登出改用统一学校/Lexue 会话清理。新增保存选择测试，全套 301 项通过；debug 签名构建通过。CredentialCase 在模拟器实际验证密文文件写入、解密读取、无明文字段及 clear，通过后恢复 NONE；日志 entry/build/credential-file-log.txt。最终 release 构建及安装日志为 credential-login-release.log / credential-login-run.log。仍待 WebView 全量登出清理、真实账号过期恢复/短信验收、跨进程文件恢复与 Release 测试凭据构建隔离；学校 RCP 网络路径未统一接入自动刷新，Task 6 继续保留未完成。

**Task 6 Web 登出进展（2026-10-18）:** 统一登出新增 WebLogout：先通知并等待全部存活 WebPage 停止加载、撤销异步会话工作、清空历史/滚动恢复并卸载 Web，再清理 WebCookieManager 和 WebStorage。清理失败明确抛错，避免假报成功；通过修订号阻止登出前异步 session.load 在登出后重新创建 Web。新增 2 项清理事件回归，全套 303 项通过（Failure=0、Error=0、Ignore=0）；debug/release 签名构建通过，release 模拟器安装启动通过。日志：entry/build/web-logout-tests.log、web-logout-build.log、web-logout-release.log、web-logout-run.log。未验证真实账号 Web 登录态退出效果，Release 测试凭据隔离及学校网络刷新仍未完成，Task 6 不整体勾选。

**收尾（2026-10-18）:** 用户明确真机测试后置。学校课表/考试、DDL、空教室设置的统一操作入口，仅在健康检查明确 invalid 时尝试已保存凭据恢复，成功后复查健康并最多重试一次；unknown/degraded 不触发恢复。新增两项学校恢复回归，全套 305 项通过（Failure=0、Error=0、Ignore=0）。全部调试账号 Case 改为运行时读取应用 filesDir/debug-credentials.json，读取前强制校验 debug 构建；本机 local.secret.ts 移至源码树外 .local-debug/ 并忽略，未提交也未输出真实值。最终签名 release HAP 逐成员扫描，未发现两个本机凭据字面量（UTF-8/UTF-16LE）或 local.secret 引用。release 签名构建通过；日志 task6-final-release.log、task6-final-tests.log。Task 6 按实现及自动化口径完成；真实账号失效恢复、短信、跨进程凭据恢复及完整登出交互集中后置，不冒充已验收。存储采用缓存文件而非 preferences，以排除系统备份；缓存被淘汰后要求重新登录。

### Task 7 [P1]: 实现原生消息中心和未读角标

**Files:**

- Create: `entry/src/main/ets/services/message/MessageModels.ts`
- Create: `entry/src/main/ets/services/message/MessageRepository.ts`
- Create: `entry/src/main/ets/pages/MessagePage.ets`
- Create: `entry/src/main/ets/components/message/MessageList.ets`
- Modify: `entry/src/main/ets/pages/MePage.ets`
- Modify: `entry/src/main/resources/base/profile/main_pages.json`
- Create: `entry/src/test/MessageModels.test.ets`
- Create: `entry/src/test/MessageRepository.test.ets`

**Todo:**

- [x] 为 `/messages/unread_num`、`/messages/unread_nums`、`/messages?type=&last_id=` 建立严格模型和分页游标测试。
- [x] 实现点赞、评论、关注、系统四个 tab，每类独立缓存、刷新、加载更多和错误状态。
- [x] 复刻 Android 的目标解析规则：`poster{id}` 进入帖子，`user{id}` 进入用户，关注消息 fallback 到来源用户。
- [x] 在“我”页增加消息入口和总未读角标；0 不显示，超过展示上限时使用 `99+`。
- [x] 打开/刷新消息后重新拉取分类型和总未读数，避免角标停留旧值。
- [x] 为 loading、空列表、失败、分页末尾分别实现稳定状态，不把单条消息垂直居中。
- [x] [真实账号] 点赞首批 24 条/次批 23 条无重复，评论 7 条、关注 2 条可读取；系统分类为空，保留该类有内容 API fixture；本次设备为 API 20 模拟器。
- [x] 本轮设备用真实消息组件显示四类本机消息、独立内容和未读角标；API fixture 保留分页、空响应、失败与去重覆盖。

**Progress (2026-10-17):** 新增 MessageRepository、严格 snake_case 消息/未读模型、独立分类分页状态机、共享进程内 UnreadStore 和 MessagePage。按 Android 顺序展示点赞/评论/关注/系统，支持横滑及点击切换、分类缓存、刷新、空态、加载更多和错误重试；GET 成功后重新获取总数及分类未读数。“我”页新增消息入口，零值隐藏计数、超过 99 显示 99+，退出/游客状态清理未读。跳转优先 link_obj，再 obj，再关注来源用户；不执行任意外部链接。游标分页去重、重复游标停止、刷新/退出后丢弃旧响应，401 跳统一登录。新增 9 项回归，全套 295 项成功（Failure=0、Error=0、Ignore=0）；debug/release 签名构建通过，release 在 Huawei_Phone（127.0.0.1:5555）覆盖安装启动成功，未发现应用崩溃日志。证据为 entry/build/message-tests.log、message-debug.log、message-release.log、message-run.log、message-crash.log。当前仅完成安装启动，消息页手势、真实账号四类消息、入口布局和角标变化尚未完成设备交互验收，Task 7 不整体标记完成。

**Acceptance:** 四类消息可分页浏览并跳到正确对象；“我”页角标与服务端一致；切 tab 不重复丢失已加载数据。

**Commit:** `feat(message): add native message center`


### Task 8 [P1]: 实现关注/粉丝列表并补齐用户页动作

**Files:**

- Modify: `entry/src/main/ets/services/user/userRepository.ts`
- Create: `entry/src/main/ets/pages/FollowListPage.ets`
- Modify: `entry/src/main/ets/pages/MePage.ets`
- Modify: `entry/src/main/ets/pages/UserDetailPage.ets`
- Modify: `entry/src/main/resources/base/profile/main_pages.json`
- Create: `entry/src/test/FollowList.test.ets`

**Todo:**

- [x] 增加 `/user/followers?page=` 和 `/user/followings?page=` repository 方法与分页去重测试。
- [x] 将“我的粉丝”和“我的关注”做成同一页面的两种 mode，支持刷新、加载更多、空态和失败重试。
- [x] “我”页的关注/粉丝计数可点击进入对应列表；列表项进入用户详情。
- [x] 从用户详情返回后刷新关注关系和数量，避免取关后旧值残留。
- [x] 消息任务完成后，在“我”页一起验证设置、消息、关注/粉丝三个入口不会互相遮挡。（本机资料替身下核对四个入口可见且边界无交叠。）

**Progress (2026-10-17):** 新增 Followers/Followings repository 方法、严格数组解析、共用 FollowListPage 和可注入分页状态机；按用户 ID 去重并更新重复用户资料，空页才判定结束。刷新和加载更多失败保留已有列表、重试原页，刷新或退出后旧请求不得覆盖；401 进入统一登录并携带 mode，登录页保留 redirectParams。“我”页计数可进入两类列表，列表项进入用户详情；关注/取关成功触发关系事件，返回列表时刷新、同步刷新个人计数，并防止重复点击关注。9 项回归覆盖接口、缺少登录、HTTP/解析错误、去重/结束、失败重试、并发/取消、会话过期和事件释放；本地测试 258 项通过（Failure=0, Error=0），debug/release 构建通过。当前模拟器未登录业务账号，真实关注/取关与列表返回交互仍需账号验收，未把 Task 8 整体标记完成。

**Acceptance:** 关注/取关后计数与列表一致；分页无重复；未登录访问时进入统一登录流程。

**Commit:** `feat(user): add follower and following lists`

### Task 9 [P1]: 补齐话廊设置和本地内容屏蔽

**Files:**

- Create: `entry/src/main/ets/services/storage/GallerySettingsStore.ts`
- Create: `entry/src/main/ets/services/gallery/GalleryFilter.ts`
- Create: `entry/src/main/ets/services/gallery/FilteredPager.ts`
- Create: `entry/src/main/ets/pages/settings/GallerySettingPage.ets`
- Modify: `entry/src/main/ets/pages/settings/Settings.ets`
- Modify: `entry/src/main/ets/pages/PostPage.ets`
- Modify: `entry/src/main/ets/pages/SearchPage.ets`
- Modify: `entry/src/main/ets/pages/PosterDetailPage.ets`
- Modify: `entry/src/main/ets/pages/UserDetailPage.ets`
- Modify: `entry/src/main/ets/components/gallery/CommentInputDialog.ets`
- Modify: `entry/src/main/ets/components/gallery/ImagePickerGrid.ets`
- Modify: `entry/src/main/ets/components/gallery/MoreCommentsSheet.ets`
- Modify: `entry/src/main/ets/services/gallery/PosterListState.ets`
- Modify: `entry/src/main/ets/entryability/EntryAbility.ets`
- Modify: `entry/src/main/ets/services/gallery/PosterRepository.ts`
- Modify: `entry/src/main/ets/services/gallery/ReactionService.ts`
- Modify: `entry/src/main/resources/base/profile/main_pages.json`
- Create: `entry/src/test/GalleryFilter.test.ets`
- Create: `entry/src/test/GallerySettings.test.ets`
- Create: `entry/src/test/GalleryComments.test.ets`

**Todo:**

- [x] 建立默认值：隐藏机器人 false、搜索隐藏机器人 false、隐藏 UID 列表空、隐藏匿名 false、严格模式 false、允许横滑 true。
- [x] 列表请求按 Android 语义传 `hide_bot`：推荐/热门/最新受总开关控制，搜索还需搜索子开关，关注流不做本地用户屏蔽。
- [x] 对推荐/热门/最新/搜索做本地 UID/匿名过滤；加载更多必须继续请求直到填充页面或服务端结束，避免“过滤后看似到底”。
- [x] 详情评论过滤被隐藏用户；严格模式同时过滤其他人对被隐藏用户的回复。
- [x] 为帖子详情主评论增加独立的 page、加载中和结束状态；首次和切换排序时从第 0 页重置，滚动到底继续分页并按评论 ID 去重，失败后可重试，不能请求一页就固定显示“没有更多评论了”。
- [x] 评论发送条件改为“有非空文字或至少一张上传成功的图片”；允许发送空文字的纯图片评论，并在图片仍上传中或全部失败时给出明确状态。
- [x] 用户详情增加隐藏/取消隐藏动作；设置页能查看并移除隐藏用户。
- [x] `PostPage` 横滑手势由设置控制，但 tab 点击始终可用。
- [x] 设置变更立即刷新当前列表，不要求重启。

- [x] 2026-12-06 在 API 19 模拟器验证横滑设置冷启动恢复。关闭横滑后拖过帖子保持当前标签，点击“最新”仍可切换。开启横滑后从“推荐”左滑进入“最新”。测试后恢复原设置。
- [x] 本机 HTTP fixture 驱动原生列表和详情，验证隐藏/取消隐藏后帖子和主评论刷新、主评论跨页，以及空正文的 multipart 图片上传与评论提交。
- [x] [真实账号] 正式后端最新帖子 10 条，屏蔽样本作者后 9 条；评论首批与后续空页及评论作者屏蔽通过。热门接口当前可返回合法空数组，不能以热门空列表判定失败。
- [ ] [真实账号] 图片评论发送；本次未向其他用户公开帖子发送测试评论。

- [x] 模拟器自动化验收已通过：设置页、登录页往返、五个话廊开关即时变更/重开恢复；本地与设备回归门禁分别为 316 项和 98 项，真实账号数据、发帖/评论写操作和真机仍后置。

**Progress (2026-10-17):** 新增 GallerySettingsStore（默认值、落盘成功后发布变更、写入失败保留旧设置）、话廊设置页和用户主页隐藏/取消隐藏入口。对照 Android DefaultPosterRepo / GalleryIndexViewModel / PosterViewModel：推荐/最热/最新传总开关对应的 hide_bot，搜索同时依赖搜索子开关；关注流不应用本地 UID/匿名过滤。帖子、主评论和更多回复共用可注入 FilteredPager：过滤后继续请求直到补足一页或服务端空页，ID 去重，失败保留数据与游标、点击重试，刷新/排序切换和离页取消旧请求。主评论显式从 page=0 开始，滚动到底继续加载，不再固定声称已到底；子评论和严格回复过滤同样生效。设置变更刷新已挂载列表；横滑默认开启，关闭后标签点击仍可切换。评论支持纯图片，上传中/失败有明确提示；图片上传改用稳定 uploadId 定位，规避 ArkUI 代理对象引用导致上传状态卡住。

**Validation (2026-10-17):** 新增 GalleryFilter / GallerySettings / GalleryComments 三组 14 项回归，覆盖字段映射、请求参数、非 2xx/异常响应、设置恢复及失败、关注流例外、递归严格过滤、跨页补足、去重、失败重试、并发/取消、排序刷新及纯图片请求体；完整本地测试 272 项通过（Failure=0, Error=0）。devecocli debug/release 均通过 ArkTS 编译和 PackageHap/PackingCheck，但 SignHap 报 11014003 keystore password was incorrect；当前配置解密密码经本机 keytool 验证也无法打开对应 keystore。未修改机器签名配置、未卸载应用，Huawei_Phone（127.0.0.1:5555）上的本轮 UI/账号验收未执行。Task 9 保留设备验收未完成。

**Acceptance:** 隐藏用户后其内容从指定流和评论中消失；关注流仍按 Android 策略显示；清除屏蔽后内容可恢复；主评论可完整分页加载；纯图片评论可成功发送。

**Commit:** `feat(gallery): add filtering preferences`

### Task 10 [P1]: 实现真实版本更新和日志反馈

**Files:**

- Create: `entry/src/main/ets/services/version/VersionModels.ts`
- Create: `entry/src/main/ets/services/version/VersionService.ts`
- Create: `entry/src/main/ets/services/storage/AboutSettingsStore.ts`
- Create: `entry/src/main/ets/services/log/LogExportService.ts`
- Create: `entry/src/main/ets/services/log/LogBuffer.ts`
- Create: `entry/src/main/ets/services/log/LogShareTarget.ts`
- Modify: `entry/src/main/ets/pages/settings/AboutPage.ets`
- Modify: `entry/src/main/ets/entryability/EntryAbility.ets`
- Modify: `entry/src/main/ets/utils/Logger.ts`
- Modify: all production files reported by `rg -n "console\\." entry/src/main/ets --glob '!**/debug/**'`
- Create: `entry/src/test/VersionModels.test.ets`
- Create: `entry/src/test/AboutSettings.test.ets`
- Create: `entry/src/test/LogExport.test.ets`

**Todo:**

- [x] 对 `/version` 响应建立 `min_version_code/name`、`version_code/name`、`url`、`msg` 解析和更新策略测试；证据见 2026-10-17 进展及 Task 13 版本契约 fixture。
- [ ] 确认后端 HarmonyOS 独立版本通道、平台命名和真实更新地址，并验证平台/版本请求头与响应匹配；源码 `v1.4.6` 标签和该仓库的旧 GitHub Release 均不能代替鸿蒙更新信息。
- [x] 实现手动检查、启动自动检查、忽略普通版本和最低版本强制更新策略（设备交互待验收）。
- [x] 持久化 `autoDetectUpgrade`、`ignoredVersion` 和最后成功检查时间；失败时显示真实失败，不提示“已是最新”。
- [x] 通过系统浏览器打开更新 URL；强制更新不可普通忽略，空链接、非法协议及 APK 链接回退项目主页（真实鸿蒙更新通道及跳转仍待验收）。
- [x] 设计 HarmonyOS 可获得的应用日志导出方式；导出前对 cookie、token、学号、手机号和 URL query 中敏感字段脱敏。
- [x] 接入系统分享文本日志，失败后可重试。系统分享面板与接收文件的设备验收见下文。
- [x] 将生产模块中的 `console.*` 迁移到 Logger，并把新模块同时注册到 `TARGET_MODULES`/`ALL_MODULES`。
- [x] release 模拟器系统分享面板打开、取消及再次打开已验证；证据见 Task 13 的 2026-10-18 `release-share.log`。
- [x] API 19 release 关于页关闭“自动检查更新”后冷启动，开关仍关闭，恢复原值后再次核对。证据在 `entry/build/about-update-cold.log`。
- [x] 2026-12-06 在 API 19 模拟器通过 release 关于页导出日志，在系统分享面板选择“另存为”，保存至 Download。从系统文件管理器落盘的附件读回 258 字节，以严格 UTF-8 解码核对中文标题与范围说明。接收文件留存于 `entry/build/share-received-20261206.txt`。

**Progress (2026-10-17):** 已新增 `VersionModels`、可注入的 `VersionService`、`AboutSettingsStore` 和共享 `UpdateChecker`，接入 Index 启动检查及关于页手动检查。自动检查开关、忽略版本和最后成功检查时间持久化；普通版本可稍后/忽略，低于最低版本时禁止普通忽略；失败或平台不明时不再假报“最新”。仅接受显式 `harmonyos`/`ohos`/`openharmony` 响应，默认 Android 契约无平台字段时返回“暂未提供鸿蒙版更新信息”；这是客户端保护，尚未确认后端提供鸿蒙通道。新增 12 项解析/更新策略/请求/设置恢复与写入失败测试；完整本地测试 228 项通过（Failure=0, Error=0），`devecocli` debug/release 签名构建通过。当前无活动设备，弹窗、设置开关重启恢复和系统浏览器跳转仍需设备验收。真实鸿蒙更新地址、无 URL 时的后续引导和日志导出继续保留未完成状态，Task 10 尚未整体完成。

**日志进展（2026-10-17）:** 关于页新增“导出诊断日志”，Logger 在写入前统一脱敏，并保留最多 300 条、98304 个 UTF-16 字符的内存日志（单条最多 4096 字符）；包含凭据字段的整条消息省略，HTTP URL、长号码等单独替换。沿用 debug 白名单/release 仅 error/fatal 的策略，导出范围明确为本次运行，不包含历史进程或系统日志。点击后生成缓存目录中的单个 UTF-8 文本文件，以 Share Kit 应用文件 URI 拉起系统分享；未在后台发送日志，写入/分享失败可重试，重复导出会合并。剩余生产 `console.*` 及备份 Ability 的直接 HiLog 已迁到 Logger，新模块已注册。新增 8 项回归覆盖凭据/嵌套 JSON/URL/号码脱敏、容量限制、release 门禁、快照、空日志、失败重试和并发导出；完整本地测试 236 项通过（Failure=0, Error=0），debug/release 签名构建通过。当前 `devecocli device list` 无活动设备，分享面板和接收端文件待验收；Task 10 仍受真实鸿蒙更新通道和设备验证限制，尚未整体完成。

**Acceptance:** 后端返回新版本时展示真实版本/说明/链接；自动检查开关重启后保留；分享出的日志不含凭据。

**Commit:** `feat(settings): add updates and log export`

**补充验证（2026-10-17）:** 更新 URL 为空、不安全协议、无效格式或 APK（含编码扩展名）时，更新按钮改为前往项目主页；补回归测试。release 包在 API 19 模拟器实测诊断日志系统分享面板，显示 UTF-8 文本附件，取消后可重新导出。尚未核验接收端文本内容，设备验收项继续保留。

### Task 11 [P1]: 让主页、主题和旋转设置真正生效

**Files:**

- Create: `entry/src/main/ets/services/storage/PageSettingsStore.ts`
- Create: `entry/src/main/ets/services/storage/ThemeSettingsStore.ts`
- Modify: `entry/src/main/ets/pages/PageEnum.ets`
- Modify: `entry/src/main/ets/pages/Index.ets`
- Modify: `entry/src/main/ets/pages/settings/PagesSettingPage.ets`
- Modify: `entry/src/main/ets/pages/settings/ThemeSettingPage.ets`
- Modify: `entry/src/main/ets/entryability/EntryAbility.ets`
- Create: `entry/src/test/PageSettings.test.ets`
- Create: `entry/src/test/ThemeSettings.test.ets`

**Todo:**

- [x] 将页面枚举收敛为 Android 对应的 5 个真实入口：Schedule、Map、BIT101Web、Gallery、Mine；移除 Home/Schedule/DDL 映射到同一 tab 的历史兼容混乱，必要时写迁移函数。
- [x] 写失败测试：保存的 `home_page` 必须成为冷启动选中 tab；隐藏主页和隐藏 Mine 必须拒绝。
- [x] `Index.aboutToAppear()` 无显式 route 参数时读取 home page，而不是固定 `Schedule`。
- [x] 页面顺序/隐藏/主页统一改用 store，避免页面自己反复调用 `PersistentStorage.persistProp()`。
- [x] 持久化 `darkThemeMode(system/light/dark)` 和 `autoRotate`，启动前恢复并实际应用。
- [x] 评估鸿蒙壁纸取色/动态主题能力；依据当前官方文档/SDK，未确认普通应用在目标 API19 上可靠获取壁纸色的公共路径；保留无实现开关移除状态，不将系统深浅色当作壁纸动态取色。详见 docs/2026-12-05-theme-capability.md。
- [x] 在 `EntryAbility`/窗口阶段应用 color mode 和方向策略；系统模式变化时实时响应。
- [x] 清除大量固定 `#FFFFFF/#F7F7F7/#2563EB` 对主题的硬编码阻断点，优先处理 Index、设置、消息、用户和话廊主页面。（保留有意使用的课程分类色、身份品牌色、图片预览黑底与遮罩；完整真实内容视觉仍按后续集中回归。）
- [x] 2026-12-05 本批补卷切换栏、DDL 列表/紧迫度卡片/编辑器、空教室状态、课表详情与自定义弹窗、日期/节次/FAB 的深浅资源；我和设置的错误文本改语义色。课程分类色和图片/遮罩等有意固定色保留，未宣称全量业务视觉验收完成。

**Progress (2026-10-17):** 新增五入口模型、旧别名去重迁移、PageSettingsStore、ThemeSettingsStore 和可注入的主题控制器。首屏加载前恢复主页，合法路由参数优先；保存落盘成功后才更新导航，主页与 Mine 禁止隐藏。深浅模式使用 ApplicationContext.setColorMode，旋转使用主窗口 setPreferredOrientation；保存或运行时应用失败会回滚，禁止并发覆盖。Index、用户头部、话廊列表/评论的主要固定背景与文字颜色改用系统资源。游客和资料加载失败页补设置入口。13 项新增页面/主题/更新链接回归测试使本地测试达到 249 项通过（Failure=0, Error=0）。release 包在 Huawei_Phone（HarmonyOS 5.1.1 API 19）验证地图主页冷启动、隐藏网页入口、深/浅模式立即切换、主题和旋转重启恢复、关闭旋转窗口策略 1、开启策略 8；尚未用传感器模拟验证横竖转换，也未完成所有业务页深色视觉验收。动态主题和全量视觉适配继续保留，Task 11 不整体勾选。

**深色适配进展（2026-10-17）:** 帖子详情正文、主评论/子评论、引用回复、顶栏/底栏、加载/空态、排序和更多操作弹层改用系统主题资源；昵称和可点击正文组件默认颜色同步适配。保留图片预览黑底和遮罩。最终 release 签名构建通过，在 Huawei_Phone（127.0.0.1:5555）覆盖安装启动成功，未发现应用崩溃日志；debug 签名构建在补齐引用回复背景前通过。证据见 entry/build/detail-theme-debug.log、detail-theme-release.log、detail-theme-run.log 和 detail-theme-crash.log。本轮为颜色资源适配，没有新增单元测试；真实帖子及各弹层深浅色视觉交互尚待验收，Task 11 全量适配项仍保留未完成。

**编辑/举报主题进展（2026-10-17）:** 发帖/编辑的标签、输入提示、创作者声明及标签弹窗，举报的正文、加载/错误、类型选择、输入区和页头/页尾，以及更多评论的警示颜色改用系统语义资源。举报类型选中圆点改为圆角 Row 背景，移除 API 26 Shape.fill 兼容警告。debug 签名构建在最后一轮输入/警示颜色调整前通过，最终 release 签名构建通过，Huawei_Phone 模拟器覆盖安装启动成功，未发现应用崩溃日志。证据见 entry/build/editor-theme-debug.log、editor-theme-release.log、editor-theme-run.log、editor-theme-crash.log。仅颜色与选中指示器适配，没有新增单元测试；发帖/举报真实后端行为和深浅色交互仍待验收，Task 11 全量适配继续保留。

**主题收尾进展（2026-10-18）:** 将“我”和用户详情的空态/加载/分页提示、游客说明，以及课表和空教室设置弹窗的错误提示，从固定灰色/红色改为系统主题语义颜色；`devecocli build` 和本地 311 项测试均通过。仍有其他页面及图片/遮罩等刻意使用的固定颜色，Task 11 的全量主题适配继续保留。

**外观收尾实现（2026-12-05，提交第九批后接续）：** 用户要求先提交一次：第九批课表/卡片改动已提交为 `ce1a3bc`（`fix(schedule): 保证课表快照恢复与卡片发布一致性`），提交后工作区干净，未推送。本批是新的未提交改动，不自动创建第二个提交。

审计 Index、消息、用户和话廊主页面的现有系统语义颜色，继续保留；将残余“卷”中的固定中性背景和文字改为系统资源：ScheduleShell 切换栏、课表头部/侧栏/FAB、课程/考试/自定义详情与编辑弹层、FreeClassroomPage、DDL 列表与编辑器及我/空教室设置的错误文本。新增 base/dark 配对资源用于切换轨道、状态底色、DDL 紧迫度与完成状态，补 item_title_font 的暗色变体。DDL 连续变色保留原 deadline ratio，通过两层主题颜色合成，避免深色仍白底；空教室保留空闲/占用语义，其新增文字对比度在深浅色下均超过8:1。未全局替换课程分类色、彩色卡片的白字、遮罩或图片预览黑底，也没有扩大到真实业务内容全量视觉验收。

新增 `docs/2026-12-05-theme-capability.md`，记录 devecocli 官方本地文档和当前 SDK 检索结论：wallpaper.getColors 从 API9 起废弃，壁纸管理有系统应用边界，当前未确认普通应用 API19 的可靠公共壁纸取色路径。不引入系统权限、过期接口或假的动态主题开关；系统语义色与跟随系统深浅色仍是现有可交付能力，不宣称等同壁纸取色。

新增设备 ThemeRuntime 用例，从当前 UIAbility 的窗口/API/资源管理器检查浅色、深色、系统模式、PORTRAIT/AUTO_ROTATION_RESTRICTED 方向策略及真实 Preferences 保存值，结束恢复原设置。新增 `scripts/Test-ParityTheme.ps1` 接入门禁 release-theme 阶段，真实设置页切换深浅、核对 theme-page/schedule-shell/ddl-list-page/ddl-editor/free-classroom-page 已解析底色、保存两模式各5张截图与布局，分别冷启动核对模式与旋转设置持久化，并验证“跟随系统”可选。此脚本只打开/取消 DDL 编辑器，不创建/修改业务数据；最后恢复测试前主题与旋转选择，不修改设备全局主题。

构建/启动/日志使用 devecocli，UI dump/click/截屏和测试安装/aa test 为 CLI 缺失能力的 hdc 回退。单独 debug 主题脚本已在 entry/build/theme-preview 完成并恢复原设置，最终完整门禁证据另记，不将该预览替代最后源码。新增颜色资源不编写镜像实现的单元测试。

全量真实内容视觉、DDL 卡片真实数据的完成/渐变显示、日期/时间选择器和所有详情弹层交互、传感器实际横竖转换、系统主题自动变化、壁纸动态取色以及不同机型/大字号仍待后续；窗口方向策略和模式选择恢复不冒称传感器验收。Task11整体与全量颜色适配大项继续保持未完成。

**2026-12-05 外观批次最终验证：** `entry/build/parity/20261205-230544-527/result.json` 为 **passed**，commit=ce1a3bc、dirty=true；本地 **573项**、5557设备 **373项**、Web脚本 **14项**全过（Failure=0、Error=0、Ignore=0）。debug/release/ohosTest构建安装、release冷启动/存活（初始PID 13136）、分享两次打开/取消、新增release-theme交互及崩溃检查共**16阶段**通过，初始日志无DebugRunner START/SUMMARY、JSERROR/Uncaught/Fatal，最终崩溃检查No crash logs found。

新增设备真实窗口用例通过，确认方向策略与配对颜色资源。release主题脚本实际点击设置页，亮/深各5组PNG和布局存在theme/，两次冷启动恢复对应主题与autoRotate选择，System可选，原跟随系统/autoRotate=false最终恢复。人工查看 `theme/appearance-comparison.png` 的设置/DDL编辑器/空教室六图对照；10张原图+合成图SHA-256在theme/sha256.json。截图只涵盖游客/无数据/编辑初始态，不声称真实DDL卡片/所有弹层视觉已验收。未创建日程/DDL数据或改变账号/设备全局主题。

225208与225444两份失败报告保留：新增测试分别误用ApplicationContext取窗口、测试HAP资源ID；已修为当前UIAbility上下文和主应用资源名读取，最终373项全过，不豁免新用例。单独debug脚本预验证保留在theme-preview，不代替最终release结果。无真实凭据/密码/SMS、卸载/账号重置、签名发布改动；只按用户要求提交之前一批为ce1a3bc，本批新改动未提交。Task11全量视觉/实际传感器旋转及Task14真实卡片/跨进程/校园业务仍按边界后续验收。

**Acceptance:** 将“图”设为主页后冷启动进入地图；主题和旋转设置重启后保留并真正改变窗口行为；现有页面配置可迁移不丢失。

**Commit:** `fix(settings): apply page and theme preferences`

### Task 12 [P2]: 收敛地图和 Web 容器体验差距（实现及无需账号的设备验收完成）

**Status:** 地图磁盘缓存、离线绘制与视口恢复，以及 Web 容器重建/历史/滚动、系统文件选择和外链下载路由完成模拟器验收；真实账号的网页和成绩状态另列 Task 3。

**Files:**

- Modify: `entry/src/main/ets/components/map/MapCanvas.ets`
- Modify: `entry/src/main/ets/services/map/TileCacheService.ts`
- Create: `entry/src/main/ets/services/map/TileCachePlatform.ts`
- Create: `entry/src/main/ets/services/map/MapSettingsModel.ts`
- Modify: `entry/src/main/resources/rawfile/map.html`
- Modify: `entry/src/main/ets/components/web/WebPage.ets`
- Create: `entry/src/main/ets/components/web/WebNavigationModel.ts`
- Modify: `entry/src/main/ets/pages/ForumPage.ets`
- Modify: `entry/src/main/ets/pages/Index.ets`
- Modify: `entry/src/main/ets/pages/WebBrowserPage.ets`
- Modify: `entry/src/main/ets/utils/Logger.ts`
- Create: `entry/src/test/MapSettings.test.ets`
- Create: `entry/src/test/WebNavigation.test.ets`
- Modify: `entry/src/test/List.test.ets`
- Extend debug: `entry/src/main/ets/debug/MapDebugCase.ts`

**Todo:**

- [x] 明确地图设置是“地图 zoom”还是 Android 的“渲染倍率”；修改标题和值域，禁止当前 1..19 zoom 冒充 1..5 缩放倍率。
- [x] 为瓦片增加明确的缓存容量和过期策略；网络失败时优先展示有效缓存。
- [x] 保留 HarmonyOS 已有的视口记忆优势，并测试异常/旧值归一化。
- [x] 实现页面独立、仅进程内的 URL、历史和滚动状态保存；保留现有懒加载后常驻的论坛 Web，切 tab 时不主动刷新。
- [x] 统一页面加载、错误、后退、文件选择、外链和下载策略。
- [x] 修复地图设置面板和 Web 原生背景的主题适配。
- [x] API 19 模拟器验证近期瓦片离线读回和磁盘缓存重建。MAP DebugCase 从实际缓存重开后零网络请求返回 PNG。设备测试在专用目录清除磁盘缓存，验证原服务重新建目录并写入，新服务在断网替身下读回新瓦片。
- [x] 地图缩放由 16.0 调至 13.9 后冷启动恢复 13.9。论坛页滚动后切到地图再返回，Web 节点标识、URL 和四个可见内容锚点的位置均一致。证据为 `entry/build/map-cold-zoom.txt` 和 `entry/build/forum-tab-state.log`。
- [x] 在地图界面验证离线瓦片绘制和中心位置恢复，验证 Web 容器重建后的历史和滚动、文件选择、外链及下载跳转。

**Progress (2026-10-17):** 地图设置明确为“地图缩放级别”，范围 1.0..19.0；旧视口、异常坐标和非有限 zoom 统一归一化，移除依赖固定延迟的恢复。瓦片由原生异步请求拦截接入磁盘缓存，保留 7 天、总量 10 MB、单片上限 1 MB；校验地址和 PNG 签名，优先读取有效缓存，合并同片并发请求，写入前淘汰旧片，存储失败仍可使用新网络响应。Web 使用页面独立的内存状态保存 URL、历史（上限 512 KB）与滚动位置，论坛继续由 Index 常驻，系统返回和工具栏返回共用安全后退策略；主框架错误才显示整页错误，文件选择复用公共处理，HTTP(S) 下载和外链交系统处理，失败提供提示。异步会话注入增加页面生命周期和当前 URL 校验。

**Validation (2026-10-17):** 新增 14 项地图/Web 回归测试，本地总计 286 项通过（Failure=0, Error=0），覆盖缓存过期、容量、离线重建、损坏、存储失败、并发和导航策略；报告为 `entry/.test/default/intermediates/test/coverage_data/test_result.txt`，日志为 `entry/build/map-web-tests.log`。对实际 `map.html` 的 Node VM 桥接冒烟验证 zoom 边界、异常输入和校区坐标；真实瓦片端点抽查返回 HTTP 200、10848 字节有效 PNG。`devecocli build` 与 `devecocli build --build-mode release` 均通过 CompileArkTS、PackageHap、PackingCheck，但 SignHap 均因现有 `11014003 Init keystore failed / keystore password was incorrect` 失败，完整构建未通过；日志分别为 `entry/build/map-web-debug-build.log` 和 `entry/build/map-web-release-build.log`。MapDebugCase 已增加实际磁盘缓存及禁止网络后的重建读取断言，尚未在设备运行；`CURRENT_DEBUG_TARGET` 保持 NONE。签名问题阻止新包安装，平台缓存与 Web 生命周期的设备证据按新的模拟器优先、真机后置口径补做；Task 12 的实现与自动化验证已完成，设备验收保留待后续回归。上述改动尚未提交。

**Acceptance:** 地图设置文案与真实行为一致；离线可复用近期瓦片；Web 返回/切 tab 后保留合理浏览状态。

**Commit:** `feat(map): align cache and scale behavior`

### Task 13 [P2]: 建立跨域回归门禁

**Status:** 已建立本地测试、debug/release 签名构建、模拟器 fixture/UI 和 release 冷启动/日志分享门禁；全任务的账号交互与真实网络验收继续按下表收口。

**Task 13 执行步骤（2026-10-18）:** 在本任务内继续维护唯一 Todo。先补消息/关注列表的空数组与空正文、更新空响应、用户帖子分页/失败的 fixture；本地入口必须注册全部测试文件。再将认证、资料、消息、关注、话廊、Web、更新、日志及设置测试复用于 `entry/src/ohosTest/ets/test/List.test.ets`，补齐 TestRunner 和不依赖账号的导航冒烟。扩展 `scripts/Test-Parity.ps1`，依次执行本地报告校验、devecocli debug/release 构建、可选模拟器测试与 release 冷启动日志检查，结果写入 `entry/build/parity/`。设备测试安装/aa test/UI 操作为 CLI 未提供能力时的 hdc 回退；构建、主应用部署和日志仍用 devecocli。最终核对测试、构建、模拟器证据后更新勾选状态，真实账号与系统联动继续保留后置。

**Files:**

- Modify: `entry/src/test/List.test.ets`
- Modify: `entry/src/ohosTest/ets/test/List.test.ets`
- Create/modify: 本计划各 Task 列出的测试文件
- Extend: `entry/src/main/ets/debug/LoginCoordinatorCase.ts`
- Create: `entry/src/main/ets/debug/MessageServiceCase.ts`
- Modify: `entry/src/main/ets/debug/DebugRunner.ts`
- Modify: `docs/plans/2026-08-27-android-parity-todolist.md`

**Todo:**

- [x] 每个 repository 先用 fixture 覆盖字段映射、分页、空响应和非 2xx，再接 UI。
- [x] 本批核心路径：资料更新、消息及分类未读、关注/粉丝、帖子/评论、版本解析已覆盖主要请求/响应契约；补齐空数组与空正文的区别、用户帖子第 0/1 页和失败响应、短信取消及错误验证码后重试。历史 repository 和真实头像上传仍不声明全覆盖。
- [x] 运行本地测试：`& 'D:\Software\Huawei\DevEco Studio\tools\hvigor\bin\hvigorw.bat' test --no-daemon`。
- [x] 运行构建：`devecocli build`；P0 合并前再运行 `devecocli build --build-mode release`。
- [x] 优先用 `devecocli run --module entry --device <emulator-serial>` 做登录替身、Web、资料修改、消息、关注、话廊设置、更新和日志分享模拟器冒烟；真实账号、校园网络和系统联动统一真机后置。
- [x] 本轮模拟器冷启动日志与崩溃记录检查已完成；正式包名和真机日志回归继续后置，使用 `devecocli log --device <serial> --bundle-name <official-bundle-name> --level E --from 10m --tail 300`。
- [x] 每个 DebugCase 结束后恢复 `CURRENT_DEBUG_TARGET = NONE`；在测试中把该要求变成硬门禁。
- [x] 在本文件维护完成证据：commit、测试结果、设备型号、日期和关键日志，不再维护第二份平行 Todo。

**1.4.6 增量门禁（已接入）：**

- [x] 为 Task 1/3/4/6/14 建立增量契约与故障 fixture：分域登录、续期退避/重启、Web 独立 token、响应分类/重试预算、账号并发及旧数据迁移。按实际变更选取用例，不将 Android 单测通过记录当作鸿蒙验证。
- [x] 完成增量实现后重跑本地测试及 debug/release 构建；记录新的用例数、提交、时间及实际设备阶段，旧 311/97 项结果仅保留历史效力。设备无条件时继续完成本地验证，未跑阶段明确留空。

**当前完整门禁基线（2026-12-05 19:24）：** 用户授权处理历史冻结记录后，已归档应用原始日志及同期两份 render_service 日志并校验 SHA-256。旧 Huawei_Phone（127.0.0.1:5555）删除记录被 Permission denied 拒绝，smode 亦被 undebuggable 镜像拒绝；没有删除任何旧记录或登录数据。改用 devecocli 创建同版本 HarmonyOS 5.1.1(19) 独立实例 BIT101_Parity_API19，实际地址 **127.0.0.1:5557**，初始故障目录为空。CLI emulator list 对同型号双实例可能误映射 5555，以 device view -t 127.0.0.1:5557 核实名称。

完整执行 scripts/Test-Parity.ps1 -Device 127.0.0.1:5557，新证据 **entry/build/parity/20261205-192048-775/result.json = passed**。本地 433 项、设备 222 项、Web 脚本 14 项全过；debug/release/ohosTest 构建安装、release 冷启动、系统分享两次打开/取消及崩溃检查全部通过。release PID 4611 存活，无本次 DebugRunner START/JSERROR/Uncaught/Fatal 命中；release-crash.log 明确 No crash logs found。未修改业务代码、签名或门禁规则，未创建提交。

原始归档 entry/build/diagnostics/20261205-191517-historical-freeze/ 含三份日志及 SHA-256 清单。旧失败报告保留；历史根因未确定，新环境通过不能宣称旧故障根因修复。新实例游客态，旧实例账号及已登录 UI 证据保留，真实校园业务仍待验收。后续设备门禁优先使用 5557，无需重置/卸载旧实例。

**可重复执行入口（2026-10-18）:** `./scripts/Test-Parity.ps1` 运行本地门禁；`./scripts/Test-Parity.ps1 -Build` 加 debug/release 构建；`./scripts/Test-Parity.ps1 -Device 127.0.0.1:5555` 再执行设备 fixture/UI、release 冷启动、进程存活、无 DebugCase、系统日志分享打开/取消/重试和崩溃记录检查。可传 `-DevEcoPath` 与 `-BundleName`，设备 UI 套件要求游客状态且“我”入口可见，不自动清理已有登录数据。每次生成独立 `entry/build/parity/<时间戳>/` 证据目录和 result.json，latest.json 指向最近结果；记录起止时间、基线 commit、工作区是否有改动、每阶段退出码及日志。缺报告、陈旧报告、零用例、失败/错误/跳过及未全部通过均拒绝；`scripts/Test-ParityContract.ps1` 用 10 个报告验证点检查判定，包括工具返回成功但测试失败的情况。设备测试复用本地 fixture；TestRunner 在 onRun 动态加载套件，避免 UiTest 在 AbilityDelegator 就绪前初始化。系统分享通过普通启动的 release 包验证，避免 Hypium 进程环境影响。

**本轮发现并修复:** `PosterRepository.getPostersOfUser()` 的 page=0/1 原来都省略页码，且 HTTP/解析错误会伪装空页；现在显式传递页码并复用严格响应处理。话廊设置通过按值传参的 Builder 绘制开关，原值被捕获导致持久化成功但界面没有立即更新；改为带 @Prop 的组件同步选中/可用状态，并在模拟器验证全部五个开关的即时变化、重新进入保留和恢复原值。

| 跨域路径 | 本轮自动化证据 | 仍需后续验收 |
| --- | --- | --- |
| 登录/短信 | staging、失败不提交、互斥、短信取消不提交、错误码后重试；游客登录页往返 | 实际短信与校园 inner/WebVPN 网络 |
| 资料 | PUT 三字段、鉴权、2xx 空正文、网络/HTTP 失败 fixture | 真实头像上传和服务端资料跨进程一致性 |
| 消息/关注 | 四类消息、未读、cursor/page、空数组/坏响应、重复请求及过期态 fixture | 已登录 UI 入口布局、真实消息与跳转 |
| 话廊 | 过滤/评论/请求映射 fixture；五开关立即更新及重新进入恢复 UI | 真实帖子、屏蔽用户、图片评论和横滑交互 |
| Web/地图 | 复用 Web 会话/导航 fixture；既有地图缓存本地测试 | WebView 历史/滚动、文件选择、外链下载、实际离线瓦片 |
| 更新/日志 | 版本通道/强制更新/空响应 fixture；脱敏和 UTF-8 fixture；release 分享面板打开/取消/重试 | 正式鸿蒙更新通道、真实分享接收端及系统联动 |
| 发布门禁 | 本地测试、签名构建、模拟器覆盖安装、冷启动进程/日志/崩溃检查 | 正式 bundleName/version/profile 与集中真机回归 |

**回归门禁进展（2026-10-17）:** 功能批次已提交为 ecefd13。新增 scripts/Test-Parity.ps1，可通过 -DevEcoPath 指定 DevEco 安装目录（本机实际为 D:/Huawei/DevEco Studio，旧文档 D:/Software/Huawei 路径已不可用）。脚本检查 CURRENT_DEBUG_TARGET=NONE，执行本地测试并验证报告为本次生成、用例非空、失败/错误/跳过均为零且全部通过；运行后恢复进程环境变量，不修改签名配置。实际执行通过：286 项成功，Failure=0、Error=0、Ignore=0，日志为 entry/build/parity-gate.log。现有 DebugRunnerContract 测试继续覆盖默认 NONE 和 release 禁用调试。此批次复用上一轮 debug/release 签名构建及模拟器启动证据；跨域设备交互和真实账号回归仍待完成。

**回归门禁结果（2026-10-18）:** 基于 `14d1e45` 的本轮工作区改动，未创建新 commit。完整执行 `./scripts/Test-Parity.ps1 -Device 127.0.0.1:5555`，结果 `passed`：本地 311 项、设备 97 项，Failure=0、Error=0、Ignore=0；脚本报告判定的 10 个验证点亦通过。Huawei_Phone（127.0.0.1:5555，HarmonyOS 5.1.1 API 19）完成 debug/release 覆盖安装；debug/release 以及 ohosTest HAP 的 CompileArkTS、PackageHap、PackingCheck、SignHap 均成功。设备 97 项包含 94 项跨域 fixture 和 3 项 UI 测试：设置/账号/话廊/外观/关于往返，游客登录页往返，五个话廊开关立即改变并重新进入恢复，测试后恢复原值。release 冷启动进程存活，日志无 DebugRunner START/SUMMARY，按包名查询无崩溃记录；系统日志分享面板连续两次打开并取消成功，没有发送给接收端。构建仍有既有 getContext 等弃用告警。

**关键证据:** `entry/build/parity/20261018-005722-749/result.json`（完整阶段记录）、`local-test-result.txt`（311 项）、`device-tests.log`（97 项）、`debug-build.log`、`release-build.log`、`device-test-build.log`（签名构建）、`device-info.log`、`release-run.log`、`release-process.log`、`release-log.log`、`release-share.log`、`release-crash.log`；最近结果索引为 `entry/build/parity/latest.json`。失败用例与修复过程中证据保留在此前批次目录，不冒用作最终通过结果。Task 13 的自动化门禁已建立；未勾选的全 repository 覆盖和全部跨域 UI 验收继续按上表补齐，因此里程碑不整体勾选。

**补充设备证据:** 同一 release 包手动将“允许横向滑动”设为 false、强制停止并冷启动，重新进入话廊设置仍为 false；完成后恢复原值 true，并恢复本轮调试临时改变的 hideBot=false。证据为上述目录下 `gallery-coldstart.log`、`gallery-coldstart-run.log` 和 `gallery.png`。最后 10 分钟的 E 级日志保存为 `final-errors.log`，未发现 BIT101 模块错误、JSERROR、Uncaught 或 Fatal；保留模拟器图形/系统层噪声，不将其宣称为零 E 日志。

**Acceptance:** 本地测试、ArkTS 编译/打包/包检查和模拟器可运行路径通过；P0/P1 主路径先形成模拟器或 fixture 证据，真机证据集中后置；release 冷启动无 DebugCase。

**Commit:** `test(app): add parity regression coverage`

### Task 14 [P0/P1]: 学校业务响应、同步一致性与账号缓存隔离（1.4.6 新增）

**范围与依赖：** 延续现有课表、考试、DDL 和空教室产品入口，补可靠性与数据边界。依赖 Task 4 的校园身份/账号修订及 Task 6 的学校恢复入口；社区断开不阻塞学校业务。Android Room 迁移只参考保留/清理语义，鸿蒙使用现有 JSON/preferences 和卡片存储。

**Files（优先复用现有实现，新增文件名由实现时确定）：**

- `entry/src/main/ets/services/jw/{courseScheduleApiRepository,examScheduleRepository,freeClassroomRepository,freeClassroomSession}.ts`
- `entry/src/main/ets/services/school/`、`entry/src/main/ets/services/auth/`
- `entry/src/main/ets/services/schoolSchedule/{CourseScheduleRepository,ScheduleLocalStore,ScheduleWidgetPublisher}.ts`
- `entry/src/main/ets/services/lexue/{CalendarService,LexueCalendarClient}.ts`
- `entry/src/main/ets/services/deadline/{DdlSyncService,DdlModels}.ts`
- `entry/src/main/ets/services/storage/{DdlStore,LexueCalendarStore,CourseScheduleSettingsStore}.ts`
- 对应课表、DDL、空教室页面与设置入口，`entry/src/test/` 相关 fixture/并发/迁移回归

**本次静态证据：**

- `CourseScheduleApiRepository` 已有课表首页、应用配置和 i18n 预热，`credit` 已使用 number；应补分类与回归，不能重复宣称缺少这些基础实现。`ScheduleLocalStore.writeJson()` 当前原文件截断写入且仅记录写入异常，调用方不能确认提交成功。
- `CalendarService.syncUserCalendar()` 通过 `Promise.all` 分别保存原始 ICS、解析事件及合并 DDL；`DdlStore` 的修改为读后写、无共享串行提交。`LexueCalendarStore` 的订阅 URL 已按 userKey/baseUrl 缓存，但原始 ICS/事件和 DDL 主列表未按校园账号存储。需验证并消除部分写入、并发覆盖和切号污染。
- 现有学校恢复主要在操作入口健康检查明确 invalid 时触发，不能据此认定教学中心实际响应识别、路线切换和业务重试预算已与 1.4.6 对齐。

**Todo：**

- [x] 首批实现统一教学中心响应分类：HTTP 401、无明确权限拒绝的 403、登录重定向/HTML 和明确会话过期触发恢复；明确权限拒绝、来源校验失败、5xx、业务失败及普通解析错误直接展示具体原因并保留缓存。先检查状态/登录页再解析；配置和语言资源不强制按业务 JSON 解析。
- [x] 第二批实现：同一教务仓库按校园账号、学校会话版本、Cookie 内容及路线复用预热和业务 Cookie，串行并发操作，失败/退出/重新认证失效；返回前校验账号，取消不触发健康检查重试。
- [x] 第二批实现：校历仅用现有 SSO 获取业务票据，不以空密码重新取 TGT；恢复出的 Cookie 只用于当前 jar，取消旧的无账号校验持久化写回。预热首页来源校验失败最多独立打开一次，无认证循环。
- [x] 审计并复用 wdkbby 首页/配置/i18n 预热，按 Cookie/账号/路线标记状态；切号、重新认证和失败后失效。核对 WebVPN 指纹正常 302 及来源校验错误后独立打开首页一次的处理，用真实协议/fixture 证明，禁止循环认证。校园身份的部分成功由 Task 4 负责。
- [x] 第三批：学校业务明确会话过期可恢复一次，DNS/连接/超时可切换一次路线，两类共用每次业务操作的一次重试预算；四类教务仓库并发失效共享恢复结果，取消、账号变化或明确权限错误不切路线。已用尽预算的错误阻止外层健康检查再重试，Lexue 原有恢复规则独立保留。真实校园协议验收后置。
- [x] 第四批：首页与设置共用串行课表同步入口：网络结果暂存、校历与学期校验后再提交；课程/校历失败保留旧数据，考试失败允许课程更新但保留旧考试并提示警告。课程与考试各最多一次恢复，考试重试不重拉课程、不调用 BIT101 社区认证。
- [x] 第四批已实现：ScheduleSync / ScheduleSyncPlatform 串行暂存与单快照提交；课程、考试、学期和首日写入 snapshot-v1.json，短写/刷盘/替换失败上抛，旧正式快照保留，重开忽略未提交 .tmp；显示设置不再覆盖同步学期。提交复用 AuthenticationSession 锁并核对发起时账号/退出修订/页面活动状态，课表同步发起的卡片更新逐张发布前复核。账号只在提交时判定，不把无法确认归属的旧考试并入新账号。
- [x] 持久化写入失败向上传递，设计可恢复的临时文件/替换或版本化快照提交，协调课程、考试、学期/首日设置和卡片快照的一致性。提交与退出/切号互斥，发布卡片前校验账号修订；取消/旧账号结果不得写回或发布。补写入、设置更新中途失败和重启恢复故障注入。
- [x] 覆盖小数学分解析/保存/重读、成功空课表与业务错误/不完整安排的区分，坏响应不得清空有效缓存；首页持续展示步骤、原因与重试入口，设置页展示具体失败原因。
- [x] 第五批课表读取归属：ScheduleLocalStore 的课程/考试/学期/命中读取要求显式匹配校园账号；首页、设置、系统日历导出、前台及卡片扩展均接入。未归属的旧分文件/快照不根据当前登录自动认领，原文件保留，重新同步后替换正式快照；无账号直接返回空学校数据。
- [x] 第五批课表退出边界：退出开始先使旧工作失效并清页面课程/考试状态，等待期间停止校园账号读取；先持久撤销身份，再尽力清安全凭据、学校/乐学 Cookie 与课表快照，单项清理失败继续。空快照阻止旧文件回退，自定义日程保留；无身份/新账号不能读取清理失败的旧课表，支持再次清理。
- [x] 第五批卡片/导出入口保护：独立前台/卡片刷新进入提交锁，读取持久账号、逐张校验账号与退出修订；同步内已有锁时复用调用方校验，避免重入锁。卡片同步预览不读取学校数据，异步核对账号后刷新；退出完成发布空状态。系统日历导出核对归属，并在查询后/实际写入前检查账号、页面活动状态与修订，取消停止后续写入。
- [x] 乐学订阅、原始 ICS、解析事件和导入 DDL 按校园账号隔离，下载前后及提交时核对身份；保留已有 URL 按用户缓存能力，禁止用 `default` 归属接收未知账号下载结果。旧版无法确认归属的导入缓存清理后提示重新获取，自定义 DDL 与其完成状态保留。
- [x] DDL 页面/设置页共用同步与提交队列，原始 ICS、事件及 DDL 结果一致落盘；完成切换、编辑、删除与同步串行化，保留完成状态，写入成功后才提示编辑成功。读/写/同步失败可重试，旧订阅和迟到事件不覆盖当前账号。
- [x] 审计空教室使用学校当前校历计算学期/周次，不引用课表页选择的历史学期；同日期/会话共享校历、合并同楼请求，失败停止自动刷新并提供手动重试，取消不提示失败。校验当前节次和短课间阈值、发布结果/缓存前的账号及会话版本。已有算法保留，补差异测试后再改。
- [x] 统一退出/切号清理课程、考试、学期与可识别账号的导入缓存，保留自定义日程；退出先撤销身份，缓存清理失败不阻止退出且无账号时不展示残留。新账号在清理或隔离完成前不可读旧缓存/写入新身份；提供幂等迁移和失败后重试。
- [x] 增加响应分类、并发恢复、每步重试预算、课表部分成功、DDL 并发/账号归属、退出/切号、迁移和写入故障测试，并接入 Task 13；可重复交互先在模拟器验证，真实教务/乐学/校园网络集中真机后置。

**Acceptance：** 社区断开不阻止校园查询；学校故障不会误判密码错误或无限重试，失败保留已确认缓存。任何退出/切号或迁移后都不能显示/提交其他账号的课程、考试和乐学导入数据；自定义日程保留。写入或部分同步失败有真实反馈并可恢复，卡片与当前账号和已提交课表一致。

**首批实现说明（2026-12-05）：** 新增 TeachingCenterResponse / TeachingCenterWarmup。课程、考试、校历、校区/楼宇/空教室在业务 JSON 解析前统一检查状态、最终登录 URL、Location 和明确登录 HTML；401/模糊 403 为会话过期，明确权限拒绝、来源校验、5xx、业务失败和普通解析错误按类型返回。仅遍历响应容器，记录内的 code/message 不作为业务错误。操作包装对已分类非会话错误不检查健康、不认证或重试；健康检查将明确会话过期报告 invalid，权限/业务异常报告 degraded 并保留校园身份。设置页保留分类原因，不再一概提示检查登录。

复用 wdkbby 首页/配置/i18n 预热，并给考试和空教室打开各自应用首页；资源只做状态/登录页检查，不强行解析业务 JSON。预热任何一步失败立即停止。缺失课程/考试/学期列表和校区/楼宇/教室 rows 不再当空数组；空 rows 仍合法，缺有效当前学期/首日报具体格式错误。坏响应不进入课程/考试写入，已有缓存保留，有直接仓库链路 fixture。尚未实现按 Cookie/账号/路线复用预热、WebVPN 指纹 302 处理和 referer 首页修复，未新增认证循环或第二层恢复；这些仍按原未勾选 Todo 推进。

**首批最终验证（2026-12-05 17:04）：** 证据 entry/build/parity/20261205-170043-293/；本地 **400 项**、Huawei_Phone 模拟器 **189 项**、实际生成 Web 脚本 **14 项**全部通过（Hypium Failure=0、Error=0、Ignore=0）。新增 TeachingCenter.test.ets 共 16 项，覆盖分类优先级、HTML/重定向/嵌套业务状态、预热各步停止、四类实际仓库调用、缺列表与空列表、失败保留课程/考试缓存、非会话错误不健康检查/重登/重试及现有一次恢复预算。debug/release/ohosTest 签名构建通过，最终包含设置页展示具体分类原因。release 冷启动进程 5275 存活，本次日志无 DebugRunner START/JSERROR/Uncaught/Fatal 命中，系统分享两次打开/取消通过。完整 result.json 仍 **failed**，仅命中既存 2026-10-18 13:26 LIFECYCLE_TIMEOUT；未删历史记录/豁免门禁。覆盖安装保留账号，CURRENT_DEBUG_TARGET=NONE；未读真实调试凭据、未真实登录或短信、未创建提交/更改发布配置。

首轮 20261205-165213-855 因新增 fixture 的 ArkTS 匿名对象类型限制编译失败，已修正；中间 399/188 项及 400/189 项批次保留，不替代包含最后 UI 修改的最终批次。真实学校网络、权限、WebVPN 指纹及路线恢复仍未现场验证。

**第二批实现说明（2026-12-05）：** TeachingCenterScope 为四类仓库的同一 Cookie jar 提供串行操作及预热缓存，键包含校园账号、登出修订、学校会话版本、Cookie 名称/值/作用域/安全属性和路线；Cookie 过期时间漂移不造成重复认证，实际过期不复用。每次操作恢复持久 Cookie 后核对键，复用上次成功操作结束后的业务 Cookie；失败清理 jar/预热标记，下次重新准备。无账号直接停止；排队请求保留发起时修订，预热步骤/业务响应及返回前核对会话和账号，取消错误不进入健康检查后重试。账号/模式独立写入也更新学校版本。

校历目标恢复改为仅使用已有 SSO；inner 无可用 ST 时不以空密码回退 TGT。恢复所得 Cookie 仅用于该仓库 jar，移除旧校历查询无账号校验的 SchoolCookieStore 写回；已有业务会话不跳 CAS 时继续由实际预热响应验证。SchoolAuthService 重定向/后续步骤支持活动校验。预热首页遇 referer 分类时至多独立打开同首页一次，重复来源错误直接失败，不引入认证循环。该复用仅限同仓库/同 jar，尚无跨仓库认证共享、完整业务恢复/路线共用预算或 WebVPN set-fingerprint 握手；原大粒度预热项保留未勾选。

**第二批最终验证（2026-12-05 17:20）：** entry/build/parity/20261205-171649-436/，本地 **416 项**、Huawei_Phone 模拟器 **205 项**、Web 脚本 **14 项**全部通过（Hypium Failure=0、Error=0、Ignore=0）。TeachingCenterScope 新增 16 项：同 jar 并发/复用、账号/Cookie/路线/学校版本变化、失败重准备、取消和排队边界、迟到账号结果、读 Cookie 失败、来源修复预算、session-only 无空密码 TGT、实际校历/空教室仓库及取消不重试。debug/release/ohosTest 签名构建通过；release 进程 20304 存活，日志无本次 DebugRunner START/JSERROR/Uncaught/Fatal 命中，分享两次打开/取消通过。完整 result.json 仍 **failed**，仅命中既存 2026-10-18 LIFECYCLE_TIMEOUT；未删除历史记录或豁免。覆盖安装保留账号，CURRENT_DEBUG_TARGET=NONE。未读真实凭据、未真实登录/SMS、未提交或改发布配置。中间本地 414 项及设备 205 项批次保留，最终以上述 416/205 同代码证据为准。

**第三批实现说明（2026-12-05）：** 新增 TeachingCenterRecovery / TeachingCenterRecoveryPlatform，四类教务仓库实际业务入口接统一恢复。明确会话过期在原路线恢复；按本机 devecocli 官方文档核实的 RCP DNS/连接/超时错误码 1007900006/1007900007/1007900028 切换一次路线；两类共用一次业务重试。权限、来源、5xx、业务/格式、TLS 及取消错误不触发路线切换。并发同账号/登出修订/学校版本/目标路线共享认证；稍晚返回的旧 401 可复用该次已完成恢复。不同会话不合并。

恢复前后和重试返回均核对账号/修订/版本；生产适配器只读同账号 HUKS 学校凭据，以禁止交互的处理器完成学校身份、目标和预热验证，串行保存该路线的 SchoolCookieStore。学校身份、凭据、社区和乐学状态独立保留，失败不删除凭据；退出/手动登录 drain 包含教务恢复。已用尽预算的错误包装阻止外层 doOperationRequiresLogin 再认证或追加第三次业务调用；其它 AuthFlowError 也不被外层吞掉。

SchoolAuthService 增加 WebVPN set-fingerprint 握手（禁止自动跟随，正常 3xx 允许随后 SSO），教务回调来源错误后独立打开目标页并校验，再执行首页/配置/i18n 预热；非教务目标不沿用来源错误例外。仅可信域 TGC/CASTGC 可用于 session-only 票据，网络步骤检查活动修订。课程/校历有 domain Cookie 时不再以旧 TokenStore WebVPN header 覆盖新票据。该批不实现同步事务、DDL/课程缓存归属迁移或卡片提交保护。

**第三批最终验证（2026-12-05 17:47）：** entry/build/parity/20261205-174353-295/：本地 **433 项**、Huawei_Phone 模拟器 **222 项**、Web 脚本 **14 项**全部通过（Hypium Failure=0、Error=0、Ignore=0）；新增 TeachingCenterRecovery fixture 17 项，涵盖单次/混合故障预算、跨调用并发及旧 401 共享、权限/数据/TLS 不恢复、失败不重发、退出/换账号、生产恢复适配器提交/凭据边界、指纹正常 302、教务回调来源独立落地/非教务拒绝及实际课程仓库 401 重发。debug/release/ohosTest 签名构建成功；release 进程 12562 存活，本次日志无 DebugRunner START/JSERROR/Uncaught/Fatal 命中，分享面板两次打开/取消通过。完整 result.json 仍 **failed**，仅因既存 2026-10-18 13:26 LIFECYCLE_TIMEOUT；未删历史记录/豁免。全部改动仍未提交，覆盖安装保留账号，CURRENT_DEBUG_TARGET=NONE；未读真实凭据、未真实登录/短信、发布配置未变。

本批采用替身及实际封装调用链测试，不代表真实 WebVPN 指纹/CAS/校园网络路线切换已验收。前批协议检查 416 项和过程 431/433 项记录保留，最终证据以上述同代码 433/222 为准。同步事务、校园缓存隔离、DDL 提交队列和卡片发布账号校验仍未实现。

**第四批实现说明（2026-12-05）：** 新增 ScheduleSync.ts / ScheduleSyncPlatform.ts，首页完整同步、设置页课程/考试、学期选择和首日获取共用模块级串行队列。网络期间不写缓存；校历/课程失败保留原快照，考试失败允许课程提交并提示具体警告，独立重试只拉校历/考试，不重拉课程，不套 doOperationRequiresLogin / 全域健康认证，原教务仓库的一次恢复预算不增加。课程非空但全部无法映射的响应拒绝当成功空课表；合法空 rows 保留缓存命中语义。首页显示步骤/失败原因和重试考试/同步入口，设置显示具体失败；页面离开和账号/退出修订变化会取消迟到提交。自定义日程写失败保留弹窗/内存，显示失败。

ScheduleLocalStore 使用统一版本化快照，临时文件写入、检查字节数、fsync 和 rename 替换，课程/考试/学期/首日共用一个提交点；原有分文件仅作兼容读取，不删除原缓存。同步后的设置读取优先采用快照，显示设置不再写回旧学期/首日。自定义日程仍独立文件并原子替换。本批快照含 owner / coursesTerm，避免把仅考试成功当空课程缓存，但**还未实现所有读取者的 owner 隔离、旧缓存归属迁移、退出清理、前台/卡片扩展独立刷新时的账号检查**，因此持久化/卡片大项和 Task 14 整体不勾选。快照正式文件若损坏会明确失败，尚无损坏快照回退/修复；断电目录元数据持久化未做证明。

**第四批最终验证（中断后核实）：** `entry/build/parity/20261205-194611-321/result.json` 为 **passed**；本地 **455 项**、5557 设备 **245 项**、Web 脚本 **14 项**全过，debug/release/ohosTest 构建、release 冷启动（PID 27409）、系统分享两次打开/取消及崩溃检查均通过。会话中断时工具仍运行，19:49 已完成；此处补记原始结果，不用 19:20 的旧证据代替第四批最终代码。真实文件替换、重开忽略中断临时文件也已在设备 fixture 验证。

**第五批实现说明（2026-12-05，恢复会话后接续）：** 课表读取默认不带 owner 时不返回学校课程/考试/校历，不能由旧 preferences 推断归属。首页/日历导出/设置/卡片使用实际校园账号读取已提交快照；自定义日程仍独立。AuthenticationSession 增加身份变更观察与登出期间读取撤销，页面同步清除学校详情和布局，异步设置读取防晚到。TokenStore 先删除持久身份再清安全凭据，两套凭据独立尝试清理；Logger 的 TokenStore 注册已同时加入两个集合。

前台与卡片扩展独立更新统一进入认证提交锁，读取一次快照并逐张发出更新前复核；同步内调用不重复获取锁。同步 onAddForm 预览先返回空牌组，后台验证持久身份再请求更新。退出空快照覆盖失败不妨碍身份撤销，旧文件保留且无账号/其他账号不可见；再次退出可以重试。系统日历导出包含取消传播和授权/查询之后的写前校验。已经发出的单次 FormKit/CalendarKit 系统调用不能撤回；真实卡片添加/退出显示、跨进程 FormExtension 与主应用并发以及真实系统日历授权/接收端仍待设备联动验收，不以 fixture/文件读取证据宣称这些交互已通过。内存提交锁不提供跨进程互斥保证。

本批不实现乐学 ICS/事件/导入 DDL 隔离及事务队列、旧 DDL 归属迁移、空教室当前校历/请求合并或损坏快照修复；统一退出/迁移大项及 Task 14 整体继续保留未勾选。旧课程/考试分文件不自动删除/认领，属于隔离兼容策略；当前没有后台删除重试任务，失败后重新执行退出可以重试清理。

**第五批最终验证（2026-12-05 20:58）：** `entry/build/parity/20261205-205437-466/result.json` 为 **passed**。本地 **463 项**、5557 设备 **259 项**、实际生成 Web 脚本 **14 项**零失败/错误/跳过；debug/release/ohosTest 签名构建和安装、release 冷启动（PID 21532）及存活、分享两次打开/取消与崩溃检查全通过。release 日志无本次 DebugRunner START/SUMMARY、JSERROR/Uncaught/Fatal，崩溃检查 No crash logs found。新增 7 项归属/清理/观察与退出边界 fixture、1 项日历查询后取消；原 22 项同步回归全部改为显式 owner 读取；设备还运行了整个系统日历模型套件（共 7 项）和扩展真实文件归属/清空/自定义保留/卡片 payload 测试。

`20261205-204905-296` 的新增 import 位置错误已修复，`20261205-205041-026` 中间 462/252 项 passed 保留，最终以上述同代码 463/259 为准。验证覆盖安装、没有操作真实账号/短信/校园网络、没有卸载或重置已有账号；全部改动未提交，发布配置未变。真实卡片/跨进程/系统授权联动仍按上述边界待验收。

**第六批实现说明（2026-12-05）：** 新增 `deadline/DdlDataRepository.ts`、`DdlDataEvents.ts` 和 `storage/DdlDataPlatform.ts`。原始 ICS、解析事件、当前校园账号的导入 DDL、订阅 URL/时间、完成状态、自定义 DDL 与编辑序号共用 `filesDir/bit101/deadline/snapshot-v1.json`，先写临时文件、检查字节数、fsync 后 rename；只有正式替换成功才通知列表和提示成功，重开不采用未提交 `.tmp`。这验证正常文件替换与中断临时文件恢复，不证明断电时目录元数据的持久性；损坏正式快照明确失败而不覆盖，不提供自动修复。

页面、设置及校园登录的日历入口共用模块级网络同步队列和 AuthenticationSession 的短提交队列。网络阶段不占 DDL 编辑锁，提交重新读取最新自定义编辑与完成状态；同 UID 的新事件保留当前完成状态，不同账号不复制该状态。同步期间删除优先于该次迟到下载；以后主动发起的同步可重新导入服务端仍存在的项目。依 Android 1.4.6 的 upsert 语义，当前下载未出现的旧导入项保留，由现有保留天数过滤展示。UID 去重并作为不透明 Map 键处理，支持类似 `__proto__` 的 UID；无效日期、倒置时间、非 ICS、截断或不完整事件失败保留原数据。

身份与退出修订在排队前捕获，网络步骤前后/提交前再次核对；无账号和 `default` 不执行下载，不从 SSO 字段推断缺失校园身份。订阅版本防旧 URL 请求覆盖新订阅；正式生产下载暂存 URL，和 ICS/事件/DDL 一次提交，获取订阅按钮也走同一次完整下载与提交，不再随后重复下载。设置页移除全域健康/社区认证包装，不借乐学失败触发 BIT101 登录或额外重试。校园登录的 Lexue 连接、日历下载移至提交锁外，升级 Cookie 仍在锁内保存并核对修订，日历服务可自行提交而无重入死锁。

旧 preferences 迁移只有一个幂等快照提交点：自定义 DDL 和完成状态保留，无法确认归属的导入 ICS/事件/DDL 不认领并显示重新获取提示；仅显式当前账号键且未过期的旧 URL 可以保留，默认/其他账号/过期或未来时间戳不复用。先提交新快照，再尽力删除旧键；迁移写入失败保留旧键并可重试，清理失败不倒退已完成迁移，也不重读旧键。退出在持久撤销身份之后清导入数据、原始日历和 URL，保留自定义；清理失败继续退出，无账号/其他账号读取均过滤残留，再次退出可重试清理。原有 DdlStore/LexueCalendarStore 门面全部接新存储，调试日历 case 改为完整原子保存，不保留分步生产写入口。

DDL 列表在账号变化时立即移除导入项/关闭旧详情，异步读取防晚到；已提交变更通知本地重读，合并通知时不漏读后续提交，避免设置页刷新后列表停在旧快照。读/同步失败保留已有有效列表并提供重试，完成切换失败重新读取已保存状态；编辑/删除写入失败保留弹窗，不提示成功。真实乐学校园网络、真实账号切换、迁移提示和保存失败按钮交互、跨进程写竞争仍待验收，本批 fixture/设备文件测试不替代这些现场交互。单进程队列不提供跨进程锁，已发出的 HTTP 不可撤回；没有后台清理重试任务或损坏快照自动修复。

**第六批最终验证（2026-12-05）：** `entry/build/parity/20261205-212013-144/result.json` 为 **passed**。本地 **489 项**、5557 设备 **286 项**、Web 脚本 **14 项**全过，Failure=0、Error=0、Ignore=0；debug/release/ohosTest 签名构建安装、release 冷启动/存活（PID 12229）、分享两次打开/取消和崩溃检查通过。release 日志无本次 DebugRunner START/SUMMARY、JSERROR/Uncaught/Fatal，崩溃检查 No crash logs found。新增 DdlData fixture 25 项、登录日历自行提交锁回归 1 项、设备真实文件快照回归 1 项；原 DdlSync 身份测试更新为拒绝缺失/不匹配账号，不再要求 `default` 降级。设备实际运行这些回归，真实文件测试未读取真实凭据或业务数据，使用独立 cache fixture。

`20261205-211259-832` 的新增 fixture 匿名对象类型编译错误已修复，`20261205-211603-929` 中间完整 487/284 项 passed 以及所有过程报告保留，不替代最后源码的 489/286 证据。实现与设备验收继续区分：真实乐学导出/校园网络、账号切换、迁移提示/存储失败按钮和跨进程竞争仍待验收；无真实认证/短信、未卸载或重置已有账号、无 commit/发布配置变动。

**第七批实现说明（2026-12-05）：** 按 Android 1.4.6 的 `SchoolClassroomService` 和 ViewModel/协议测试，生产空教室查询接入 `kxjas`：同一 jar 的预热后获取 `dqxnxqcx` 当前学期，再用 `rqzhzcjc` 换算查询日期的教学周/星期，最后分页请求 `cxjsqk`。表单带当前学期、ZC/XQ/RQ、教学楼过滤、pageSize=50；从 JC1–JC13 的 `1_` 标记解析占用，单元格为对象/数组等错误结构时明确失败。缺学期/学年不一致、缺教学周、非法日期/星期、缺 rows、总数变化/不足、重复页/教室和超过 100 页明确失败，不返回成功空结果或部分页。合法空 rows 可成功缓存。旧移动查询方法保留调试兼容，生产页不读取课表历史学期，也不按本机月份猜校历。

新增 `freeClassroomQueryService.ts` / `freeClassroomQueryPlatform.ts` / `freeClassroomPageModel.ts`。同一天、同账号/退出修订/学校版本/实际路线的查询共享校历与成功数据，校历缓存仍按实际 jar 的 Cookie 内容（忽略过期时间漂移）/预热键标记；新日期、Cookie 内容、账号或学校版本失效。每条路线池化同一个空教室仓库，恢复到另一条路线后继续复用该 jar，不把一个 jar 的预热直接应用到另一个 jar。同楼并发共享一次请求，校区和节次数量参与键；成功空结果也是缓存命中，调用方收到独立副本。当前节次边界重算使用当天原始占用数据，避免每分钟重新下载；跨午夜清旧行再请求新日期。

请求消费者独立核对活动状态，一个离页不取消另一个有效消费者；全部离开则停止后续步骤/分页并拒绝缓存和发布。`TeachingCenterResult` 携带实际路线和成功版本，允许本次一次恢复后的合法结果，也拒绝第一轮成功却已属于旧版本的迟到结果。UI 发布与缓存写入都进入短认证提交锁，核对发起账号、退出修订、结果学校版本、日期和页面/校区/节次状态；网络不持锁。复用原有一次认证/路线恢复预算，校历和占用整条业务链共用一次，不在页面或设置再套全域健康/社区认证包装；晚到的校区/教学楼 401 在响应分类前检查消费者，离页不追加认证。

保留现有节次/排序/阈值算法主体，改为 `[start,end)` 占用，下课时刻不再视作上一节仍占用；仅严格短于阈值的正课间合并，恰好等于阈值可使用，零阈值下无缝相接仍连续占用。时钟带秒，阈值比较不把 4 分 59 秒算成完整 5 分钟。空表、错误/重叠/倒置时间和无法识别/越界占用节次先失败，不把坏数据当全天空闲。

页面控制器对失败项停止分钟自动重试，保留同日/同会话的旧结果并明确标记；手动重试/重新展开失败项会强制请求，读取设置失败也可重试。校区变化/页面离开拒绝迟到结果，身份变化立即清列表，学校版本变化清占用结果。保活的主导航页面通过官方 `onVisibleAreaChange([0], ...)` 停止隐藏页查询；校区选择弹层补重试。失败提示不会再同时显示“未找到教室”，仅成功空列表显示空结果。新增接口和 UI 已编译验证，但真实校园端点和这些可见性/按钮交互仍待集中验收。

本批不实现跨所有教务仓库共用 Cookie jar，不消除真实 WebVPN/校园网络/跨进程/系统卡片验收边界。校历、楼宇和占用缓存为单进程内存缓存，退出清除，不新增磁盘占用缓存；已发出的单次 HTTP 不可撤回。主 Todo 的跨仓库预热、卡片一致性大项和整项 Task 14 继续保留未完成，不把本批 fixture 当真实教务查询通过。

**第七批最终验证（2026-12-05 22:02）：** `entry/build/parity/20261205-215925-351/result.json` 为 **passed**；本地 **534 项**、5557 设备 **331 项**、Web 脚本 **14 项**零失败/错误/跳过，debug/release/ohosTest 签名构建/安装、release 冷启动/存活（PID 15514）、分享两次打开/取消与崩溃检查全通过。release 日志无 DebugRunner START/SUMMARY、JSERROR/Uncaught/Fatal；崩溃检查 No crash logs found。新增 FreeClassroomFlow 27 项和 FreeClassroomProtocol 18 项均接入两套测试，包括实际请求/解析/恢复预算/路线 jar 复用与缓存发布调用链。

新增 fixture 的首轮 `20261205-214600-979` 因 ArkTS 构造器字段声明与 Cookie 缺 httpOnly 失败，已修复；后续中间 532/533/534 本地及设备 330/331 项报告保留，不代替最后异常 JC 单元格结构检查后的最终源码证据。没有真实账号/校园网络/短信、没有卸载或清既有账号、没有 commit/签名/发布配置改动；覆盖安装使用 5557。真实校园响应和页面可见性/新重试按钮/阈值交互仍待现场验收，Task 14 跨仓库预热与卡片一致性大项保持未勾选。

**第八批实现说明（2026-12-05）：** 新增 `services/school/TeachingCenterPool.ts`，四类教务仓库的实际入口经 `TeachingCenterScope` 接入同一个生产共享池。池按 inner/webvpn 与目标基地址建立串行通道；通道内源身份含发起账号、退出修订、学校版本和持久 Cookie 内容/作用域/安全属性，Cookie 绝对过期时间漂移不误判身份改变，真实过期会失效。各仓库继续持有实际 RCP 客户端和 jar，每次先读持久来源并核验身份，再将已成功的共享业务 Cookie 完整恢复到当前客户端 jar，之后才复用预热标记。这是跨仓库共享业务 Cookie 状态与公共初始化，不把一个未恢复 Cookie 的裸客户端误当已经初始化。

`TeachingCenterWarmup` 新增显式 prepared 集合：wdkbby 首页、配置、i18n 每通道/有效身份一次；考试、移动空教室和 kxjas 只补各自应用首页。公共资源或目标/业务任一步失败都清共享 Cookie/所有标记和当前工作 jar，不提交部分成功的初始化；下一次从持久来源重新准备。成功后深拷贝保存响应 Cookie，后续仓库可看到新增/替换/删除，域名/路径仍由实际 CookieJar 匹配。校历有必要时仅在首次公共预热之前做已有 SSO 的 target bootstrap，使用当前工作 jar 而不是再用旧持久 dump 覆盖共享 Cookie；复用已验证预热时不重复 bootstrap。未新增 TGT、密码或短信流程。

共享通道只序列化网络/业务 jar 操作，不占 AuthenticationSession 提交锁；发起账号读取捕获在排队前，读身份失败也等待前项完成后才清本地 jar，避免在前项运行时破坏其 Cookie。请求排队/恢复来源前、网络步骤前后及返回前校验账号、退出和学校版本；隐藏/取消的空教室消费者在恢复来源前就停止，不破坏之前有效共享状态。退出/身份变化与学校版本变化使生产共享池立即失效；在途结果不可重新写入失效通道。不同账号/路线/基地址不复用；失败清锁后再进入原 TeachingCenterRecovery，仍只允许一次业务恢复，第二次 401 不追加第三次请求。

注入的 identityReader 默认使用隔离池，测试/自定义调用若要跨仓库共享必须显式传同一 teachingPool；正常生产没有 identityReader 时默认所有仓库共用共享池。新增 clientFactory/cookieLoader 注入点支持真实仓库恢复分支和独立客户端 jar 的回归，不使用真实账号或网络。旧未传 preparation 的低层 scope 调用保留兼容本地隔离行为；生产四类仓库全部传入显式应用准备信息。

本批缓存仍为单进程内存，不跨启动持久化新的业务 Cookie，不提供跨进程互斥，也不能撤回已发出的 HTTP。真实校园/指纹/302/来源恢复仍集中真机后置；第三批的指纹与来源 fixture 继续有效。Task 14 剩余课表/卡片一致性大项、真实卡片/系统联动/校园协议验收仍不勾选，不把共享池自动化测试当真实学校登录验证。

**第八批最终验证（2026-12-05 22:20）：** `entry/build/parity/20261205-221732-754/result.json` 为 **passed**。本地 **555 项**、5557 设备 **353 项**、Web 脚本 **14 项**零失败/错误/跳过；debug/release/ohosTest 签名构建安装、release 冷启动/存活（PID 31859）、分享两次打开/取消和崩溃检查通过。release 日志无 DebugRunner START/SUMMARY、JSERROR/Uncaught/Fatal；崩溃检查 No crash logs found。新增 TeachingCenterPool fixture **21 项**均接入两套测试，设备额外 **1 项**真实 URL 下 Cookie 域名/路径与跨 jar header 验证。四类实际仓库、公共资源一次初始化、目标 app 初始化、响应 Cookie 传递/删除、失败/取消/过期失效和一次恢复预算均覆盖。

首轮参数误置/fixture ArkTS 声明失败、local URL 模拟导致 Cookie header 断言失败等报告保留；已分别修正接线、命名返回类型、local 改检查真实 jar 内容并补设备真实 URL 测试。`20261205-221333-672` 的中间完整 551/349 passed 不替代最后555/353证据。未真实认证/短信/校园网络，未读真实凭据、卸载/清既有账号、创建 commit 或改签名/发布配置；真实学校/卡片/系统联动仍按各项边界待验收。

**第九批实现说明（2026-12-05，提交后接续）：** 用户要求先提交一次，前八批已验证的 103 个文件以 `6432bfe`（`feat(auth): 对齐独立登录与学校数据同步可靠性`）提交，提交时工作区干净，未推送。后述第九批属于新未提交改动，不并入/重写该提交。

`ScheduleAccess.ts` 使用官方 File.tryLock(true)/unlock 的常规锁文件，将主应用、FormExtension、账号记录、课表快照、卡片 ID 注册和节次时间写入协调到同一个文件锁；同步提交持有该锁直至卡片发布完成，独立卡片更新则自行获取。原子写入仍检查完整字节数、fsync 后 rename，锁文件不删除以保持锁对象稳定。异步获取最多等待 5 秒，忙/IO失败明确返回重试；文件锁只覆盖这些参与协议的调用者，不能撤回已发送系统调用。

TokenStore 的校园账号写入/替换/退出在文件锁内先将 `identity-v1.json` 写为撤销态，再保存原 preferences，最后发布账号与新 epoch；持久账号写入失败时卡片保持撤销态。首次主应用启动在同锁内初始化旧账号记录，FormExtension 从原子账号文件读取身份与 epoch，不依赖另进程可能过期的 Preferences 缓存。同步开始捕获 epoch，提交时再比对，避免同账号退出/重登后的旧请求接续。账号和快照写入必须等当前已发卡片更新结束，退出开始的内存修订仍立即阻止后续卡片；没有将系统已显示卡片宣称在失败/服务挂起时必然瞬时清空。

ScheduleLocalStore 增加同一提交代次标识与已验证上一整份正式快照备份（`snapshot-v1.backup.json`）；备份写失败不提交新正式快照。正式文件损坏时只读取整份有效备份，归属过滤仍生效，并在首页提示备份恢复/建议重新同步；读IO失败不假装为空。没有有效备份时完整课程+考试成功暂存的同步可修复损坏正式快照，课程部分成功、仅考试或仅校历不能覆盖未知损坏数据。单条课程/考试记录、日期和数值无效也当损坏处理，.tmp 永不被当作已提交。退出先清空备份再清正式文件，避免以后正式文件损坏从备份恢复退出前学校数据；自定义日程保留。未证明断电目录元数据持久性，也未提供多代备份/跨账号历史恢复。

`ScheduleWidgetDelivery.ts` 从同一个已提交快照生成一次 payload，去重 ID、逐张调用前后核对账号/epoch/快照与节次文件 stamp；某张系统更新失败不阻止其它卡片，但明确返回失败列表，不吞取消。刷新时间设置失败仍可沿系统周期刷新。生产 Publisher 使用文件锁与原子账号、返回实际失败，快照无法读取时尽力发空 payload 并报告应重同步；没有卡片时不读取无用 payload。前台重试失败记录 Logger，FormExtension 失败申请5分钟后重试；注册/移除ID也使用锁和原子替换。

ScheduleSync 保存成功后若卡片发布失败，保留已提交课程/考试/学期并返回独立 widgetWarning；首页分别显示考试/卡片警告，提供“重试卡片”，该重试只读取已提交快照，不重拉教务或追加认证。设置页展示“课表已保存，卡片失败”的真实状态，不再一律提示成功。节次时间保存同样锁住并原子替换、写失败上抛，读取默认时间表不再产生首次写入，避免持锁发布中重入写。校历/学期设置写入也在读改写全段锁内核对持久账号。

本批实现应用参与者的文件锁协议，设备独立文件句柄竞争测试不等价于真实两个进程/FormExtension/系统桌面交互验收。实际桌面添加、更新失败后的显示与重试按钮、账号切换/退出和主应用跨进程竞态仍待集中设备/真机验证；被删除卡片的旧注册ID若系统没有回调移除会继续报告失败，未新增后台扫描修复器。Task 14 整体及其真实交互大项继续不勾选，发布配置最后。

**第九批最终验证（2026-12-05 22:44）：** `entry/build/parity/20261205-224140-334/result.json` 为 **passed**，commit=6432bfe，dirty=true（第九批未提交）；本地 **573 项**、5557设备 **372 项**、Web脚本 **14 项**零失败/错误/跳过。debug/release/ohosTest构建安装、release冷启动/存活（PID 21506）、分享两次打开/取消、崩溃检查全部通过，release日志无本次DebugRunner START/SUMMARY、JSERROR/Uncaught/Fatal，崩溃检查No crash logs found。新增10项同步故障与8项卡片发送回归均在本地/设备执行，新增1项真实锁句柄竞争及扩展原快照文件测试验证备份/epoch/节次同锁和退出不复活。

首批223720报告本地573通过但debug编译遇.ets重抛Error类型限制，已修复；223821中间完整573/372通过，不替代节次写锁、备份恢复提示和读失败清空卡片等最后源码的224140证据。用户只要求先提交一次：6432bfe已创建，第九批保留未提交。真实卡片/两进程竞争和新增按钮交互仍待验证，不以fixture冒充。无真实凭据/密码/SMS、卸载/账号重置/签名发布改动，5555旧账号保留。

**状态（2026-12-05）：** Task 14 响应分类、预热复用/账号边界、共享学校恢复/路线单次预算、指纹与来源落地处理已实现，并已实现第四批课表串行暂存、部分成功和原子快照；详见分批证据。第五批已补课表读取归属、退出清理与独立卡片刷新入口保护；第六批已补乐学/DDL 归属、原子快照、并发编辑保护与退出迁移。第七批已补空教室当前校历/分页、同楼合并、失败停止刷新和发布版本校验。第八批已补跨四类教务仓库的预热/业务 Cookie 共享及失败失效。第九批已补课表损坏恢复、文件锁协调、持久卡片账号/epoch和发布失败反馈与独立重试；剩余真实跨进程/卡片/系统联动/校园网络验收按原待办推进。独立登录属于 Task 4，不计为本任务完成。

**真实校园业务验收（2026-12-06，Task 4/13/14）**

- [x] 在 release 版 DDL 编辑器新建手动日程，选择日期和时间后保存。冷启动重新进入 DDL 页可见同一标题，打开详情并确认删除后，该条目从列表移除。证据在 `entry/build/ddl-ui-cycle.log`。

- [x] 桌面课表卡片的添加、无课日显示、点击打开课表及移除。API 19 模拟器保留上轮同步的真实课表，12 月 6 日（周日）从桌面长按 BIT101，选择“卡片 → 添加至桌面”。系统 FormMgr 登记了 `EntryFormAbility` 的 `widget` 实例，桌面显示“今日无课”。点击后进入含周一至周日表头的课表页。通过桌面移除卡片后，系统登记也随之消失。设备截图在 `entry/build/widget-added-20261206.png`，跳转后的界面节点在 `entry/build/widget-route-20261206.txt`。合成有课日及三张课程翻页已在下述无需账号批次补验；真实账号有课日后续回归。

- [x] 校内模拟器用指定账号已有的校园会话执行课表页完整同步，再冷启动读回。`COURSE_SCHEDULE_SYNC` 在进程 3426 保存 2026-2027-1 学期的 5 条课程、0 条考试，学期首日为 2026-08-31。`COURSE_SCHEDULE_READBACK` 在进程 4109 从主快照读回相同版本、学期、首日和条数，游客视图为空。两次 HiLog 汇总均为 `passed=1 failed=0`，分别耗时 1353 ms 和 106 ms。

- [x] 校内模拟器通过真实教务数据验收空教室查询及“隐藏占用”。`SCHOOL_BUSINESS_LIVE` 通过页面模型展开良乡校区文萃楼 B，查到 11 间教室，其中 7 间当天有占用。以当天第一节 08:00 核对，筛选保留 8 间，教室名单与第一节无占用的记录逐间一致。11:02 的 HiLog 汇总为 `passed=1 failed=0 duration=7054ms`。

- [x] 在 BIT101_Parity_API19 模拟器用指定账号执行 `SCHOOL_BUSINESS_LIVE`。经 LoginCoordinator 校园独立登录、乐学日历同步，再向教学中心查询本学期、课程和考试。12 月 6 日 10:44 的 HiLog 记录为 `mode inner school true lexue true calendar events 0 teaching center true`，学期 2026-2027-1、课程记录 5 条、考试记录 0 条。`SUMMARY target=SCHOOL_BUSINESS_LIVE total=1 passed=1 failed=0 duration=5727ms`。
- 本轮真实登录发现学校 CAS 成功跳转时签发 `SOURCEID_TGC`。原先仅识别 TGC、CASTGC，导致身份校验失败。现已让学校登录和教务会话复用共享域名、有效期及票据名检查，并添加回归断言。
- [ ] 在可访问 `webvpn.bit.edu.cn` 的校外网络运行 `SCHOOL_LEXUE_WEBVPN`。12 月 6 日 10:34 的模拟器使用校内网络，校内无法访问该域名，本次表现为 DNS 解析失败（RCP 1007900006）。校内验收走上面的 `inner` 直连用例，校外 WebVPN 尚待实测。

**无需真实账号的收口批次（2026-12-06，基线 25939ce）：**

用户要求先提交一次，已提交上一批为 25939ce，本批工作保留在工作区。正式 bundleName/版本/签名及后端鸿蒙更新通道经用户明确留待后续；后端 /version 在携带 harmonyos/1.0.0 的公开探测下返回 404，未伪造正式发布地址。其余原未勾选项已按“实现/替身验收”与“真实账号/发布配置”拆开维护。

- 实际 LoginPage 与 LoginCoordinator 接本机认证替身：短信取消两域零提交、空验证码校验、错误验证码提示后重试、学校成功即可进入校园、12 秒后迟到社区结果不能提交。已有分域续期/冷却/退出测试继续运行；新增同域并发登录替换拒绝、跨存储逐步回滚和回滚异常继续清理、资料保存版本校验。
- 实际账号页面组件通过回环 HTTP API 完成头像 JPEG multipart、昵称和签名编辑，并在新进程重读；个人页设置/消息/粉丝/关注入口可见且边界互不交叠。原生四类消息各显示本机数据和分类角标。合成 fixture 不写正式账号 preferences。
- 原生话廊列表与详情接本机 API：隐藏/取消隐藏刷新列表及评论，主评论跨页，图片上传成功后以空 text 和 image_mids 提交。验收修复了构造器捕获未被 ArkUI 观察对象导致数据返回后列表不更新的问题，改为激活模型时重绑观察者。
- Web SDK 回调由错误的 fileSelectorParam 修正为 fileSelector，真实系统文档选择器回传文件；容器重建后锚点位置和后退历史恢复。外链和 download 经系统路由到 test-only Ability，精确核对 URI。测试页/接收端只存在 ohosTest HAP，release HAP 逐成员扫描隔离。
- 地图先在线取得公开瓦片，切到中关村校区，再冷启动为禁网数据源。中心、缩放相同，缓存 PNG 在实际 Web 地图完成绘制，离线源请求次数为零。系统日历获得用户界面授权后创建 1 条测试日程及 2 次课程事件，重复写入被去重，按唯一 identifier 删除并再次核对不存在。
- 旧无路线/归属的 lexue_cookie_jar 改为版本化一次迁移；当前 scoped jar/社区登录/安全凭据/设置/手动数据保留。删除和 marker 两个 flush 边界故障、重启重入及幂等已测试。教学中心入口在保存业务 Cookie 前执行 wdkbby 首页/配置/语言与目标应用完整预检。
- 调试过程中 test-only 组件漏初始化话廊设置曾产生一份 jscrash（20261206143815），已修复测试 Ability 初始化并保留原始记录。门禁保存执行前后的 crash 基线，仅相同旧记录可视为本次无新增；新增或无法读取记录仍失败，并有判定契约测试。没有删除历史故障记录。

可重复入口：scripts/Test-Parity.ps1 -Device <serial> 自动构建安装 test HAP，启动 scripts/guest-fixture.cjs（仅 127.0.0.1）、执行 scripts/Test-ParityGuest.ps1 的界面/HTTP/跨进程检查，再执行 release 门禁；结束清理合成文件并恢复测试前地图设置。新的最终结果以本节下方最新证据为准。

**最终完整回归（2026-12-06 19:33）：** `entry/build/parity/20261206-191901-004/result.json` 为 **passed**，基线 25939ce、dirty=true。API 19 模拟器 127.0.0.1:5555：本地 **584 项**、设备 **394 项**、Web 脚本 **14 项**均为零失败/错误/跳过，另有 **13 组**实际组件/系统交互流程通过。debug/ohosTest/release 签名构建、release 测试资产隔离、冷启动/存活、系统分享、话廊横滑/点击、深浅色及设置冷启动恢复全部通过。门禁契约另测 10 项报告判断与 6 项崩溃基线判断。首次评论自动化因列表保留滚动位置找不到屏外节点失败，修正为关闭重开评论面板后，独立复跑及本次完整门禁均通过；失败原始报告保留。

**桌面卡片补验（完整门禁之后）：** ohosTest 新增 WidgetFixtureAbility/FixtureFormAbility，仅操作测试模块 cacheDir/parity-widget；生产 EntryFormAbility 只增加可重写的目录方法，默认仍为原 filesDir。系统桌面实际添加 fixture_widget，显示三门合成课程并翻到 2/3、3/3，课程名/教室/时间/节次同步变化（`entry/build/widget-third.json`、`widget-third.png`）。撤销测试身份后卡片清空为“先在应用内获取课表”；进程重开后重新发布三课程。注册无效卡片 ID 引出真实 FormKit 更新失败，提示“部分桌面卡片更新失败，请重试卡片”；移除无效 ID 后原快照发布成功（`widget-failure.json`、`widget-retry.json`）。这些操作复用生产快照/发布器及卡片 UI。未把单次显示验证当作确定性多进程竞态压力证明；系统挂起和正在发送的调用不可撤回等边界保持原说明。

卡片补验后的 test HAP、debug/release 再构建成功，最终 release 隔离扫描、覆盖安装/启动及存活检查通过（PID 30894，`widget-release-final.log`、`widget-release-run.log`）。`widget-final-crash.log` 仍为同一 20261206143815 历史记录，release 日志未命中 DebugRunner START/JSERROR/Uncaught/Fatal。未重跑整套 584/394 以冒充补验后证据；上述完整门禁与卡片后的定向验证分开记录。未通过的桌面自动脚本选中了另一张卡片，已移除该脚本；补验为实际设备操作证据，不声称已进入无人值守门禁。已移除测试卡片、核对 FormMgr 无登记、清理测试快照/身份文件，回环服务与端口转发均结束；CURRENT_DEBUG_TARGET=NONE。

卡片复验入口：先 `devecocli build`、`devecocli build --modules entry@ohosTest`，用 `devecocli run --module entry --device <serial> --skip-build` 覆盖安装主应用；devecocli 不支持 test feature 安装/启动时，用 HDC 安装签名 ohosTest HAP，再执行 `aa start -b com.example.bit101harmonyos -m entry_test -a WidgetFixtureAbility`。点“卡片课表”，桌面长按 BIT101 → 卡片，切到显示“合成课程1”的测试卡片后添加；必须核对 FormMgr 的 abilityName=FixtureFormAbility，不用普通 widget 冒充。上下滑动验收 1/3→2/3→3/3；测试页“卡片退出”应清空，再冷启动“卡片课表”恢复；“卡片失败”注入无效 ID，“卡片重试”移除它并重新发布。最后桌面移除测试卡片，测试页点“卡片清理”。测试 UI 使用生产 WidgetCard 的副本，变更生产卡片 UI 时须同步该副本，不把测试壳当独立产品实现。

**无需账号批次的历史 Todo 口径：** 当时清单 10 条未勾选：8 条真实账号/校园网络验收、2 条用户明确延期的发布配置。无需真实账号的既定实现及主要模拟器流程已有证据；确定性多进程竞态压力、全部真实内容/大字号/传感器组合不在本批已验收声明内，不能据此宣称全场景无遗漏。本批没有读取真实凭据或执行真实登录，未修改正式签名/版本/更新地址，改动保留工作区。

## 5. 明确不做

- 保留课程表、考试、自定义日程、DDL 和空教室现有产品入口与平台实现；按 Task 14 补齐 1.4.6 的恢复、隔离和同步可靠性，不整体重写。
- 不照搬 Android 的 Hilt、Room、DataStore、Compose 模块结构；这是平台实现差异，不是产品差距。
- 不因 Android API 模块存在 `/scores`、`/papers`、课程资料接口就立刻原生化；当前 Android 主导航也没有这些完整用户入口，需单独产品立项。
- 不用普通 preferences/AppStorage 保存明文密码来换取自动登录。
- 不追逐 Material Shared Axis、padding、颜色、圆角和 toast/snackbar 的逐像素一致，除非影响可读性、点击、重叠或流程正确性。
- 不移植 Android 已删除的 `features:mine` 模块；只对齐当前 `features:user` 行为。

## 6. 建议里程碑

### 当前状态总览（2026-12-06）

此表区分实现和验收，不再用重复的总任务复选框把“待真机”显示成“尚未开发”。每条实际 Todo 只在第 4 节维护；历史 Progress 按日期读取，当前状态以本表及各 Task 的 1.4.6 增量为准。

| Task | 实现状态 | 剩余开发/配置 | 设备及外部验收 |
| --- | --- | --- | --- |
| 1 发布 | 客户端元数据请求头、旧乐学 jar 幂等迁移及 release 测试资产隔离已实现 | 正式包名/版本/签名由用户确定 | 正式包冷启动及升级 |
| 2 资料 | 三项资料编辑、multipart 上传及冷启动读回已用本机 API 驱动真实组件验证 | 无已确认的剩余实现 | 正式账号服务端一致性 |
| 3 Web 会话 | 独立 token/退出隔离已有脚本，系统文件选择、网页重建历史/滚动及外链下载已设备验证 | 无已确认的剩余实现 | 真实网页登录与成绩页 |
| 4 独立登录 | 三入口、分域提交/回滚、完整教务预检、取消与迟到结果版本保护已实现；登录替身设备流程通过 | 无已确认的剩余实现 | 真实账号组合及失败恢复 |
| 5 SMS | 实际登录组件的取消零提交、空输入、错误码重试及进入校园后迟到社区不提交已验证 | 无已确认的剩余实现 | 真实学校短信挑战 |
| 6 安全恢复 | 分域续期、摘要、冷却、前台联网限制和一次重试已验证；HUKS 新进程密文读回通过 | 无已确认的剩余实现 | 真实到期/验证码/撤销和重登 |
| 7 消息 | 原生四类消息与独立未读角标已有本机 API 设备证据 | 无已确认的剩余实现 | 四类正式账号消息 |
| 8 关注/粉丝 | repository 分页/关系变更 fixture 已覆盖，个人页四个入口边界无交叠 | 无已确认的剩余实现 | 正式账号关注变更和返回刷新 |
| 9 话廊 | 设置冷启动/横滑、挂载列表屏蔽刷新、评论分页及纯图片 HTTP 提交均有设备替身证据 | 无已确认的剩余实现 | 正式后端数据回归 |
| 10 更新/日志 | 普通/强制更新弹窗、自动检查开关冷启动、日志分享与系统接收文件已验收 | 正式鸿蒙更新通道由用户确定 | 正式下载地址跳转 |
| 11 外观 | 固定中性颜色已收口，原生组件深浅色资源和登录可滚动布局已验证 | 无已确认的剩余实现 | 集中真实内容/大字号视觉回归 |
| 12 地图/Web 体验 | 地图中心/缩放冷启动、零网络缓存瓦片绘制、Web 重建历史/滚动/文件/路由均已验证 | 无已确认的剩余实现 | 真实账号网页状态归 Task 3 |
| 13 回归 | 本地/设备/真实组件本机 API/release 系统交互及测试资产隔离已进入完整门禁 | 无已确认的剩余实现 | 后续真实账号批次复用同门禁 |
| 14 学校业务 | 响应分类、单次共享恢复、部分同步、原子缓存/归属/退出迁移及故障测试已验收；系统日历写入/去重/清理通过 | 无已确认的剩余实现 | 校外 WebVPN、真实账号集中回归；确定性多进程竞态压力仍无直接证据 |

### 后续里程碑

1. **A：独立身份与社区恢复。** 完成 Task 4/6 的新增实现和测试，再完成 Task 3 的 Web token 行为；保留既有短信及安全存储能力。
2. **B：学校业务可靠性。** 完成 Task 14，验证故障不丢数据、切号无串数据；完成账号隔离所需的数据兼容与清理；发布迁移配置最后收口。
3. **C：功能体验收尾。** 完成 Task 11 外观剩余项和已实现功能的模拟器交互，继续补自动化覆盖。
4. **D：设备验收和集中真机回归。** Task 13 贯穿功能批次；优先补模拟器功能交互，再集中验证真实账号、校园网络及系统联动，按实际完成阶段记录证据。真机后置不阻塞代码实现。
5. **E：发布准备（最后）。** 功能对齐后再完成 Task 1 正式身份/版本/签名/请求头/发布迁移和 Task 10 正式更新通道；本轮不提前推进。

达到 1.4.6 基线对齐需要新增实现及其自动化门禁通过，不能继续使用旧“完成 Milestone D 即基本对齐 1.4.0”的结论；正式发布另需身份、签名、更新通道和必要设备验收。

## 7. 二次查漏结论

- **数量口径：** 当前是 14 个任务簇，不是 14 个原子 Todo。保留原 Task 1–13，新增 Task 14 负责跨课表、DDL、空教室的学校业务可靠性；登录和 Web 增量归入原 Task 3/4/6，避免重复建设。
- **设备口径：** 模拟器优先验证可重复的 UI、导航、状态恢复、错误处理和系统调用；账号、短信、校园网络、传感器、权限及真实后端联动统一真机后置，后续集中验收。
- **审计基线：** 当前产品参考为远端 `origin/main@909ef71`（1.4.6）；本地 Android 工作分支仍为 `6d79f18`（1.4.0）。Android 参考目录未快进；后续功能实现进展见 Task 4 的 2026-12-05 记录。
- **覆盖范围：** 1.4.0 全导航和各功能审计记录继续有效；本次增量复核了 5 个新提交、上游 README/关键认证与业务实现，以及鸿蒙登录、自动恢复、网络头、Web 注入、课表存储与乐学/DDL 提交流程。其他已有功能按原证据保留，不宣称已重新全量验证。
- **新增结论：** 1.4.6 没有要求新增普通用户产品入口，但改变了独立登录及失败保留的语义，并增加学校同步与账号隔离保障，故新增 Task 14。Task 4 的旧两域绑定验收已替换；帖子分页和纯图片评论继续归 Task 9，本机 API 驱动的原生设备验收已通过，正式账号回归仍单列。
- **不计入项：** `/reaction/stay` 只有接口声明、没有实际调用；`/scores`、`/papers`、`/courses`、`/variables` 以及管理端 reports/bans 在当前 Android 版没有普通用户入口，因此不作为本轮鸿蒙对齐任务。
- **残余风险：** 静态源码无法证明后端动态开关、短信 challenge、系统权限、Web 登录态和真机交互在所有环境下绝对无遗漏；这些只能通过 Task 13 的接口 fixture、debug/release 构建和设备回归继续收口。
- **最新回归（2026-12-06）**　基于 25939ce 与工作区改动，`entry/build/parity/20261206-191901-004/result.json` 为 passed。本地 584 项、API 19 设备 394 项、Web 脚本 14 项、界面集成 13 组通过。完整门禁后补合成桌面卡片显示/翻页/撤销/冷启动及真实 FormKit 失败重试，并定向重建及检查 release；分阶段证据见 Task 14 收口批次。本轮未使用真实账号。
