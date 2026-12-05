# HarmonyOS 功能对齐交接（2026-12-05）

## 今日收尾：第十批外观提交，停止继续开发

- 用户最新指令为“先提交吧，今天先到这里”。本次提交包含第十批外观源码、配对资源、主题验证脚本、设备测试和相关文档；提交完成后的准确提交号以 git log -1 为准。下方23:16的“本批未提交”是提交前历史状态，本段优先，不需要重复开发或重复提交。
- 最后业务代码已由 entry/build/parity/20261205-230544-527/result.json 的完整16阶段门禁验证：本地573、设备373、Web14全过；此后仅更新文档，没有再改业务代码。截图、布局和校验值保留在该目录theme/。
- 按用户要求今天停止，不启动下一项，不推送。原应用主题/旋转已恢复；5555原账号实例及5557游客实例保留，未卸载或重置。没有运行中的门禁进程。
- 下次从主Todo Task11/13 的本地自定义DDL/日程 CRUD、日期时间弹层与页面配置重启恢复等可重复交互接续；Task11/14的真实业务视觉、传感器旋转、卡片跨进程、校园网络/短信和系统接收端仍按既有边界后置，发布配置最后。

## 23:16 提交前验证快照：已提交第九批；第十批外观完整门禁 passed

- 本轮用户要求“提交一次，然后进行下一项”。已提交第九批21个文件为 **ce1a3bc**（`fix(schedule): 保证课表快照恢复与卡片发布一致性`），提交后工作区干净，未推送。之后第十批外观颜色/验证/文档为新的未提交改动，**没有创建第二个提交或重写 ce1a3bc**。
- 本批接主Todo Task11：审计已有Index/消息/用户/话廊主页面的系统语义色，补卷切换栏、日期/节次/FAB、课程/考试/自定义详情与编辑弹层、DDL列表/卡片/编辑器、空教室及我/空教室设置错误文本。背景/中性文字改系统语义色，状态/DDL紧迫度/完成/选中轨道使用base/dark配对资源，补item_title_font暗色资源。DDL原连续deadline ratio保留，用两层资源混色，空闲/占用状态对比度静态检查均超过8:1。课程分类色、彩色卡片白字、图片黑底/遮罩保留。
- 新增 `docs/2026-12-05-theme-capability.md`，记录devecocli官方本地文档/SDK评估：wallpaper.getColors从API9废弃、壁纸管理有系统应用边界，未确认普通应用在当前API19可靠取得壁纸主题色的公共路径。Task11能力评估项已完成，不新增假动态主题开关/系统权限；系统深浅色不是壁纸取色。
- 新增 `ohosTest/ThemeRuntime.test.ets` **1项**，真实UIAbility窗口API检查Light/Dark/System、PORTRAIT/AUTO_ROTATION_RESTRICTED、真实Preferences保存和按主应用资源名读取深浅资源值，结束恢复原设置。不将方向策略等同传感器横竖转换。
- 新增 `scripts/Test-ParityTheme.ps1` 并接入 Test-Parity 的 **release-theme** 阶段。实际设置页切换亮/深色和旋转，检查 theme-page/schedule-shell/ddl-list-page/ddl-editor/free-classroom-page 的已解析底色，保存每模式5组PNG/布局，分别冷启动确认主题与旋转保存值恢复，最后选择System并恢复原来的跟随系统/autoRotate=false。只打开/取消DDL编辑器，不创建业务数据、不修改设备全局主题，不动已有账号。
- **最终完整门禁 passed**：`scripts/Test-Parity.ps1 -Device 127.0.0.1:5557`，证据 `entry/build/parity/20261205-230544-527/`，commit=ce1a3bc、dirty=true。**16阶段**全部exitCode=0：本地 **573**、设备 **373**、Web脚本 **14** 项零失败/错误/跳过；debug/release/ohosTest构建安装、release冷启动/存活（初始PID 13136）、分享两次打开/取消、release主题交互/两次冷启恢复和崩溃检查通过。初始release日志无DebugRunner START/SUMMARY、JSERROR/Uncaught/Fatal；主题脚本再次冷启后也确认原设置恢复与页面可用，最终崩溃检查No crash logs found。
- 截图在上述目录 `theme/light-*.png` / `theme/dark-*.png`，对应布局JSON保留；`theme/appearance-comparison.png` 为设置/DDL编辑器/空教室六图对照，已人工查看，对应 `sha256.json` 记录11张图（10原图加1合成图）。对照图只展示游客/无数据/编辑初始态，不冒充真实课程/DDL/教室数据视觉验收。单独debug脚本预验证在entry/build/theme-preview，不能替代最终release证据。
- 过程失败报告保留：`20261205-225208-372`新增窗口测试用ApplicationContext获取窗口失败（原372项过）；`225444-009`更换UIAbility上下文后因测试HAP的资源ID对主HAP无效而失败（仍原372项过）。已改从当前UIAbility取窗口并按主应用资源名获取颜色，最终新增用例通过。独立截图脚本首轮补了游客“设置”入口fallback，未绕过断言或放宽既有门禁。最后补深色切换栏层次后才运行上述最终门禁。
- 构建、部署、日志与官方文档入口仍为devecocli；UI自动化/截屏、测试HAP安装及aa test为CLI缺失能力的既有hdc回退。未为纯颜色改动添加镜像本地单元测试，本地数量保持573，设备增加1项真实窗口测试。
- **未验收/限制**：Task11全量颜色适配和整项仍不勾选。真实DDL卡片完成/渐变数据、所有详情/日期时间弹层、真实课表/教室/消息/用户/帖子内容、Map/Web内容、大字号/不同机型、系统全局模式变化与传感器实际旋转仍待后续。Task14真实桌面卡片/跨进程/校园网络/SMS和系统接收端继续集中验证；发布配置最后。
- **下一步**：继续主Todo Task11/13 的可重复功能交互，优先真实本地自定义DDL/日程的添加编辑完成删除、日期时间弹层及主页/顺序/隐藏配置的重启恢复，保留用户数据和原设置；后续补传感器旋转及真实业务视觉。不要重复实现已完成的深浅/旋转持久化控制器或前九批认证/同步代码。不要因本批截图通过整体勾Task11/14；正式包名/签名/发布通道仍最后。
- 当前HEAD=ce1a3bc，本批新颜色/脚本/设备测试/两份计划与能力说明未提交，全部保留。CURRENT_DEBUG_TARGET=NONE，未读取真实凭据/真实密码短信/卸载重置账号或修改签名/发布配置；5555原账号实例保留，本批用5557游客实例。最终源码之后仅修改文档及生成证据图，门禁进程已结束。

## 22:44 历史接续基线：已提交前八批；第九批课表/卡片完整门禁 passed

