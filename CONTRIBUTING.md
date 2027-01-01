# Contributing to QuotaNook

Thank you for your interest in improving QuotaNook. Use GitHub issues to report bugs or suggest features, and pull requests to propose changes.

**Languages:** English · [简体中文](docs/zh-Hans/CONTRIBUTING.md)

For suspected vulnerabilities, follow the [security reporting guide](SECURITY.md) before opening an issue.

## Issues

Before opening an issue, check whether it has already been reported or discussed. Use the [bug report template](.github/ISSUE_TEMPLATE/bug_report.yml) for reproducible problems and the [feature request template](.github/ISSUE_TEMPLATE/feature_request.yml) for ideas.

For a bug report, describe what happened, what you expected, and the steps to reproduce it. Include the QuotaNook version, iOS version, device model, and provider when relevant. Never include API keys or account credentials, and redact sensitive details from provider responses, screenshots, and logs.

For a feature request, explain the user need; implementation details are optional.

## Pull requests

Open pull requests against `main`. Keep each change focused and use the [pull request template](.github/PULL_REQUEST_TEMPLATE.md) to summarize the change and its purpose, list the main changes, and describe verification. If verification was not applicable, explain why. Identify the source and license of any third-party material included in a change.

For app or test changes, see the README for the Xcode project and shared `APIWallet` scheme. The repository's iOS CI workflow runs the regression tests for pull requests targeting `main`.

Do not commit real API keys, account credentials, signing certificates, provisioning profiles, or private keys. Use test fixtures only in tests.

## License

QuotaNook is licensed under the GNU General Public License, version 3 only (GPL-3.0-only). See [LICENSE](LICENSE).
