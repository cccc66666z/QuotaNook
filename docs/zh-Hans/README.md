# QuotaNook

[English](../../README.md) · **简体中文**

**一款原生 iOS 应用，用于管理 AI API 服务商账户与密钥、查看服务商报告的余额和用量，并浏览官方模型目录。**

> **项目状态：** 预览版。Xcode 项目当前版本为 0.9.0（build 10）。

QuotaNook 将服务商凭据保留在设备本地，并按数据来源及适用范围呈现服务商报告的数据。它不是计费系统，也不会把含义不同的余额、限额和用量合并成一个账户总额。

## 功能

- 管理多个服务商账户、编辑连接配置，并将 API Key 存储在 iOS Keychain 中。
- 最多同时刷新 3 个账户。DeepSeek 按币种估算可用天数，采用最近 7 天内跨度至少 24 小时的 3 次或更多读数，余额增加或币种缺失后重新积累。预测 24 小时后失效。应用内预警可选提前 1、3（默认）或 7 天，也可关闭。
- 首页按同步状态统计已开启实时查询的账户。点按状态数字筛选，下拉刷新，点按账户名查看详情。DeepSeek 余额图按币种分别展示最近 30 次快照中的读数。
- 在首页按账户名或服务商搜索，筛选可实时查询或读取失败的账户，查看刷新进度和上次成功时间。可单独刷新一个账户，或重试全部失败账户（不受搜索条件限制）。
- 查看支持的服务商数据：DeepSeek 余额；OpenRouter Key 限额、用量和 effective budget 数值；SiliconFlow 原始账户字段；Together AI 组织级月度用量（Beta）；以及 Fireworks 的 SELF 范围费用。
- 浏览和搜索 OpenRouter、DeepSeek、OpenAI、Anthropic 与 Google Gemini 的官方模型目录。
- 在支持的服务商中查看账户级历史记录和用量趋势。
- 使用系统外观或两种深色主题之一。

## 支持的数据与范围

| 服务商 | 展示的实时数据 | 范围与说明 |
| --- | --- | --- |
| DeepSeek | 官方余额字段 | 不同币种的余额分别展示，不会相互合并。 |
| OpenRouter | Key 限额、用量和 effective budget 数值 | 若返回 `effective_budget.remaining_usd`，优先显示其剩余值；若该字段缺失，则显示“—”，不会回退到 Key remaining。若接口没有返回 effective-budget 数据，则显示 Key remaining。scope 为空或缺失时视为未提供。Key 级限额和用量与账户余额分开呈现。每日、每周和每月用量按 UTC 计算。 |
| SiliconFlow | 官方账户字段 | 公开响应 schema 未说明这些数值的币种或单位。 |
| Together AI | 月度 USD 用量 | 组织级 Beta 接口；是否可用取决于组织。这不是单个 Key 的用量。 |
| Fireworks AI | 每日费用 | 对已认证主体使用 SELF 范围，并按 UTC 日分组；这不是账户余额。 |
| OpenAI、Anthropic、Google Gemini | 模型目录 | 通过服务商官方 API 访问目录；若 API 要求凭据，则必须提供。 |

模型目录的结果仅保存在当前页面状态中，不会持久化。目录请求由用户主动发起。启用实时数据的账户会在应用启动、应用回到前台或用户手动刷新时更新；应用不会安排后台轮询。

## 隐私与安全

- API Key 使用 `WhenUnlockedThisDeviceOnly` 访问级别存储在 iOS Keychain 中。账户元数据及获取到的余额或用量读数保存在设备本地。
- 用户请求受支持的数据时，对应的 Key 会通过 HTTPS 发送到相应服务商的官方接口。请求由应用直接发出；项目不包含 QuotaNook 自有 API 后端。
- 携带 API Key 的请求不会跟随服务端重定向。受支持的官方余额和用量查询不会将自定义账户端点用作请求目标。
- 不要提交真实 API Key、账户凭据、签名证书、provisioning profile 或私钥。测试中只使用测试 fixture。

## 系统要求与开发

- iOS 17 或更高版本。
- 在 Xcode 中打开 `APIWallet.xcodeproj`，选择共享的 `APIWallet` scheme 进行构建和运行。
- 共享 scheme 包含 `APIWalletTests` 单元测试目标。可在已配置的模拟器或设备上运行该 scheme 的 Test 操作，以执行回归测试。

## 仓库结构

```text
APIWallet/                 应用入口、模型、视图和资源目录
APIWallet.xcodeproj/       Xcode 项目和共享 scheme
APIWalletTests/            回归测试
```

## 许可证

QuotaNook 仅按 GNU General Public License 第 3 版（GPL-3.0-only）授权。仓库中的 [`LICENSE`](../../LICENSE) 是 FSF 发布的标准英文许可证正文；本项目未添加项目专属版权持有人声明或源文件许可证头。

许可证正文保留英文原文。FSF 说明其他语言译本属于非正式译文，不能替代英文原文；请参阅 [GNU 许可证非正式翻译说明](https://www.gnu.org/licenses/translations.html)。

有关贡献方式，请参阅[简体中文贡献指南](CONTRIBUTING.md)；许可证条款请以 [`LICENSE`](../../LICENSE) 为准。