- 用户本轮要求“提交一次，然后进行下一项”。已将之前验证过的全部103个源码/测试/脚本/文档文件提交为 **6432bfe**（`feat(auth): 对齐独立登录与学校数据同步可靠性`），提交后工作区干净，未推送。提交前检查未含凭据/签名/本机配置路径。之后第九批为新的未提交改动，**没有自动创建第二个提交或修改6432bfe**。
- 第九批收口 Task14 的课表提交/卡片一致性实现：新增 `schoolSchedule/ScheduleAccess.ts` 和 `ScheduleWidgetDelivery.ts`，补正式快照损坏恢复、卡片失败反馈/独立重试、跨调用者文件锁和持久卡片账号/epoch。主 Todo 对应实现项已勾；Task14整体与真实系统交互仍待验收。
- `ScheduleAccess` 使用官方 File.tryLock(true)/unlock 的同一稳定锁文件。主应用快照提交、FormExtension/前台独立发布、卡片ID变更、校园账号持久化和节次时间写入都参与协议；同步已持锁时调用方避免重入，写入依旧检查字节数/fsync/rename。锁忙异步最多等5秒，失败明确可重试；锁文件不删除。独立文件句柄竞争已经在设备验证，未声称真实两进程/系统卡片竞态已验收。
- TokenStore 账号变更在文件锁内先撤销原子 `identity-v1.json`，再写原Preferences，最后写新账号/epoch；失败保持卡片撤销态。首次主应用启动在同锁下初始化旧账号卡片记录。FormExtension读原子文件而不是另一进程可能过期的Preference缓存；同步开始捕获epoch，提交锁内再核对。账号撤销须等已发出的单次卡片系统调用完成，退出开始的内存修订先阻止后续发布，无法撤回系统已受理请求。
- ScheduleLocalStore 对正式文件、单条课程/考试、日期和数值做损坏检查。保存前备份上一份已提交整快照到 `snapshot-v1.backup.json`；备份失败不替换新正式文件。正式损坏只回读有效整备份并继续按owner过滤，首页提示备份恢复；无有效备份时仅完整课程+考试成功同步可修复，考试部分失败/仅考试/仅校历不覆盖未知丢失数据，读IO失败不当空成功。.tmp永不当已提交。退出先空备份再空正式文件，防止退出后从备份复活学校数据，自定义保留。不是多代备份/断电目录持久性证明。
- 卡片只从已提交快照读一次payload，逐张调用前后核对账号epoch、课表/备份和节次文本stamp；不可用ID继续其它卡片但返回失败列表，取消/新版本停止后续发送。快照无法读取时尽力发空payload并报重同步。更新刷新时间失败允许系统周期继续；FormExtension失败申请5分钟后刷新，前台下次进入也重试。已删除卡片若系统未回调移除旧ID仍会提示发布失败，未加后台注册清理器。
- ScheduleSync保存后遇卡片失败保留完整课表并返回独立widgetWarning，首页有“重试卡片”，只读本地已提交数据，不重拉教务或再次认证；考试和卡片警告独立。设置页也展示保存成功但卡片失败的真实状态。学期/首日读改写加锁核对持久账号。节次文件写入纳入同锁/原子替换、失败上抛，读取默认表改为纯读，避免持锁发布中重入写。
- **最终完整门禁 passed**：`scripts/Test-Parity.ps1 -Device 127.0.0.1:5557`，证据 `entry/build/parity/20261205-224140-334/`，报告 commit=6432bfe、dirty=true（第九批未提交）。本地 **573**、设备 **372**、Web脚本 **14** 项全过；debug/release/ohosTest签名构建安装、release冷启动/存活（PID 21506）、分享两次打开/取消及崩溃检查全部通过。release日志无DebugRunner START/SUMMARY、JSERROR/Uncaught/Fatal，崩溃检查No crash logs found。
- 新增ScheduleSync故障回归10项和ScheduleWidgetDelivery回归8项（本地/设备均注册），新增1项设备真实文件锁竞争测试，扩展原真实快照文件测试覆盖备份和退出后损坏不复活。覆盖发布失败保留快照/警告、多个卡片失败隔离和取消、新epoch/stamp变化、损坏备份恢复/完整修复限制、备份写失败、实际独立句柄互斥/异步等待、账号epoch更换及节次保存同锁。
- 首批`20261205-223720-149`本地573通过但debug构建因新增.ets重抛缺Error类型失败，已修复；`20261205-223821-340`中间完整573/372 passed。之后补节次文件锁/备份提示/读取失败空卡片等调整，最终以上述224140同代码573/372为准，所有过程报告保留。最后业务代码之后仅改文档，门禁工具进程已完成。
- **待验收/限制**：真实桌面添加与更新、发布失败后的显示和重试按钮、真实跨进程主应用与FormExtension竞争、账号切换/退出、系统调用超时/进程终止仍未交互验证；文件锁协议和设备句柄fixture不替代这些。不能保证系统挂起/失败时已经显示的卡片瞬间撤销，不能撤回已发系统调用，断电目录元数据持久性没有证明。真实校园网络/SMS/系统接收端依然集中真机后置。
- **下一项**：按主Todo推进Task11主题及其余可重复模拟器交互验收，同时将Task14卡片真实交互/跨进程项列入后续集中验证，不重复开发已完成的认证/DDL/空教室/共享池/本批文件锁。正式包名/版本/签名/发布配置和通道继续最后。没有用户授权时不要自动再提交或推送。
- 当前HEAD=6432bfe；第九批源码/测试/两份文档未提交，所有文件保留。CURRENT_DEBUG_TARGET=NONE；未读取真实凭据、未真实密码/SMS、未卸载或清现有账号、未改签名/发布配置。5555原账号实例保留，门禁仍为5557游客实例。

## 22:20 历史接续基线：第八批跨仓库教务预热完整门禁 passed

- 本批收口 Task 14 跨四类教务仓库的业务 Cookie 与预热复用，主 Todo 对应项已勾实现完成。Task 14 整体、课表/卡片一致性大项及真实业务验收仍不勾选。功能优先，发布配置继续最后。
- 新增 `services/school/TeachingCenterPool.ts`，生产课程/考试/校历/空教室入口均经 TeachingCenterScope 的显式 preparation 接入默认共享池。同路线/基地址通道串行，源身份包含账号、退出修订、学校版本、Cookie 内容与作用域/安全属性，忽略过期时间漂移但真实过期失效。每次读取并核对持久来源，再把已成功业务 Cookie 完整恢复到当前客户端 jar，之后才复用公共与目标应用标记，各实际客户端仍有自己的 jar。
- `TeachingCenterWarmup` 支持 prepared 集合，公共 wdkbby 首页/配置/i18n 只执行一次，各应用补自己的首页。目标/public/业务失败清通道 Cookie/全部标记和工作 jar；成功后深拷贝保存响应 Cookie 的新增、替换、删除。不同路线/基地址/账号不复用。校历仅公共初始化之前按需用已有 SSO bootstrap，改用当前工作 jar，不从旧持久 dump 覆盖共享 Cookie；不增加空密码 TGT/认证流程。
- 排队前捕获账号/修订/学校版本，身份读取失败先等前项结束再处理，不在前项网络期间清它的 jar；无身份/取消消费者在恢复来源前停止。退出/学校版本变化清生产池，在途晚到结果不可重建失效状态；业务返回前再核对账号和版本。共享网络队列不占认证提交锁，失败先退出共享队列再进入原恢复器，一次恢复预算不扩大；第二次 401 无第三次业务调用。
- 所有生产仓库默认共享；显式注入 identityReader 时默认隔离，测试跨仓库需要同一 teachingPool。新增 clientFactory/cookieLoader 让实际仓库的独立客户端和恢复新建分支可用替身验证。无 preparation 的旧 scope 调用保留本地兼容行为，生产四类全部使用新的显式 preparation。
- **最终完整门禁 passed**：`scripts/Test-Parity.ps1 -Device 127.0.0.1:5557`，证据 `entry/build/parity/20261205-221732-754/`。本地 **555**、设备 **353**、Web 脚本 **14** 项全过；debug/release/ohosTest 构建安装、release 冷启动/存活（PID 31859）、系统分享两次打开/取消、崩溃检查全部通过。release 日志无本次 DebugRunner START/SUMMARY、JSERROR/Uncaught/Fatal，崩溃检查 No crash logs found。
- 新增 `TeachingCenterPool.test.ets` **21 项**，含不同实际 jar/四仓库调用链、公共/目标初始化次数、业务 Cookie 传递和删除、串行/队列取消、读源失败、身份读取错误、过期/路线/账号/版本失效及共享池→认证提交锁→一次恢复预算回归，均本地/设备注册。新增 `ohosTest/TeachingCenterCookies.test.ets` **1 项**在设备用真实 URL API 验证域名/路径过滤和跨 jar 请求 Cookie。Local Hypium 的 @ohos.url 为模拟实现，local 用实际 jar 内容检查；设备单独验证真实 URL/header，不以 local 模拟结果冒充 Cookie 域匹配。
- 过程报告全部保留：首轮 `20261205-220552-302` 参数误置底层 GET 编译失败；`220959-402` fixture 构造字段编译失败；`221101-546` 的 Cookie URL mock 断言失败后修正为 jar 内容并另加设备真实 URL 测试；`221642-085` 新恢复 fixture 缺显式返回类型编译失败。`221333-672` 为中间完整 551/349 passed，最终添加四项失败/删除/恢复回归及注入后以上述 555/353 为准。
- **边界**：共享池是单进程内存，没有跨启动持久化新业务 Cookie，没有跨进程锁，已发 HTTP 不可撤回。真实学校域名接口/指纹302/来源恢复仍待真机，第三批相关 fixture 仍有效；本次未真实登录/短信/校园网络。真实卡片/系统联动和第五批/第七批 UI 交互限制保留。
- **下一项**：Task 14 课表提交与卡片快照一致性大项，先审计正式快照损坏/发布失败/重试、前台与 FormExtension 刷新、取消退出后已发系统调用和跨进程边界，按证据补实现与回归，不重复本批共享池或 DDL/空教室。之后 Task 11 主题及剩余模拟器功能验收；真实账号和系统接收端集中真机后置，正式发布配置最后。
- 当前 HEAD=fb540aa，所有原有及本批未提交/未跟踪改动保留，CURRENT_DEBUG_TARGET=NONE。无 commit、签名/发布配置、凭据读取、真实密码/SMS、卸载或已有账号重置；5555 原实例保留，门禁用5557游客实例。最后业务代码之后仅修改文档，门禁进程已完成。

