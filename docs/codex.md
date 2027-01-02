# Codex · 1.1 preview

## 手机直连

在「套餐 → 添加套餐 → 连接 ChatGPT」选择个人或工作，再点「使用 ChatGPT 登录」。只在官方 auth.openai.com 页面输入本机刚刚生成的设备码。登录时选择对应空间，返回应用完成同步。为每个空间分别授权。组织策略可能不允许设备登录。请勿转发设备码或粘贴任何会话文件。

这是第三方客户端对 Codex 设备授权流程的实验性兼容实现，使用开源 Codex 客户端的公开客户端标识。授权页可能显示 Codex。它会授予完整的 Codex 会话，不是只读授权。只有理解并接受授权范围时才继续。手机将令牌存入仅本机解锁时可读的钥匙串，使用固定的 OpenAI、ChatGPT 域名且拒绝重定向。套餐及额度记录存放在应用本地偏好设置。退出时删除本机令牌并尝试远程撤销。无法确认撤销时请在官方安全设置中检查。

按账户和用户区分会话，用空间标识末六位辅助区分组织。套餐分类不符、未知计划或响应账户不一致时不导入。启动、回前台、下拉刷新时更新，网络失败保留旧读数和时间。服务返回哪些窗口就显示哪些，不假设所有套餐都有五小时或每周额度。仅显示 Codex 用量，不推算 ChatGPT 对话次数。额度接口未作为稳定的第三方 API 发布，可能变更或停用。保留手动模式。

## Direct phone login

Choose Plans → Add plan → Connect ChatGPT. Request one device code per workspace. Enter it only at auth.openai.com, select the correct workspace and return to QuotaNook. Respect workspace policies. Never share device codes. The optional computer integration is independent.

This is an unofficial compatibility experiment using the public client identifier from the open-source Codex client. Expect a Codex authorization prompt. Proceed only if you accept a full Codex session, not a read-only permission. The app queries plan usage only. Tokens stay in device-only Keychain, usage summaries in app preferences. Signing out clears the local session and attempts remote revocation. Check provider security settings if revocation fails. The usage endpoint may change or stop working. It does not measure ChatGPT conversations.

## Implementation references

- [OpenAI Codex device flow](https://github.com/openai/codex/blob/main/codex-rs/login/src/device_code_auth.rs) and [authentication](https://developers.openai.com/codex/auth/).
- [Codex Meter iOS](https://github.com/Anonmike/Codex-Meter-iOS) and [Headroom](https://github.com/zhaoweigg/token_usage_tracking) demonstrate phone-side device authorization.
- [CodexBar](https://github.com/steipete/CodexBar/blob/main/docs/codex.md) documents account-bound source selection. [CodexBar Mobile](https://github.com/o1xhack/CodexBar-Mobile) uses Mac sync. QuotaNook keeps direct sessions separate from its optional companion.
