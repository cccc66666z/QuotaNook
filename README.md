# QuotaNook

**A native iOS app for managing AI API provider accounts and keys, reviewing provider-reported balances and usage, and browsing official model catalogs.**

> **Project status:** Preview. The Xcode project currently declares version 0.9.0 (build 10).

**Languages:** [English](README.md) · [简体中文](docs/zh-Hans/README.md)

QuotaNook keeps provider credentials on the device and presents provider-reported data according to its source and scope. It is not a billing system and does not combine unlike balances, limits, and usage into a single account total.

## Features

- Manage multiple provider accounts, edit connection details, and store API keys in the iOS Keychain.
- Refresh up to three accounts concurrently. DeepSeek estimates days left per currency from at least three readings spanning 24 hours within the past seven days. An increase or missing currency breaks the series. Estimates expire after 24 hours. Set an in-app warning window of 1, 3 (default) or 7 days, or turn it off.
- Home shows sync status for enabled live accounts. Tap a status count to filter, pull down to refresh, or tap a provider name for details. DeepSeek charts use the last 30 snapshots and keep currencies separate.
- Search by account or provider, filter live or failed reads, and see refresh progress and the last successful read. Refresh one account or retry all failed live reads across the wallet, including those outside the current search.
- View supported provider data: DeepSeek balances; OpenRouter key limits, usage, and effective-budget values; SiliconFlow's raw account fields; Together AI organization-level monthly usage (Beta); and Fireworks SELF-scope costs.
- Browse and search official model catalogs for OpenRouter, DeepSeek, OpenAI, Anthropic, and Google Gemini.
- Review account-specific history and usage trends where supported.
- Use the system appearance or either of the app's two dark themes.

## Supported data and scope

| Provider | Live data shown | Scope and notes |
| --- | --- | --- |
| DeepSeek | Official balance fields | Currency balances are kept separate. |
| OpenRouter | Key limits, usage, and effective-budget values | When effective-budget data is present, its remaining value is preferred; if `effective_budget.remaining_usd` is missing, the UI shows “—” and does not fall back to Key remaining. If no effective-budget data is returned, Key remaining is shown. Blank or absent scope is treated as not provided. Key-level limits and usage remain separate from account balance. Daily, weekly, and monthly usage uses UTC. |
| SiliconFlow | Official account fields | The public response schema does not specify a currency or unit for these values. |
| Together AI | Monthly USD usage | Organization-level Beta endpoint; availability depends on the organization. This is not per-key usage. |
| Fireworks AI | Daily costs | SELF scope for the authenticated principal, grouped by UTC day; not an account balance. |
| OpenAI, Anthropic, Google Gemini | Model catalogs | Catalog access uses the provider's official API; credentials are required where the API requires them. |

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

## Repository layout

```text
APIWallet/                 App entry point, models, views, and asset catalog
APIWallet.xcodeproj/       Xcode project and shared scheme
APIWalletTests/            Regression tests
```

## License

QuotaNook is licensed under the GNU General Public License, version 3 (GPL-3.0-only). The standard text published by the Free Software Foundation is included in [`LICENSE`](LICENSE). No project-specific copyright holder or source-file license header has been added.

See [`CONTRIBUTING.md`](CONTRIBUTING.md) for contribution guidelines and [`LICENSE`](LICENSE) for the license terms.