## 22:02 历史接续基线：第七批空教室完整门禁 passed

- 已接主 Todo Task 14 空教室项并完成实现与自动化验证；Task 14 整体仍不勾选。主 Todo 为唯一清单，功能优先，正式发布配置继续放最后。
- 生产页不再读取课表历史选择学期/按月份猜学期。按 Android origin/main 的 `SchoolClassroomService` 使用 `kxjas` 当前学期 `dqxnxqcx` → 查询日期对应教学周/星期 `rqzhzcjc` → 每页 50、最多 100 页的 `cxjsqk` 占用查询，解析 JC1–JC13 中 `1_` 标记。缺学期/学年不一致/非法日期/缺周次或星期、分页缺 rows/不足/总数漂移/重复页或教室、占用单元格结构错误均明确失败；合法空 rows 为成功空结果。
- `freeClassroomRepository.ts` 同 jar 预热/校历缓存按日期、账号/退出修订/学校版本、Cookie 内容和路线隔离，忽略 Cookie 过期时间漂移，真实过期或内容改变失效；失败清校历和 scope。生产每条路线池化仓库，恢复切路线后复用实际路线 jar/校历。旧移动查询方法保留调试兼容，生产入口走新链。
- 新增 `services/jw/freeClassroomQueryService.ts` / `freeClassroomQueryPlatform.ts` / `freeClassroomPageModel.ts`，共享同楼请求、校区/日期/节次数量键与当天成功原始占用缓存。边界时刻/分钟刷新重算显示，不重复下载当天占用；午夜先清旧行再重新查询。每个消费者独立活动检查，一个离页不影响另一个有效调用者，全部离开停止后续步骤/分页及结果缓存。
- `TeachingCenterResult` 包含实际路线和成功学校版本，`TeachingCenterRecovery.runWithSession` 与 `TeachingCenterScope` 上下文支持该信息。合法的一次会话恢复结果可以发布，旧版本响应不可发布；缓存/UI 发布在短认证锁中复核账号、退出修订、结果版本、日期/页面/校区/节次。整条校历/占用链共用已有一次认证/路线恢复预算，移除空教室设置的外层全域健康包装；离页后晚到 metadata 401 在分类前取消，不再认证。
- 空教室页改接可测试状态控制器，失败停止自动刷新，保留同日/同会话旧结果并明确标记；重试/重新展开失败项强制请求；成功空结果不会重复下载。切校区/退出/离页拒绝迟到结果，学校版本变化清占用结果；主导航保活隐藏页用官方 onVisibleAreaChange([0]) 取消，校区弹层有直接重试，失败不再同时显示“未找到教室”。设置加载错误保留为可重试错误。
- 现有算法保留主体：占用改为 `[start,end)`；正课间严格小于阈值才合并，等于阈值可用，零阈值相接节次保持连续占用。时钟带秒，4分59秒不算5分钟。先校验时间表非空、有效且不重叠，非法/越界占用节次不当全天空闲。
- **最终完整门禁 passed**：`scripts/Test-Parity.ps1 -Device 127.0.0.1:5557`，证据 `entry/build/parity/20261205-215925-351/`。本地 **534**、设备 **331**、Web 脚本 **14** 项全过；debug/release/ohosTest 构建安装、release 冷启动/进程存活（PID 15514）、分享两次打开/取消、崩溃检查全过。release 日志无本次 DebugRunner START/SUMMARY、JSERROR/Uncaught/Fatal，崩溃检查 No crash logs found。
- 新增 `FreeClassroomFlow.test.ets` **27 项**及 `FreeClassroomProtocol.test.ets` **18 项**，两套本地/设备均注册。覆盖实际仓库请求链/分页/校历 Cookie 与账号版本失效、一次恢复预算及真实仓库→查询缓存的恢复结果、路线 jar 复用、无账号/取消/旧账号/午夜/重复展开/失败手动重试、空结果缓存、节次表和阈值边界。原 FreeClassroom 的历史学期 fixture 已更新为校历校验，不再要求猜学期。
- 首轮新增 fixture `20261205-214600-979` 的 ArkTS 构造器字段声明和 Cookie 缺 httpOnly 编译问题已修复；中间 532/533/534 本地及 330/331 设备报告完整保留，不冒用为最后源码。最后新增 malformed JC cell 拒绝后最终证据以上述 534/331 为准。完整门禁进程已完成，之后只改文档。
- **边界**：真实校园 kxjas 接口、真实 WebVPN/路线恢复、真实账号换号/权限/自动刷新、隐藏页可见性和新按钮交互仍待集中现场验收，fixture/模拟器套件不代替这些业务验收。缓存为单进程内存，未新增磁盘占用缓存；队列不提供跨进程互斥，已发 HTTP 不可撤回。
- **下一步**：按主 Todo 剩余项优先收口跨教务仓库预热/业务 Cookie jar 复用与失效，以及课表提交和真实卡片快照一致性大项，再做 Task 11 主题/剩余功能模拟器交互验收；真实账号/SMS/校园网络/真实系统联动集中真机后置。不要重复实现第六批 DDL 或本批空教室，不把 Task 14 整体完成。当前跨仓库仍只是认证恢复共享、各仓库拥有自己的 scope/jar，不能写成已全域共享预热。
- 所有原有及本批未提交/未跟踪改动保留，HEAD=fb540aa，CURRENT_DEBUG_TARGET=NONE。无 commit/发布配置/签名改动，无真实凭据读取、密码/SMS、卸载或账号重置；5555 原账号实例保留，门禁使用 5557 游客实例。没有运行中门禁工具进程。

## 历史接续基线：第六批乐学/DDL 完整门禁 passed

