# QuotaNook 1.5 · Codex companion

## 中文

这是给本人设备使用的实验性功能。读取 **Codex** 的套餐和额度，不读取 ChatGPT 网页或 App 的聊天次数。电脑必须在线。组织管理员可能禁止设备码登录，请遵守组织策略。

1. 在可信的 Mac 或 Linux 电脑安装 Python 3.10+ 和最新版官方 [Codex CLI](https://developers.openai.com/codex/cli/)。在仓库根目录运行 `python3 companion/bridge.py`，保持终端运行。
2. 用自己的私有 HTTPS 反向代理连接本机的 `127.0.0.1:8789`。例如电脑和手机都加入自己的 Tailscale 网络后，在另一个终端运行 `tailscale serve --bg http://127.0.0.1:8789`，仅允许自己的设备访问。使用输出的 HTTPS 根地址。不要启用 Funnel 或暴露到公网。
3. 在电脑上运行 `cat ~/.quotanook/pairing`。只在自己手机的「套餐 → 添加套餐 → 连接 ChatGPT → 可选：连接自己的电脑」中输入地址和密钥。只信任本人控制的服务。配对密钥允许读取所有已连接空间的额度和管理会话，不要发送给其他人。
4. 选择个人或工作，点「使用 ChatGPT 登录」，在 OpenAI 官网输入设备码并选择对应空间。授权的是这台电脑上的 Codex 客户端，它获得完整 Codex 会话，并非只读权限。每个空间分别登录。类别不符或未知套餐会拒绝导入。个人和工作是类型校验，具体组织由用户在官网选择，服务端未提供组织名称时请勿靠类型判断组织身份。
5. 回到应用查看同步结果。启动、回前台、下拉或立即同步时查询。退出登录会在电脑调用 Codex 登出并删除该会话。取消配对只清理手机。关闭登录页面不会撤销已经发起的设备码，未使用的请求最长等待 15 分钟。请勿授权已放弃的请求。
6. 停用时先退出各空间，再停止服务，移除对应私有代理。密钥泄露时停止服务、删除 `~/.quotanook/pairing` 后重启并重新配对。

## English

Run `python3 companion/bridge.py` on your own trusted Mac/Linux computer with Python 3.10+ and current Codex CLI. Keep it online. Expose loopback port 8789 only through a private HTTPS reverse proxy such as Tailscale Serve with access restricted to your devices. Never use a public proxy or Funnel. Pair the HTTPS origin and the contents of `~/.quotanook/pairing` in Plans → Add plan → Connect ChatGPT → Optional computer companion. This secret grants access to every paired profile.

Select Personal or Work, start ChatGPT sign-in, then enter the displayed code on OpenAI's device page. Choose the matching workspace there. Repeat per workspace. Your computer receives a full Codex login, not a read-only grant. Only authorize your own computer. Respect organizational device-login policies. Closing the sheet does not cancel the pending device authorization. Ignore unused codes. Sign out individually before forgetting the companion. Stop the process and remove its private proxy when finished.

Each profile has a fresh UUID and separate local CODEX_HOME under `~/.quotanook` with file-based Codex credentials. Keep that directory private and outside cloud sync. No email, raw token, cookie, CLI output or OpenAI password goes to the phone. The app uses Keychain for pairing and stores workspace names, plan and usage readings in local app preferences. Only the [Codex App Server](https://developers.openai.com/codex/app-server/) account, device login, logout and rate-limit methods are invoked. No RPC passthrough. A plan-type check cannot identify a specific organization. No ChatGPT chat message counts are inferred.

## Other providers

- [Claude Code policy](https://code.claude.com/docs/en/legal-and-compliance) limits subscription OAuth use. [Usage & Cost](https://platform.claude.com/docs/en/build-with-claude/usage-cost-api) covers API organization usage. Keep Claude subscription windows manual.
- [Gemini CLI quotas](https://geminicli.com/docs/resources/quota-and-pricing) distinguish Google AI subscriptions from [Gemini API limits](https://ai.google.dev/gemini-api/docs/rate-limits). No verified public endpoint for individual Gemini app remaining messages. Do not derive remaining usage from a published daily cap.
