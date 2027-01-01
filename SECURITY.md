# Reporting a security issue

**English** · [简体中文](docs/zh-Hans/SECURITY.md)

If you suspect QuotaNook exposed a key, sent a request to an unexpected host, or showed one account’s private data to another account, keep the details private.

## Contact the maintainer

1. Check the repository’s [Security tab](https://github.com/cccc66666z/QuotaNook/security). If **Report a vulnerability** is available, use it to submit a private report.
2. If that option is missing, [request a private contact channel](https://github.com/cccc66666z/QuotaNook/issues/new?title=Private%20security%20contact%20request&body=Please%20provide%20a%20private%20channel%20for%20a%20security%20report.). The request is **public**. Post only the request for contact. Wait for the maintainer to confirm a private channel before sharing details.

Keep reproduction steps, screenshots, logs and affected endpoints out of public issues, discussions and pull requests.

## What to include privately

- QuotaNook version and build, iOS version, and installation method.
- Affected provider, expected behavior, observed behavior and potential impact.
- Minimal steps using a test account and dummy values. Redact account names, identifiers, authorization headers and URLs containing secrets.

Never send a working API key, a signing certificate, a provisioning profile or a private key, even in a private report.

## If a key may have leaked

Revoke it in the provider’s dashboard immediately. Review recent activity and charges, then create a replacement with the minimum permissions you need. Removing a key from QuotaNook does not revoke it with the provider.

For ordinary bugs and feature requests, see [Contributing](CONTRIBUTING.md).