- 本批继续 Task 14 的乐学/DDL 可靠性，已完成生产入口的归属隔离、原子快照、共享同步/提交队列、并发编辑保护、旧缓存迁移及退出清理。主 Todo 仍是唯一清单，Task 14 整体不勾选。
- 新增 `services/deadline/DdlDataRepository.ts` / `DdlDataEvents.ts` / `services/storage/DdlDataPlatform.ts`，统一持久化到 `filesDir/bit101/deadline/snapshot-v1.json`。ICS/事件/当前账号导入 DDL/订阅 URL/自定义 DDL/完成状态一次临时写入、字节数检查、fsync、rename；重开不采用未提交 `.tmp`。写失败保留正式快照，不先修改内存或提示成功。
- 网络同步模块级串行，提交和手动增改/删除/完成切换共用 AuthenticationSession 短锁；网络期间允许编辑。提交合并最新完成/自定义编辑状态，同步期间的删除不被本次迟到响应复活；以后新发起同步可重新导入服务端仍存在的项目。按 Android upsert 语义保留本次下载未出现的旧导入项，原有保留天数控制展示。UID 去重和 Map 键支持特殊 UID。
- 下载前后、每个 LexueCalendarClient 网络步骤和提交前核对发起账号/退出修订/页面活动状态；不以 SSO 字段或 `default` 认领未知账号。订阅版本阻止旧 URL 响应覆盖新订阅。生产 URL 暂存到完整快照提交，列表获取入口不再导出两次；设置的获取订阅按钮也执行同一次完整同步提交。移除设置页全域健康/社区认证包装。校园登录的 Lexue 连接/下载放到认证提交锁外，Cookie 升级仍受锁和修订保护，避免日历服务提交重入死锁。
- 旧 preferences 只迁移自定义 DDL 和完成状态；无法确认归属的导入项清理并提示重新获取，仅显式当前账号、有效时限的旧 URL 可迁移。先提交迁移快照标记再尽力清旧键；写失败可重试，清理失败不重读旧键、不阻止已成功迁移。退出在撤销身份后清导入日历/事件/DDL/URL，自定义与完成状态保留。清理失败继续退出，归属过滤确保无账号/其他账号不展示残留，再次退出可以重试。
- DdlStore/LexueCalendarStore 门面与调试 case 全部改接新入口，移除分步生产写入。DDL 列表监听账号和提交变更：清旧详情、过滤导入项、拒绝迟到读取、合并通知不漏读最新快照；读/同步失败保留有效列表并提供重试，完成保存失败回读已存状态，编辑/删除失败保留弹窗。新日志模块已经加入 Logger 两个集合；客户端不输出 sesskey、URL token 或 ICS/HTML 预览。
- **最终完整门禁 passed**：`scripts/Test-Parity.ps1 -Device 127.0.0.1:5557`，证据 `entry/build/parity/20261205-212013-144/`。本地 **489 项**、设备 **286 项**、Web 脚本 **14 项**全过；debug/release/ohosTest 签名构建、安装、release 冷启动（PID 12229）及存活、系统分享两次打开/取消、崩溃检查全过。release 日志无本次 DebugRunner START/SUMMARY、JSERROR、Uncaught、Fatal；崩溃检查 No crash logs found。
- 新增 `DdlData.test.ets` **25 项**，涵盖迁移/清理失败、完整提交与读写失败、未知归属、订阅版本、并发编辑/删除/完成、队列失败释放、退出/换账号/取消、坏 ICS/日期/时间、UID 去重/特殊 UID 与损坏记录保护。LoginCoordinator 增加可重复获取提交锁的日历回归 1 项；设备新增真实文件原子替换/临时文件重开/跨账号过滤/退出保留自定义完成状态 1 项。DdlSync 原 7 项保持数量，4 项身份语义更新为拒绝未知身份和不匹配 SSO。
- 首批 `20261205-211259-832` 因新增 fixture 匿名对象类型触发 ArkTS 编译失败，已改用命名接口；`20261205-211603-929` 的 487/284 项为中间完整 passed。最后新增损坏/特殊 UID 两项以及源账号和列表通知调整后，最终以 489/286 证据为准；所有过程报告保留。
- **验收边界**：未使用真实账号/短信/校园网络；真实乐学导出、真实换账号/退出、迁移提示和写失败按钮交互尚未现场验收。内存队列不保证跨进程互斥，不能撤回已发出的 HTTP；文件 fixture 不证明断电目录元数据持久性，不提供损坏快照自动修复或后台清理重试任务。第五批真实卡片/跨进程/系统日历联动边界继续保留。
- **下一项：空教室审计。** 使用学校当前校历而不是课表历史选择学期；同日期/会话共享校历与同楼请求合并、失败停止自动刷新/手动重试、取消静默、发布/缓存前核对账号和会话版本，保留现有节次/短课间算法后补差异回归。教学中心跨仓库 Cookie jar 复用和真实协议验收仍不得整体标完成。
- 所有原有及本批未提交/未跟踪文件保留，HEAD=fb540aa，CURRENT_DEBUG_TARGET=NONE。未创建 commit、修改签名/正式发布配置、读取真实凭据、卸载或清已有账号；5555 原实例保留，本批仍用 5557 游客实例。最终业务代码之后仅修改文档，门禁进程已结束。

## 20:58 历史接续基线：第五批完整门禁 passed

- 已找回中断会话 `01a245f5-af1f-7941-baf8-9ec3c72e6355` 的原始记录，第四批最终门禁也已通过，见紧接下方补记；没有重做同步事务/一次恢复预算。
- 本次完成第五批课表读取归属和退出/独立卡片入口保护。ScheduleLocalStore 默认无 owner 不返回学校课程/考试/校历，生产首页、设置、系统日历导出、前台和卡片扩展读取均传入实际校园账号。无归属旧分文件/快照隔离保留，不能凭当前账号认领；重新同步替换正式快照。自定义日程继续可用。
- 退出开始失效旧工作/清学校布局详情并暂停校园账号读取，等待在途认证提交后先删除持久身份，再尽力清两套安全凭据、各域 Cookie 和课表快照；各清理失败记录 Logger 并继续。空正式快照阻止旧分文件回退，自定义日程保留；没有账号/其他账号无法展示清理失败残留，再次退出可重试。
- 独立前台/卡片发布进入认证提交锁并逐张检查账号/修订，课表同步内复用已有锁与校验；同步卡片预览先空状态、异步核对账号后更新，退出后更新为空状态。系统日历导出使用匹配归属的快照，并在异步查询之后/写入之前检查账号、页面与退出修订，取消直接停止。
- **最终完整门禁 passed**：`scripts/Test-Parity.ps1 -Device 127.0.0.1:5557`，证据 `entry/build/parity/20261205-205437-466/`。本地 **463**、设备 **259**、Web 脚本 **14** 项全过；debug/release/ohosTest 构建安装、release 冷启动（PID 21532）、分享两次打开/取消、崩溃检查全通过。本次 release 日志无 DebugRunner START/SUMMARY、JSERROR、Uncaught、Fatal，崩溃日志为 No crash logs found。真实文件测试覆盖错误/无账号过滤、退出空快照、重开、自定义保留和卡片 payload；系统日历取消替身也已进设备套件。
- 首轮 `20261205-204905-296` 因本次新增 import 被误放文件末尾编译失败，已修复；`20261205-205041-026` 为中间 462/252 项 passed，不替代包含最后导出取消/清理调整的最终证据。所有旧报告保留。
- **验收边界**：真实卡片添加/退出显示、跨进程 FormExtension 与主应用竞争、真实系统日历授权/写入/接收端仍未交互验收。内存提交锁没有跨进程互斥保证，已发出的系统调用不能撤回；fixture 和 payload 文件读取不代表这些真实交互已通过。没有真实账号/短信/校园网络验证。
- 下一批继续主 Todo Task 14 的 **乐学 ICS/事件/导入 DDL 按校园账号隔离、共享 DDL 提交队列、并发编辑/完成状态保留、旧归属迁移与退出清理**，然后审计空教室当前校历/请求合并/失败停止刷新。学校预热跨仓库复用与真实协议边界仍保留，不把 Task 14 整体勾选。损坏课表快照修复和后台删除重试任务尚未实现；当前失败后再次执行退出可重试。
- 所有原有及新增未提交改动/未跟踪文件保留，HEAD=fb540aa，CURRENT_DEBUG_TARGET=NONE。没有创建 commit、改签名/发布配置、读取真实凭据、卸载或清已有模拟器账号；5555 保留，验证仍使用 5557 游客实例。本轮最终业务代码之后仅修改文档，门禁工具进程已完成。

## 中断补记：第四批最终门禁已完成

