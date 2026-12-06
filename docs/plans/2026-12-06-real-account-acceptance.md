# 2026-12-06 真实账号验收

用户恢复真实账号验收授权，并更正学号后，在 Mate 70 Pro / HarmonyOS 6.0 API 20 模拟器（127.0.0.1:5559）使用指定账号。此前学号输入错误的拒绝结果不代表正确账号失败。5555、5557 的既有会话保留；发现 owner 不匹配后，新增用例改为预检即停止。凭据仅在忽略的 .local-debug 和 debug 设备文件中，文档与源码不记录密码、验证码、Cookie 或 proof。

## 已执行

- `ACCOUNT_ACCEPTANCE` 23:33:52：`total=1 passed=1 failed=0 duration=11835ms`。社区密码、校园独立和社区统一认证均通过。校园为 inner，Lexue 日历事件 0 条，教务预热成功。最终社区、校园、教务、乐学健康均 valid。
- 社区统一认证首次遇到后端 HTTP 409：返回 opaque challenge 和 masked_phone。补齐 `/user/webvpn_verify_sms` 接续至现有原生短信协调器；旧验证码提交失败后，用户新验证码在原生弹窗提交成功。23:23:13 的 STEP PASS community_identity 为直接证据。
- `ACCOUNT_READBACK` 23:24:17：`passed=1 failed=0 duration=1985ms`，验证三项资料原值写回与重新读取、消息/未读/关注、真实帖子及评论过滤和分页。昵称/签名另在真实“我”和账号页与正式服务端比较通过；未更换头像图片。
- 点赞首批 24 / 次批 23、评论 7、关注 2，系统为空；总未读与分类未读为 0。读取消息可能使已有未读被服务端标为已读。本次未伪造系统消息。
- 最新帖子 10 条，屏蔽样本作者后 9 条，评论首批 1 / 后续 0，作者屏蔽通过。早期热门样本曾有 17 条评论，后续热门接口返回合法空数组，最终用最新列表取样。

## 本次修复

- CAS 401 登录页自带 captcha 字段导致密码错误误报需要验证码：显式账号密码拒绝优先分类。
- 社区登录用 HTTP 500 返回 `用户名或密码错误Orz`：精确识别该响应并停止自动密码续期，其他 5xx 仍保留暂时故障语义。
- 社区统一认证 409 短信挑战接续至现有弹窗；取消、无交互模式、认证已结束不得发送短信提交；挑战缺失拒绝，手机号只使用掩码。明确错误验证码/过期响应映射为短信错误。
- 注册登录请求按正式后端契约发送 `login_mode: true`，避免登录路径误改社区密码；学校 cookie 优先取 proof 返回的 `webvpn_cookie`。
- 新增可复用 `ACCOUNT_ACCEPTANCE`、`ACCOUNT_READBACK`、`ACCOUNT_SMS` 调试入口，交付前恢复默认 NONE。

## 未通过或尚未覆盖

- `ACCOUNT_SMS` 取消/错误验证码独立用例本轮失败：认证成功后未再次拿到短信挑战，不计通过；现有 fixture 和新增回归不代替现场取消验收。
- 应用内 BIT101 网页首页显示固定“登录”入口，点击后实际显示“已登录”并提示到个人中心，证明原生会话注入生效。菜单可进入真实成绩页并发起查询，页面仍为 0 门/0 学分。网页成绩通过其独立 webvpn-cookie 工作，当前原生注入只包含社区会话，尚未验收网页校园认证及独立账号保持，Task 3 保留未勾选。不能把首页入口误判为会话未注入。
- 真实 token 自然到期、凭据在服务端撤销、第二个可用账号换号、校外 WebVPN 未完成。本机为校园网络，WebVPN DNS 不可用。
- 未向公共帖子发送图片测试评论。
- 不宣称消息系统分类存在真实内容，不以请求第二个空页冒充非空多页评论。
- 正式 bundleName、版本、签名和更新通道配置继续延期。

## 证据

- `entry/build/account-final-live-summary.log`、`account-final-live-steps.log`：最终完整真实业务断言。
- `entry/build/account-sms-current-steps.log`：用户新验证码提交后统一认证通过。
- `entry/build/account-readback-steps.log`：真实接口复读通过。
- `entry/build/account-sms-negative-steps.log`：独立取消用例失败，保留失败证据。
- `entry/build/parity/20261206-231019-932/`：第一批错误分类修复的本地 584 项、debug/release、release 资产隔离通过。
- 最终门禁 `entry/build/parity/20261206-233618-805/result.json` 为 passed：589 项本地、400 项设备、14 项 Web 脚本、13 组界面集成通过；debug/release/ohosTest 构建、release 资产隔离、启动/日志/分享/话廊/主题通过。崩溃记录与运行前基线相同，本轮无新增；未删除历史崩溃。
- 真实账号设备已覆盖安装默认 NONE 的 release，测试凭据设备文件已请求清除；临时认证响应在本机删除。未提交代码，忽略的本地配置保留用于后续验收。
