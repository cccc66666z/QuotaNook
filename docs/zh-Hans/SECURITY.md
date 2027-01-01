# 报告安全问题

[English](../../SECURITY.md) · **简体中文**

如果怀疑 QuotaNook 泄露了密钥、将请求发往异常主机，或在不同账户间错误展示私密数据，请勿公开细节。

## 联系维护者

1. 打开仓库的 [Security 页面](https://github.com/cccc66666z/QuotaNook/security)。如果有 **Report a vulnerability** 按钮，请通过它私下提交报告。
2. 如果没有该按钮，请[申请私下联系渠道](https://github.com/cccc66666z/QuotaNook/issues/new?title=Private%20security%20contact%20request&body=Please%20provide%20a%20private%20channel%20for%20a%20security%20report.)。**这条请求是公开的**，请只发送联系请求。等维护者确认私密渠道后再提供细节。

请勿在公开的 Issue、讨论或 PR 中发布复现步骤、截图、日志或涉及的接口地址。

## 私下报告时请提供

- QuotaNook 版本与构建号、iOS 版本及安装方式。
- 涉及的服务商、预期行为、实际表现及可能造成的影响。
- 使用测试账户和虚构数据的最简复现步骤。请遮盖账户名、标识符、授权请求头及包含凭据的网址。

即使通过私密渠道，也不要发送有效的 API Key、签名证书、描述文件或私钥。

## 如果密钥可能已泄露

请立即在服务商控制台撤销该密钥，核查近期活动和费用，然后按最小权限原则创建新密钥。从 QuotaNook 删除密钥不会使它在服务商端失效。

普通缺陷和功能建议请参阅[贡献指南](CONTRIBUTING.md)。