恢复会话 `01a245f5-af1f-7941-baf8-9ec3c72e6355` 的原始记录后确认：原工具进程在会话中断后于 19:49 完成，exitCode=0。证据为 `entry/build/parity/20261205-194611-321/result.json`，status=passed；本地 **455 项**、5557 设备 **245 项**、Web 脚本 **14 项**通过，debug/release/ohosTest 构建、release 冷启动（PID 27409）、分享两次打开/取消、崩溃检查均通过。此前没有回写这份完成结果，不需要重复开发第四批同步入口和快照。

第四批边界仍按主 Todo 记录：当时仅保护同步提交与同步触发的卡片发布，所有缓存读取者、卡片独立刷新和退出清理尚未完成。当前接着做第五批课表读取归属和退出/卡片边界；DDL、空教室和真实校园网络仍待后续。

## 19:24 历史门禁基线：完整 passed

下方 failed 描述只对对应历史报告有效。

- 用户授权归档后清理历史记录并复跑。应用原始故障和同期两份 render_service 日志已完整归档至 entry/build/diagnostics/20261205-191517-historical-freeze/，含 SHA-256；应用校验值 5800db362b02abef9606d0e2fa79d812b71c65c92771c38c5d5b6929e671c156 与设备一致。
- 删除被 Permission denied 拒绝，smode 被 undebuggable 镜像拒绝。没有删除任何旧故障，旧 Huawei_Phone 127.0.0.1:5555 和已有账号完整保留。
- 创建同版独立实例 BIT101_Parity_API19，实际目标 **127.0.0.1:5557**。device view 核实名称/API 19，初始故障目录为空。CLI emulator list 同型号双实例会误映射 5555，以实际 device view 核实。
- **完整门禁 passed**：scripts/Test-Parity.ps1 -Device 127.0.0.1:5557，证据 entry/build/parity/20261205-192048-775/。本地 433、设备 222、Web 脚本 14 项全过，debug/release/ohosTest 构建安装、release 冷启动、分享两次打开/取消和崩溃检查全部通过。release PID 4611 存活，日志无本次 DebugRunner START/JSERROR/Uncaught/Fatal，release-crash.log 为 No crash logs found。
- 未修改业务代码、签名或门禁规则，无新提交。历史 failed 报告保持原样。新环境通过只消除历史记录对本轮门禁的阻塞，未证明 10-18 根因已修复；新实例游客态，旧账号态证据保留。
- 后续门禁默认使用新实例 5557。无需用户进一步操作。开发仍接 Task 14 同步事务、部分成功、账号缓存隔离和 DDL 队列。所有未提交改动/未跟踪文件保留，CURRENT_DEBUG_TARGET=NONE，发布配置最后。无运行中工具进程。

## 17:47 接续快照更新

当前以本段与主 Todo Task 14 第三批为准，下方是历史快照。

- 新增 TeachingCenterRecovery.ts / TeachingCenterRecoveryPlatform.ts：四类教务仓库实际入口共用恢复；明确 session_expired 原路线恢复，文档确认 RCP 1007900006/0007/0028 连接故障换一次路线，两类共用一次业务重试。并发同账号/登出修订/学校版本/目标路线共享认证，旧 401 可复用刚完成结果；不同会话不合并。预算耗尽错误防止外层健康包装追加重登/第三次调用。
- 生产恢复读取同账号 HUKS 学校凭据，SchoolAuthService.loginTeachingCenter 只认证学校/教务并预热，不连接社区/乐学或拉日历；非交互 SMS handler。保存前后核对身份，认证队列内只保存已验证 SchoolCookieStore，保留原学校身份、凭据与其它业务域。退出/手动登录 drain 已包含教务恢复。
- WebVPN 增加 set-fingerprint（正常 3xx 不当过期），教务回调 referer 错误必须独立打开目标并校验；其它目标不使用该例外。可信 TGC/CASTGC 用于 session-only ST，ActiveSchoolClient 每次请求前后核对修订。课程/校历已有 domain Cookie 时不再用旧 TokenStore header 覆盖票据。
- 最新证据 entry/build/parity/20261205-174353-295/：本地 433、模拟器 222、Web 脚本 14 项全部通过，新增恢复 fixture 17 项；debug/release/ohosTest 构建成功。release 进程 12562 存活，日志无本次 DebugRunner START/JSERROR/Uncaught/Fatal，分享两次打开/取消通过。完整 result.json 仍 failed，仅既存 2026-10-18 LIFECYCLE_TIMEOUT；未删记录/豁免。真实校园网络/指纹/认证/路线仍未现场验收。
- 下一批继续 Task 14 首页/设置共用课表考试同步入口，网络暂存与部分成功、持久化失败传播及一致快照，然后学校账号缓存隔离/DDL 提交队列/迁移和卡片账号校验。检查同步上层不要放大仓库的一次恢复预算。预热大项仍有按实际 Cookie jar 跨仓库复用/真实协议验收边界，不把所有 Task 14 标完成。
- 所有未提交改动/未跟踪文件保留，HEAD=fb540aa，CURRENT_DEBUG_TARGET=NONE；未读真实凭据、未真实登录/短信、未卸载清账号、未创建 commit 或改发布配置。无运行中工具进程或待批准操作。最终业务代码后仅改文档。

## 17:20 接续快照更新

当前以本段与主 Todo Task 14 第二批为准，下方是历史快照。

- 新增 services/school/TeachingCenterScope.ts，四类教务仓库按校园账号、登出/学校版本、Cookie 内容与路线复用预热，操作在同仓库/同 jar 串行；失败清标记和 jar。每次从存储恢复输入 Cookie，复用成功业务 Cookie；过期时间漂移不造成重复预热，真实过期失效。排队/迟到业务结果校验修订与账号；取消不走健康检查后重试。
- 校历 ensureTeachingCenterSession 仅在需预热时执行，inner 用 loginInnerTargetWithSession，不以空密码回退 TGT；修复 Cookie 仅用于该实例 jar，删除校历查询写 SchoolCookieStore 的迟到路径。无法解析 service 时由实际预热验证当前业务会话；其他失败上抛。SchoolAuthService 支持 assertActive 和注入客户端。
- TeachingCenterWarmup 对预热首页 referer 错误最多独立打开同首页一次；重复错误直接失败。没有实现 WebVPN set-fingerprint/302 例外、回调来源修复、跨仓库共享认证或统一业务恢复/路线预算；原大 Todo 仍未勾选，不将单仓库缓存宣称跨仓库共享。
- 最新证据 entry/build/parity/20261205-171649-436/：本地 416、模拟器 205、Web 脚本 14 项全部通过，新增 TeachingCenterScope fixture 16 项；debug/release/ohosTest 构建成功。release 进程 20304 存活，本次日志无 DebugRunner START/JSERROR/Uncaught/Fatal，分享两次打开/取消通过。完整 result.json 仍 failed，仅既存 2026-10-18 LIFECYCLE_TIMEOUT；未清记录/豁免。
- 下一批继续 Task 14 跨仓库学校恢复共享、fingerprint 正常 302/回调来源恢复、认证和路线共用一次重试预算，再处理同步事务、账号缓存隔离和卡片校验。现有操作入口 doOperationRequiresLogin 仍不是完整响应驱动恢复。不要重复实现本批 scope/来源首页重开。
- 所有未提交改动/未跟踪文件保留，HEAD=fb540aa；CURRENT_DEBUG_TARGET=NONE，模拟器账号保留；未读真实凭据、未触发真实密码/SMS、未创建 commit 或改发布配置。无运行中工具或待批准操作；最终业务代码后仅改文档。

## 17:04 接续快照更新

当前以本段和主 Todo Task 14 首批为准，下方是历史快照。

