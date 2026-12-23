# YAMLBin glossary

## Bins and data

| Term | Meaning |
| --- | --- |
| **Bin** | A private container for one YAML document. Saving replaces the previous contents. |
| **Bin name** | A label you choose, such as `shoo-test-todos`. You can rename it without changing the bin ID. |
| **Bin ID** | The unique identifier YAMLBin assigns when you create a bin. Use it in API paths like `/b/:id`. |
| **Record** | The data inside the bin. `GET /b/:id` returns YAML text. `GET /b/:id/latest` returns the same data as `record` in a JSON response. |
| **Metadata** | Details about the bin: its ID, name, version, and creation and update times. |

## Owner access (admin only)

| Term | Meaning |
| --- | --- |
| **Owner key** | `YAMLBIN_KEY` is your personal admin credential. It opens `/admin`, grants access to **all** bins and lets you view app keys. Never put it in a client app. |

## App access and storage

| Term | Meaning |
| --- | --- |
| **App name** | The registered display name, such as `YAMLBin todo`. The owner sets it once, not on each request. |
| **App URL** | The registered page address, including its path. It is shown in the owner console, not required to connect. |
| **App key** | Send this in `X-Access-Key` to access one app’s bins, never the admin page. For example, `test2` can use its users and todos bins but cannot read `test1`’s list. |
| **Playground** | The examples you see before connecting. Edits stay in the browser tab and disappear on refresh. |
| **Worker** | The Cloudflare app that serves the dashboard and handles API requests. |
| **Durable Object** | The part of YAMLBin that stores saved bins in SQLite on Cloudflare. |
