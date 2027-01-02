<img src="APIWallet/Assets.xcassets/BrandMark.imageset/Q.png" width="84" alt="QuotaNook">

# QuotaNook

[![iOS CI](https://github.com/cccc66666z/QuotaNook/actions/workflows/ios-tests.yml/badge.svg?branch=main)](https://github.com/cccc66666z/QuotaNook/actions/workflows/ios-tests.yml)
[![Release](https://img.shields.io/github/v/release/cccc66666z/QuotaNook)](https://github.com/cccc66666z/QuotaNook/releases/latest)
[![GPL-3.0-only](https://img.shields.io/badge/license-GPL--3.0--only-blue)](LICENSE)

**English** · [简体中文](docs/zh-Hans/README.md)

Track AI provider balances, key limits and usage on iPhone and iPad. QuotaNook stores keys in the iOS Keychain and connects directly to official provider APIs.

**1.1 preview** · Plans → Add plan → Connect ChatGPT. Sign in separately for each personal or work space using the Codex device flow. No computer required. A [private companion](companion/README.md) is optional. Read the [permissions and limitations](docs/codex.md) first.

**[Download the latest release](https://github.com/cccc66666z/QuotaNook/releases/latest)** · [Release notes](https://github.com/cccc66666z/QuotaNook/releases) · [Contribute](CONTRIBUTING.md) · [Report a security issue](SECURITY.md)

<img src="docs/assets/screenshots/en-home.webp" width="31%" alt="Account overview">
<img src="docs/assets/screenshots/en-detail.webp" width="31%" alt="Balance outlook">
<img src="docs/assets/screenshots/en-settings.webp" width="31%" alt="Alerts and appearance">

Home, balance outlook and settings on the iPhone simulator. The screenshots use sample data with no API keys saved.

## Quick start

1. Use a device running iOS or iPadOS 17 or later. Download the unsigned IPA from the release assets and sign it before installing, or run the app from Xcode using the instructions below.
2. Tap **+** on Home, select a provider and enter your account details. Enable live queries for accounts you want to refresh automatically.
3. Pull down to refresh and tap an account name for details. Balances, key limits and organization usage appear separately. Each currency has its own reading.

## Highlights

Version 1.0 adds named model limits, relative reset times, manual update timestamps and pinned plans. Sort by remaining quota or next reset on the Plans tab.

- **Subscription quotas** — Record remaining percentages and reset times for 5-hour, weekly or other limits. Home shows the 5-hour and weekly readings together. Tap a plan to enter used or remaining percentages. Expired readings stay unconfirmed until updated. Billing and renewals are optional.
- **API budgets** — Open an account and select **Set monthly budget**. Enter cumulative spend manually or use the current OpenRouter key or Together organization reading in USD. Warnings start at 80% and 100%. Each UTC month needs a new reading. Budgets never block requests or change provider billing.

For ChatGPT, add separate Personal and Work records. Older records stay unconfirmed until you choose a workspace. OpenAI API keys are managed separately in Accounts. Choose the exact API account before fetching its model list.

Memberships are local records. QuotaNook does not request browser cookies or read subscription quotas with API keys.

- **Troubleshooting** — Search accounts or providers and filter by sync status. Refresh one account or retry all failed reads, with up to three requests running concurrently.
- **Balance trends** — DeepSeek charts show the last 30 snapshots by currency. Forecasts need at least three readings spanning 24 hours within the past seven days. An increase or missing currency restarts the series. Estimates expire after 24 hours. Choose an in-app warning window of 1, 3 (default) or 7 days, or turn it off.
- **Model discovery** — Browse and search official catalogs from OpenRouter, DeepSeek, OpenAI, Anthropic, Google Gemini, Groq and Mistral AI.

## Supported data and scope

| Provider | Live data shown | Scope and notes |
| --- | --- | --- |
| DeepSeek | Official balance fields | Currency balances are kept separate. |
| OpenRouter | Key limits, usage, and effective-budget values | When effective-budget data is present, its remaining value is preferred; if `effective_budget.remaining_usd` is missing, the UI shows “—” and does not fall back to Key remaining. If no effective-budget data is returned, Key remaining is shown. Blank or absent scope is treated as not provided. Key-level limits and usage remain separate from account balance. Daily, weekly, and monthly usage uses UTC. |
| SiliconFlow | Official account fields | The public response schema does not specify a currency or unit for these values. |
| Together AI | Monthly USD usage | Organization-level Beta endpoint; availability depends on the organization. This is not per-key usage. |
| Fireworks AI | Daily costs | SELF scope for the authenticated principal, grouped by UTC day; not an account balance. |
| OpenAI, Anthropic, Google Gemini, Groq, Mistral AI | Model catalogs | Catalog access uses the provider's official API; credentials are required where the API requires them. |

Model-directory results are held in the current page state and are not persisted. Catalog requests are initiated by the user. Enabled live-data accounts refresh on app launch, when the app returns to the foreground, or after a manual refresh; the app does not schedule background polling.

## Privacy and security

- API keys are stored in the iOS Keychain with `WhenUnlockedThisDeviceOnly` accessibility. Account metadata and retrieved balance or usage readings are stored locally on the device.
- When a supported read is requested, the matching key is sent over HTTPS to the corresponding provider's official endpoint. These requests are made by the app; the project does not include a QuotaNook-owned API backend.
- Requests carrying API keys do not follow server redirects. Custom account endpoints are not used as destinations for the supported official balance and usage queries.
- Never commit real API keys, account credentials, signing certificates, provisioning profiles, or private keys. Use test fixtures only in tests.

## Requirements and development

- iOS 17 or later.
- Open `APIWallet.xcodeproj` in Xcode and select the shared `APIWallet` scheme to build and run the app.
- The shared scheme includes the `APIWalletTests` unit-test target. Run the scheme's Test action in Xcode to execute the regression tests on a configured simulator or device.

## Code map

QuotaNook is the product name. The Xcode project, app module and shared scheme use `APIWallet`.

| Directory | Where to look |
| --- | --- |
| [`APIWallet/Views/`](APIWallet/Views/) | Home, accounts, usage, model directory and settings |
| [`APIWallet/Models/`](APIWallet/Models/) | Account data, forecasts, Keychain and refresh coordination |
| [`APIWallet/Services/`](APIWallet/Services/) | Provider clients, request policies and local notifications |
| [`APIWalletTests/`](APIWalletTests/) | Regression tests and local fixtures grouped by feature |
| [`.github/workflows/`](.github/workflows/) | Simulator CI and unsigned device packaging |

## License

[GNU General Public License v3.0 only](LICENSE) (GPL-3.0-only).