- Task 14 首批已实现 TeachingCenterResponse / TeachingCenterWarmup，课程/考试/校历/空教室统一分类。401/模糊 403、登录 URL/重定向/HTML 和明确会话过期与权限、referer、5xx、业务及格式错误分开；非会话错误在操作包装直接返回，不重登/重试。设置页展示分类原因。缺失结果列表不当成功空结果，坏响应不进入课程/考试缓存写入。
- 四类仓库复用 wdkbby 首页/配置/i18n 检查，考试/空教室补各自应用首页；预热错误立即停止，资源不强制解析业务 JSON。尚无按 Cookie/账号/路线缓存预热、指纹 302/referer 修复或完整共享恢复。CourseTermRepository 的既有 ensureTeachingCenterSession 仍每次尝试恢复且可能写 SchoolCookieStore，下一批需纳入身份/修订边界，不应视为已完成。
- 最新证据 entry/build/parity/20261205-170043-293/：本地 400、模拟器 189、Web 脚本 14 项全部通过；新增 TeachingCenter fixture 16 项。debug/release/ohosTest 构建成功，release 进程 5275 存活，本次日志无 DebugRunner START/JSERROR/Uncaught/Fatal，分享两次打开/取消通过。完整 result.json 仍 failed，仅既存 2026-10-18 LIFECYCLE_TIMEOUT；未清历史记录/豁免。
- 下一批继续 Task 14：学校预热按 Cookie/账号/路线共享和失效、来源修复/指纹 302、学校恢复共享与每次业务的一次路线/认证重试预算；之后统一课表/考试提交、持久化失败传播、DDL/缓存按校园账号隔离及卡片校验。主 Todo 为唯一任务清单，不把本批 classifier fixture 当真实校园业务验收。
- 未读真实调试凭据、未用真实密码/SMS、未卸载/清账号，CURRENT_DEBUG_TARGET=NONE。所有改动与未跟踪文件保留，HEAD=fb540aa，未创建 commit，正式发布配置未改。无运行中工具进程或待批准操作；最终代码后仅改文档。

## 12:34 接续快照更新

当前以本段和主 Todo Task 3 为准；下方 12:03/11:06 是历史快照。

- Task 3 的 1.4.6 Web 增量已实现：社区身份一致快照、原生未变保留网页独立 token/已拒绝 token、同账号续期提示/显式刷新/整页应用、账号变化和 token 清除同步、准确同源/迟到修订保护。新增 services/auth/CommunitySessionEvents.ts、scripts/Test-WebSession.cjs，修改 WebSessionModel/WebPage/WebNavigationModel、TokenStore、相关测试及 Test-Parity。
- WebPage 换账号清浏览快照和 controller history，失败撤销 Web。退出等到已发注入结束再清 WebStorage，离开的页面在脚本结束前保留登出监听。多个文档共享 localStorage 仍各自判断当前内存会话是否要刷新。
- 最终证据 entry/build/parity/20261205-123108-907/：本地 384、设备 173、实际生成 Web 脚本行为测试 14 项全部通过；debug/release/ohosTest 构建通过，release 进程 2455 存活，无本次 DebugRunner START/JSERROR/Uncaught/Fatal 命中，系统分享两次打开/取消通过。完整门禁仍 failed，仅命中既存 2026-10-18 LIFECYCLE_TIMEOUT；未删历史记录/豁免。
- 本批没有真实 WebView 登录/续期按钮交互证据，不能把 fixture 或 Node VM 当真实网页验收；文件选择/外链/真实 Web 账号状态仍待后续设备验证。UI 时序失败批次 20261205-122826-550 保留，已修正等待路径专属控件后再断言旧开关消失，最终 173 项通过。
- 下一批从 Task 14 学校业务响应分类/恢复、同步一致性和账号缓存隔离接续；不要重复实现 Task 3/6。主 Todo 为唯一清单。
- 所有原有及新增未提交改动均保留，HEAD=fb540aa，CURRENT_DEBUG_TARGET=NONE，覆盖安装保留账号；未读取真实调试凭据，未执行真实密码/短信、未创建 commit。无待批准操作或运行中工具进程；最新业务代码已经最终批次验证，之后只改文档。

## 12:03 接续快照更新

本文件下方保留 11:06 交接历史；当前以本段与主 Todo Task 6 第三批为准。

- 已完成原下一步 1–3：RCP 社区 401 恢复、HttpClient/RCP 请求时账号/修订/rejected-token 校验，以及健康检查晚到清新会话的保护。新增 `entry/src/test/CommunityRequest.test.ets`，并更新 AuthRetryHook、bit101Session、rcpSession、HttpClient、AutomaticLogin、CommunityRecovery、AuthenticationSession、LoginCoordinator、LoginHealthService、TokenStore 与两套学校 CookieStore。
- 恢复只重试一次，同账号 token 已更新直接复用，退出/换账号/恢复中登出不重发；恢复前后验证请求快照。健康检查等待提交完成后取快照、按域写入版本比较清理，不在网络等待中占提交锁。不同账号、路径、密码或回调的并发登录不合并。
- 最新证据 `entry/build/parity/20261205-115943-944/`：本地 379 项、模拟器 168 项零失败/错误/跳过，debug/release/ohosTest 构建成功；release 进程 7703 存活，本次日志无 DebugCase START/JSERROR/Uncaught/Fatal 命中，系统分享两次打开/取消通过。完整 result.json 仍 failed，仅崩溃检查命中既存 2026-10-18 LIFECYCLE_TIMEOUT；未清日志/豁免。
- 全部改动仍未提交，保留原工作区所有改动及新文件；CURRENT_DEBUG_TARGET=NONE。未读取真实调试凭据或执行真实密码/短信，已有模拟器账号保留。正式发布配置未变。
- 下一批从 **Task 3 Web 独立 token 保留及同账号续期提示** 继续，再推进 Task 14 学校响应/同步一致性/账号缓存隔离。已读取 Android `origin/main:features/web/src/main/assets/bit101-session.js`；鸿蒙当前 WebSessionModel 每次仍覆盖/删除 token，WebPage 只有登出通知，尚未实现该增量。不要重复实现 Task 6 第三批；全业务后台提交版本仍由 Task 14 收口。
- 本次没有待批准操作或未结束工具进程；文档更新后未再改业务代码。

## 交接目标与用户约束

继续完成 HarmonyOS 对 Android 1.4.6 的功能对齐。用户反复明确：**功能对齐优先，正式发布相关需求放到最后**。当前从认证可靠性继续推进；下一批优先补 RCP 社区请求的恢复与账号校验，再处理 Web 会话同步及学校业务同步/缓存隔离。

- 唯一主 Todo：`docs/plans/2026-08-27-android-parity-todolist.md`。本文件是交接快照，不另建平行任务清单。
- 正式包名、版本、签名配置、发布请求头/迁移配置和正式更新通道最后处理；debug/release 构建仍是每批代码验证的一部分。
- 模拟器优先，真实账号、短信、校园网络和真实系统接收端集中真机后置。实现与设备验收分开记录，不能把未验收写成未开发，也不能将 fixture 当真实业务验收。
- 用户已授权继续实现、测试、构建和模拟器验证，无需对已授权的普通工作重复询问。未经请求不创建提交、发布或发送外部消息。
- 不主动派生子代理；当前会话用户明确禁止未获授权的多代理委派。

## 工作区与上游基线

- 工作目录：`D:/BIT101/BIT101HarmonyOS`，PowerShell。
- 主仓库 HEAD：`fb540aa3d7addc25241629ee02eddd53312c7669`，`feat(schedule): sync school courses and widgets`。
- **本次会话全部生产代码、测试、脚本和 Todo 改动尚未提交，含新建未跟踪文件。** 不 reset/clean/stash/checkout 覆盖；先看 `git status --short` 和 diff，在现有工作区接续。
- Android 是独立嵌套仓库 `BIT101-Android/`，上游 `https://github.com/BIT101-dev/BIT101-Android.git`。
- 本地 Android 工作分支 HEAD 仍为 `6d79f18`（1.4.0）；已 fetch 的 `origin/main` 为 `909ef7169c5ee1cf486011d4b602ab39ee86cae9`（1.4.6，versionCode=12，2026-10-27），相差 5 个提交。**未快进参考源码**，读 1.4.6 用 `git -C BIT101-Android show origin/main:<path>`。
- 新提交：`b7c7f39`、`de594ca`、`8444ff4`、`63cb261`、`909ef71`。其产品差异已归入主 Todo Task 3/4/6/14 等。上游源码标签不代表鸿蒙发布通道；本次查询该仓库 GitHub latest Release 仍为 v1.1.0。

