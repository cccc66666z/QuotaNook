<img src="../../APIWallet/Assets.xcassets/BrandMark.imageset/Q.png" width="84" alt="QuotaNook">

# QuotaNook

[![iOS CI](https://github.com/cccc66666z/QuotaNook/actions/workflows/ios-tests.yml/badge.svg?branch=main)](https://github.com/cccc66666z/QuotaNook/actions/workflows/ios-tests.yml)
[![Release](https://img.shields.io/github/v/release/cccc66666z/QuotaNook)](https://github.com/cccc66666z/QuotaNook/releases/latest)
[![GPL-3.0-only](https://img.shields.io/badge/license-GPL--3.0--only-blue)](../../LICENSE)

[English](../../README.md) · **简体中文**

在 iPhone 和 iPad 上集中查看 AI 服务商的余额、Key 额度和用量。密钥存入系统钥匙串，请求从设备直达服务商官方接口。

**1.1 预览** · 通过[个人电脑端服务](../../companion/README.md)使用 ChatGPT 设备码登录，分别同步个人、工作空间的 Codex 额度。需自备在线电脑和私有 HTTPS。电脑获得完整 Codex 会话。ChatGPT 聊天次数不在同步范围内。

**[下载最新版本](https://github.com/cccc66666z/QuotaNook/releases/latest)** · [更新日志](https://github.com/cccc66666z/QuotaNook/releases) · [贡献指南](CONTRIBUTING.md) · [安全报告](SECURITY.md)

<img src="../assets/screenshots/zh-Hans-home.webp" width="31%" alt="账户概览">
<img src="../assets/screenshots/zh-Hans-detail.webp" width="31%" alt="余额预测">
<img src="../assets/screenshots/zh-Hans-settings.webp" width="31%" alt="预警与外观">

首页、余额预测与设置。截图来自 iPhone 模拟器，使用示例数据，未保存真实密钥。

## 开始使用

1. 准备运行 iOS 或 iPadOS 17 及以上版本的设备。从发布页的 Assets 下载未签名 IPA，安装前需自行签名。也可按下方开发说明用 Xcode 运行。
2. 点按首页的 **+**，选择服务商并填写账户信息。需要自动刷新时，开启该账户的实时查询。
3. 下拉刷新，点按账户名看详情。余额、Key 限额和组织用量分别展示，不跨币种合计。

## 主要功能

1.0 支持按模型记录额度、输入重置倒计时、查看手动更新时间和置顶套餐。在套餐页可按剩余额度或下次重置时间排序。

- **订阅额度**　在“套餐”中分开记录 5 小时、每周及其他额度的剩余百分比和重置时间。首页并列显示 5 小时和每周的余量与倒计时。点按套餐可选择录入已用或剩余百分比。过期读数标记为待更新，费用和续费日可选。
- **API 预算**　进入账户详情，选择“设置月预算”。可手动填写本月累计支出，或使用 OpenRouter 密钥、Together 组织的当月美元读数。达到 80% 和 100% 时在应用内提示。每个 UTC 自然月需要新的读数，预算不会阻止请求或更改实际账单。

ChatGPT 的个人和工作空间请分别添加。旧记录在选择空间前标记为待确认。OpenAI API 密钥在“账户”中独立管理，查询模型目录前需选择具体账户。

会员记录保存在本地。应用不索取浏览器 Cookie，也不会用 API Key 读取会员额度。

- **快速排查**　搜索账户或服务商，按同步状态筛选。可刷新单个账户或重试所有失败账户，最多同时查询 3 个账户。
- **余额趋势**　DeepSeek 按币种展示最近 30 次快照中的读数。预测使用最近 7 天内跨度至少 24 小时的 3 次或更多读数，余额增加或币种缺失后重新积累。预测 24 小时后失效，应用内预警可选提前 1、3（默认）或 7 天，也可关闭。
- **模型目录**　浏览并搜索 OpenRouter、DeepSeek、OpenAI、Anthropic、Google Gemini、Groq 和 Mistral AI 的官方模型。

## 支持的数据与范围

| 服务商 | 展示的实时数据 | 范围与说明 |
| --- | --- | --- |
| DeepSeek | 官方余额字段 | 不同币种的余额分别展示，不会相互合并。 |
| OpenRouter | Key 限额、用量和 effective budget 数值 | 若返回 `effective_budget.remaining_usd`，优先显示其剩余值；若该字段缺失，则显示“—”，不会回退到 Key remaining。若接口没有返回 effective-budget 数据，则显示 Key remaining。scope 为空或缺失时视为未提供。Key 级限额和用量与账户余额分开呈现。每日、每周和每月用量按 UTC 计算。 |
| SiliconFlow | 官方账户字段 | 公开响应 schema 未说明这些数值的币种或单位。 |
| Together AI | 月度 USD 用量 | 组织级 Beta 接口；是否可用取决于组织。这不是单个 Key 的用量。 |
| Fireworks AI | 每日费用 | 对已认证主体使用 SELF 范围，并按 UTC 日分组；这不是账户余额。 |
| OpenAI、Anthropic、Google Gemini、Groq、Mistral AI | 模型目录 | 通过服务商官方 API 访问目录；若 API 要求凭据，则必须提供。 |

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

## 代码导航

产品名为 QuotaNook，Xcode 工程、应用模块和共享 scheme 沿用 `APIWallet`。

| 目录 | 主要内容 |
| --- | --- |
| [`APIWallet/Views/`](../../APIWallet/Views/) | 首页、账户、用量、模型目录与设置 |
| [`APIWallet/Models/`](../../APIWallet/Models/) | 账户数据、预测、钥匙串与刷新调度 |
| [`APIWallet/Services/`](../../APIWallet/Services/) | 服务商接口、请求策略与本地通知 |
| [`APIWalletTests/`](../../APIWalletTests/) | 按功能分组的回归测试和本地模拟数据 |
| [`.github/workflows/`](../../.github/workflows/) | 模拟器测试与未签名真机包构建 |

## 许可证

本项目采用 [GNU GPL 第 3 版](../../LICENSE)（GPL-3.0-only）。
