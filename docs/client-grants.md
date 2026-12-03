# Client grant restrictions

`grantTypes` on a static or API-created client restricts it to the listed server-enabled grants. An empty list permits the server's grants except `client_credentials`, which must be listed explicitly. Enabling `client_credentials` server-wide does not opt existing clients into it.

Existing application clients using `client_credentials` must add it to their `grantTypes` list before upgrading.

The authorization and token endpoints enforce these restrictions. Implicit and hybrid responses recheck the current client policy before issuing tokens, so a restriction changed during login takes effect before issuance. Clients without `refresh_token` do not receive refresh tokens, an offline session or an offline-access consent request.

The device authorization endpoint rejects an unknown client immediately with HTTP 401 `invalid_client`, as the device callback and token endpoints do ([RFC 6749 section 5.2](https://www.rfc-editor.org/rfc/rfc6749.html#section-5.2)). Before, an unknown client received a device code and failed later at the authorization endpoint.