## 首先读取

1. 根目录 `AGENTS.md`（学校与社区两个业务域、日志、凭据和测试规则）。
2. `.codex/skills/deveco-cli/SKILL.md`：HarmonyOS build/run/device/emulator/log/docs 必须优先使用 devecocli。
3. 主 Todo 的第 3 节优先级、Task 4、Task 6、Task 14，以及第 6 节状态总览。长篇 Progress 是历史记录，按日期及后续进展阅读，不以早期失败覆盖后续成功。
4. 认证协议改动另读 `docs/2026-03-25-school-login-analysis.md` 与 `docs/plans/2026-03-25-school-login-migration.md`，这是历史协议分析，结合当前代码核对。
5. 设备验证可读 `C:/Users/21440/.codex/skills/harmonyos-integration-debug-devecocli/SKILL.md`；本会话已使用它和 deveco-cli。

本机 DevEco 实际路径为 `D:/Huawei/DevEco Studio`；旧文档中的 `D:/Software/Huawei/...` 当前不适用。

## 当前实现状态

### 登录分域与校园部分成功

- `LoginCoordinator.ts` 默认校园登录，提供 `school` / `community_identity` / `community_password` 三条路径。
- 校园先验证并提交学校身份、Cookie、模式，再尝试连接社区。社区失败保留校园身份；仅社区登录不启动学校认证或覆盖学校凭据。
- 用户看到校园成功后可立即“进入校园”，取消该次未完成工作；迟到社区结果不能提交。跨账号登录目前要求先退出，不支持直接无缝切号。
- `AuthenticationSession.ts` 提供内存修订号和串行提交，保护登录/健康清理/退出。`LoginHealthService.clearLoginState()` 先使旧工作失效、等待刷新，再串行清理；不要随意重排等待以免循环等待或迟到写入。
- `SchoolIdentityPolicy.ts` 在认证响应后要求可信 CAS `TGC`/`CASTGC`（域与过期检查），或者绑定预期 WebVPN callback 的 ST。单纯 HTTP 200、JSESSIONID、未完成短信或未知响应不能认定成功。
- `BitSsoSession` 新增身份验证与 `connectLexue()` 两阶段；`SchoolAuthService` 记录身份已验证，允许随后门户落地失败作为业务连接问题处理。
- 身份成功时持久化 `school_identity_verified`。这是“上次已验证的账号身份”，不是所有学校业务会话当前可用的保证。旧已登录账号按 username+mode 兼容。
- Lexue/教务预热及日历同步失败以 `warnings` 和独立状态返回，不回滚已验证身份。账号页显示校园身份、社区、乐学和教务四项。
- 教学中心完整 wdkbby 预检、错误分类、路线恢复仍需 Task 14；当前成功与失败保护不等于完整真实校园网络验证。

### 社区会话恢复与凭据

- `CommunitySessionPolicy.ts`：JWT `exp` 仅安排时序，服务端仍负责身份验证；可用 token 复用，已知到期不足 60 秒且有学校密码走统一认证，未知/缺 token 或未到期却被 401 拒绝走普通登录。普通失败不自动切服务端 WebVPN。
- `CommunityRecovery.ts`：并发共享一次恢复；发请求前保存冷却预约，普通失败 30 分钟/2 小时/24 小时，统一认证失败 1/2/4/8 天，遵守更长 Retry-After；恢复对象重建也保留冷却和 renewalPending。
- 统一认证成功后至少 24 小时再自动续期。明确凭据/交互错误暂停；网络/500/限流不删除学校凭据。
- 普通恢复优先同账号已验证社区摘要，其次取用户选择保存的学校密码计算摘要；普通登录成功后才提升为已验证社区摘要，统一认证不能证明两套密码相同。
- `AuthRepository.loginBit101DigestStaged()` 直接发送摘要，不能再 MD5；普通密码响应严格要求非空字符串 fake_cookie。
- `CommunityCredentialPolicy.ts` 仅在普通密码登录已提交成功后按用户选择保存/清理摘要。登录页有独立默认关闭开关，统一认证路径不触发该保存回调。
- HUKS 文件：学校密码 `cacheDir/secure-credentials-v1.json`；社区摘要 `cacheDir/secure-community-digest-v1.json`。使用现有 AES-GCM、随机 nonce、缓存排除备份、临时文件替换；退出清两套存储。缓存淘汰后需重新登录。
- `TokenStore.clearBit101Session()` 清 token/user/fake-cookie，**保留社区账号与重试状态**，以免仅社区用户失效后无法续期。真正退出 `clear()` 才删除账号/冷却/两套凭据。
- HttpClient 的 HTTPS BIT101、带 fake-cookie 的明确 401 已接恢复，成功后只重试一次；ApiError/AuthFlowError 传递 status 和 Retry-After。

### 前台自动检查

- `CommunityAutoRefresh.ts` 与 `AutomaticLogin.ts` 接 EntryAbility 前台/后台/销毁，每 30 秒检查，前台进入也检查一次。
- 使用 NetworkKit 默认网络且要求 `NET_CAPABILITY_VALIDATED`；已有 GET_NETWORK_INFO 权限。错误/离线跳过认证。
- 可用 token 只读本地状态，不解密凭据、不访问登录接口，不轮询 `/user/check`；账号页主动健康检查仍有 `/user/check`，二者不要混淆。
- 进入后台或手动登录时停定时器；生命周期修订和 `isActive` 阻止过期网络检测、后续 verify/register 和提交。已经发出的单次 HTTP 不能撤回，预约冷却保留。
- 手动登录先暂停定时检查，再 drain 已有刷新，结束后恢复，避免与自动续期竞争。

## 文件导航与未提交改动

以下均属于本会话工作，不是可清理的无关文件；完整列表以 `git status --short` 为准。

| 分组 | 关键文件 |
| --- | --- |
| 新建认证模块 | `services/auth/AuthenticationSession.ts`、`CommunitySessionPolicy.ts`、`CommunityRecovery.ts`、`CommunityAutoRefresh.ts`、`CommunityCredentialPolicy.ts` |
| 新建学校模块 | `services/school/SchoolIdentityPolicy.ts` |
| 登录与恢复 | `services/auth/LoginCoordinator.ts`、`AutomaticLogin.ts`、`LoginRefreshCoordinator.ts`、`LoginHealthService.ts`、`AuthFailure.ts`、`authRepository.ts`、`bit101LoginFlow.ts`、`AccountDisplayModel.ts` |
| 存储/协议 | `services/storage/tokenStore.ts`、`CredentialStorePlatform.ts`、`services/lexue/BitSsoSession.ts`、`services/school/SchoolAuthService.ts`、`core/network/httpClient.ts` |
| 页面/生命周期 | `pages/LoginPage.ets`、`MePage.ets`、`pages/settings/AccountPage.ets`、`entryability/EntryAbility.ets` |
| 测试/调试 | `entry/src/test/{Credential,LoginCoordinator,LoginHealth,SchoolSmsProtocol,Bit101LoginFlow}.test.ets`、`entry/src/ohosTest/ets/test/{Ability,List}.test.ets`、`debug/LoginCoordinatorCase.ts` |
| 门禁/文档 | `scripts/Test-Parity.ps1`、`scripts/Test-ParityShare.ps1`、主 Todo、本交接文件 |

表中未以 `entry/src/` 开头的应用路径相对 `entry/src/main/ets/`。

