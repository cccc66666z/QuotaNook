# 为 QuotaNook 做贡献

[English](../../CONTRIBUTING.md) · **简体中文**

感谢你关注并帮助改进 QuotaNook。可通过 GitHub Issues 报告缺陷或提出功能建议，并通过 Pull Request 提交代码更改。

英文文档是维护时的原始版本；简体中文内容与英文文档配套更新。使用 GitHub 社区模板时，可在 Issue 表单选择名称带“简体中文”的选项；也可以查看[简体中文缺陷报告表单](../../.github/ISSUE_TEMPLATE/bug_report.zh-Hans.yml)和[简体中文功能建议表单](../../.github/ISSUE_TEMPLATE/feature_request.zh-Hans.yml)。

如果怀疑存在安全漏洞，请先阅读[安全报告指南](SECURITY.md)。

## Issues

提交前，请先检查是否已有相同问题或讨论。对于可复现的问题，请使用[缺陷报告模板](../../.github/ISSUE_TEMPLATE/bug_report.zh-Hans.yml)。对于功能想法，请使用[功能建议模板](../../.github/ISSUE_TEMPLATE/feature_request.zh-Hans.yml)。

报告缺陷时，请说明实际发生的情况、预期结果和复现步骤；如相关，请提供 QuotaNook 版本、iOS 版本、设备型号及服务商信息。不要填写 API Key 或账户凭据；服务商响应、截图和日志中的敏感信息应先脱敏。

提出功能建议时，请说明用户需求；实现细节不是必填项。

## Pull requests

请向 `main` 分支提交 PR。每个 PR 应聚焦于一项改动，并使用[简体中文 PR 模板](../../.github/PULL_REQUEST_TEMPLATE/zh-Hans.md)概述改动及其目的、列出主要变更并说明验证方式。如果无需验证，请解释原因。对于改动中包含的第三方材料，请标明来源和许可证。

GitHub 支持从 PR 比较页面通过 `template=zh-Hans.md` 参数载入位于 `.github/PULL_REQUEST_TEMPLATE/` 中的简体中文模板；更多信息请见 [GitHub PR 模板参数说明](https://docs.github.com/en/pull-requests/reference/using-query-parameters-to-create-a-pull-request)。英文默认模板仍位于 [`.github/PULL_REQUEST_TEMPLATE.md`](../../.github/PULL_REQUEST_TEMPLATE.md)。

修改应用或测试时，请参阅[简体中文 README](README.md)，了解 Xcode 项目和共享 `APIWallet` scheme。仓库的 iOS CI 会对目标为 `main` 的 PR 运行回归测试。

不要提交真实 API Key、账户凭据、签名证书、provisioning profile 或私钥。测试中只使用测试 fixture。

## 许可证

QuotaNook 仅按 GNU General Public License 第 3 版（GPL-3.0-only）授权。请参阅仓库中的[英文 `LICENSE`](../../LICENSE)。FSF 将其他语言版本标注为非正式译文，不能替代英文原文；详情请见 [GNU 许可证非正式翻译说明](https://www.gnu.org/licenses/translations.html)。