UI 测试已兼容登录账号和游客两种页面，不注销已有账号。`MePage` 设置图标新增 `id('me-settings')`，已登录用户新增“登录管理”；分享脚本兼容设置图标。设备测试预算从 60 秒改为 180 秒，脚本仍严格检查本次报告非空、零失败/错误/跳过。

## 最新验证证据

最新目录：`entry/build/parity/20261205-110633-135/`。

| 阶段 | 已确认结果 |
| --- | --- |
| 本地 Hypium | 356 项，Failure=0、Error=0、Ignore=0 |
| Huawei_Phone 模拟器 | 145 项，同样零失败/错误/跳过 |
| debug / release / ohosTest | 编译、打包、检查、签名构建通过 |
| 安装/冷启动 | 覆盖安装，保留已有账号；release 进程 24171 在检查时存活 |
| 本次启动日志 | 未命中 DebugRunner START 或 JSERROR/Uncaught/Fatal |
| 系统分享 | 两次打开并取消通过；未发送给真实接收端 |
| 完整门禁结果 | **failed**，见下方历史崩溃限制 |

核心日志：`local-test-result.txt`、`device-tests.log`、`debug-build.log`、`release-build.log`、`device-test-build.log`、`release-run.log`、`release-process.log`、`release-log.log`、`release-share.log`、`release-crash.log`、`result.json`。这些是本机生成物，可能被忽略或清构建后消失，不保证跟随 Git 传递。

**完整门禁失败的准确原因：** `devecocli log --crash` 返回模拟器已有 `sysfreeze-com.example.bit101harmonyos-20020050-20261018132600`，故障时间 2026-10-18 13:26，Reason=LIFECYCLE_TIMEOUT。脚本即使命令 exitCode=0，也会因日志非“No crash logs found”而失败。没有删除历史记录、放宽判定或伪造 passed；不要把它说成本轮新崩溃，也不要称全流程通过。

本批没有使用真实密码执行认证/短信，没有现场写入真实用户摘要文件。HUKS 设备往返复用已有证据；新增摘要流程有存储替身、契约与设备 fixture，真实跨进程加密文件恢复仍应补验。

早期失败/通过报告保留用于追溯，不能冒用为最终结果。最新代码后仅增加文档，没有再改业务代码。交接时没有待批准操作或需要继续轮询的工具进程。

## 下一步建议

1. **先补 RCP 社区恢复与账号边界（Task 6）。** `core/network/bit101Session.ts` 目前仅自动注入 fake-cookie，没有 401 恢复；不要把已接入 HttpClient 的能力推定为全部网络入口已覆盖。阅读 `rcpSession.ts` 的 fetch/get/post 调用链和实际调用者后，在具体 BIT101 边界复用 CommunityRecovery/AuthRetryHook，避免把学校流量接进社区恢复或造成递归重试。
2. 在改动前核对 `AuthRetryHook.refreshCookie()` 没有携带请求时账号、修订或 rejected token。请求发出后发生退出/新登录/切号时，旧 401 不应拿新账号 token 重发旧请求。用已拒绝 token、账号快照/修订和最新 token 比较设计保护；同一账号已更新 token 可直接复用，最多重试一次。补 HttpClient 与 RCP 的相关回归，不只测试刷新器。
3. 检查认证提交与健康检查并发：目前 AuthenticationSession 在退出时递增修订，成功重认证未对所有健康检查快照建立细粒度版本保护；确保旧检查不会清掉后来提交的新 token。检查同 coordinator 的 single-flight 不会把不同登录请求错误合并。先补可重复故障测试，再改最小范围。
4. **Task 3 的 1.4.6 Web 增量仍待做。** 安全注入、登出清理已存在；仍需保留网页独立登录/注册/找回密码获得的 token，同账号续期用刷新提示，退出/切号立即同步。
5. **Task 14 未整体实现。** 教学中心响应分类、预热与单次路线/会话恢复，课表/考试部分成功和一致提交，DDL 并发与按校园账号隔离，退出/切号缓存清理及卡片发布账号校验。保留现有页面、算法、number 学分与 wdkbby 预热，不整体重写。
6. 之后处理剩余主题和功能设备验收；正式发布准备最后。

主 Todo 上方有些 1.4.6 大粒度验收项尚未勾选，但下面的分批完成项已经勾选并有证据；不要照未勾选大项重复开发。本文件也不授权跳过尚未完成的真实设备验收。

## 验证命令与注意事项

```powershell
git status --short
git diff --check
devecocli device list
./scripts/Test-Parity.ps1
./scripts/Test-Parity.ps1 -Build
./scripts/Test-Parity.ps1 -Device 127.0.0.1:5555
```

- 最近目标是 Huawei_Phone，`127.0.0.1:5555`，HarmonyOS 5.1.1 API 19；重新查询，不假设下次仍在线。正常使用 `devecocli run --module entry --device <serial> --skip-build` 覆盖安装，不加 `--uninstall`。
- CLI 没有本地 unit-test、test-HAP install / aa test 和 UI 自动化能力，现有脚本对此使用 hvigor/hdc 回退。build/run/device/emulator/log/docs 仍以 devecocli 为主。
- 脚本会生成独立证据目录和 latest.json，验证报告新鲜度。180 秒是设备套件预算，工具调用用 session 返回并继续发布进度，避免同步阻塞等很久。
- App 日志用已注册 Logger；新可见日志模块必须同时加 TARGET_MODULES/ALL_MODULES。不输出凭据、Cookie、token 或真实账号数据。
- `CURRENT_DEBUG_TARGET` 必须保持 NONE。调试凭据仅走 debug 运行时文件；不要读取/复制 `.local-debug` 中真实秘密到文档或源码。旧 AGENTS 中 local.secret.ts 位置按 Task 6 的已完成隔离处理，不能移回源码树。
- ArkTS 对对象展开、结构类型、Error 子类赋值等比 TS 严格。已有 fixture 使用命名接口、序列化复制和必要类型转换；以实际编译器为准。

## 可直接复制的下一会话提示词

```text
继续 D:\BIT101\BIT101HarmonyOS 的 HarmonyOS 对 Android 1.4.6 功能对齐。先读 AGENTS.md、.codex/skills/deveco-cli/SKILL.md、docs/plans/2026-12-05-android-parity-handoff.md 和主 Todo docs/plans/2026-08-27-android-parity-todolist.md，再看 git status/diff。

原则：功能对齐优先，正式包名/版本/签名/发布配置/正式更新通道最后处理；模拟器优先，真实账号与短信/校园网络真机后置。不要主动派子代理，不要清理未提交改动或重复询问已授权工作。

当前 HEAD=fb540aa，所有本会话改动仍未提交，含新建未跟踪文件；必须接续保留。Android 本地 HEAD=6d79f18，远端 origin/main=909ef71（1.4.6），未快进；用 git -C BIT101-Android show origin/main:<path> 读新版。

已完成独立三路径登录、校园身份/乐学/教务分离、账号页分域展示、社区 401 续期与持久退避、HUKS 独立社区摘要、前台联网每 30 秒检查及后台/手动登录中断保护。最新证据 entry/build/parity/20261205-110633-135/：本地356项、设备145项、debug/release/ohosTest构建通过；完整 result.json 仍 failed，仅因模拟器既存2026-10-18 LIFECYCLE_TIMEOUT。保留此限制，不删历史日志、不冒称全门禁通过。

下一步优先补 Task 6 的 RCP bit101Session 401恢复及请求时账号/修订/rejected-token校验，同时补 HttpClient 旧401不跨账号重试的回归；不要重写已完成摘要/定时器。随后推进 Task 3 Web 独立token/续期提示和 Task 14 学校同步一致性/账号缓存隔离。以主 Todo 为唯一任务清单，逐批实现、验证、回写证据。使用 devecocli 为主入口，现有 Test-Parity.ps1 运行相关门禁，覆盖安装保留模拟器已有账号。
```
