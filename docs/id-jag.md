# ID-JAG issuance

Dex implements the IdP Authorization Server role in
[Identity Assertion JWT Authorization Grant, draft-06](https://www.ietf.org/archive/id/draft-ietf-oauth-identity-assertion-authz-grant-06.html).
A confidential client exchanges an ID token issued to it by Dex for an
ID-JAG using [RFC 8693](https://www.rfc-editor.org/rfc/rfc8693.html). The same
client presents that grant to the Resource Authorization Server using
[RFC 7523](https://www.rfc-editor.org/rfc/rfc7523.html#section-2.1) to obtain
an access token for a protected resource. Dex does not implement that
redemption role.

| Name | Source and meaning |
|---|---|
| ID-JAG, `urn:ietf:params:oauth:token-type:id-jag`, `oauth-id-jag+jwt` | Draft-06 §§3 and 4.3: the authorization grant, its token-exchange type, and its JWT `typ`. |
| `audience`, ID-JAG `aud` | Draft-06 §§3.1 and 4.3: the Resource Authorization Server's issuer identifier. |
| `resource` | Draft-06 §4.3 and RFC 8707: the protected resource identifier. This is separate from the authorization server's issuer. |
| `client_id` | Draft-06 §3.1: this client's registration at the Resource Authorization Server, which may differ from its Dex registration. |
| `idJAGPolicies`, `allowedAudiences`, `allowedScopes`, `audienceClientIDs` | Upstream Dex configuration from dexidp/dex#4611 and dexidp/dex#5181, not standardized OAuth metadata. The map selects the client's registration at each allowed issuer; without an entry Dex uses its own client ID. |
| `audienceClaims` | Dex configuration proposed in dexidp/dex#5239, not standardized OAuth metadata: per allowed audience, the subject ID token claims copied into its ID-JAGs (draft-06 §§3.1 and 10). Only `groups` is supported, with the connector prefix of `oidcGroupsPrefix` as in the ID token. |
| `email_verified` | Draft-06 §3.1 and OpenID Connect Core §5.1: set with `email`, which Dex passes on only when verified (dexidp/dex#5239). |
| `connector_id` | Optional Dex token-exchange extension identifying the connector associated with the subject ID token. Dex issues and verifies the ID token; the connector is not its issuer. |
| `identity_chaining_requested_token_types_supported` | Discovery metadata defined by draft-06 §7.1. Advertises ID-JAG issuance when enabled. |

Issuance is disabled unless `oauth2.tokenExchange.tokenTypes` includes the
ID-JAG type. Each eligible static client needs `idJAGPolicies`. The global,
client and connector grant lists must permit token exchange when the client
requests a grant. A client's explicit grant list can intentionally prevent
issuance while its policy is staged.

ID-JAG requests can omit `connector_id`. Dex derives the connector from the
verified subject ID token and applies the client's `allowedConnectors` and
the connector's `grantTypes`. An explicit `connector_id` must match the
subject token. Subjects without a connector are rejected. Other token
exchanges still require `connector_id` to select the connector that verifies
their subject token.

Policies allow audiences and intersect requested scopes with allowed scopes.
They are per client, not per user or group. An omitted scope requests an
unscoped grant; an empty `allowedScopes` does not disable access to an allowed
audience. Dex accepts one resource URI per request but does not maintain a
mapping of resources to authorization servers. The receiving authorization
server must enforce its own resource, scope and subject policies.

## Activating a policy for an existing client

The upstream access-token typing change only distinguishes newly issued
access tokens. A previously issued untyped access token for the same client
can pass ID-token verification until it expires. Activating a policy without
accounting for these tokens does not meet the token-purpose check in
draft-06 §4.3.3.

1. Enable the ID-JAG token type and install the client's policy with an
   explicit `grantTypes` list excluding token exchange. Retain the client's
   existing login grants. An empty client grant list does not restrict token
   exchange and is not suitable for this restriction.
2. Roll this configuration out to every Dex replica. The policy makes new
   access tokens for this client carry `typ: at+jwt`, even while the client's
   token-exchange grant is disabled.
3. Wait until all access tokens issued before that rollout completed have
   expired. Access tokens use `expiry.idTokens`; use the previous maximum
   lifetime, including any earlier configuration with a longer lifetime.
4. Permit token exchange in the client's grant list. Verify its ID token can
   obtain an ID-JAG and its access token cannot.

The `at+jwt` header is token typing from RFC 9068, not implementation of that
RFC's complete access-token claim profile. Consumers of the affected
clients' access tokens must accept that header. Authorization and logout
endpoints reject these access tokens as `id_token_hint`.

## Supported scope

Subjects must be Dex ID tokens issued to the requesting client. This path
does not implement actor-token delegation, refresh-token or SAML subjects,
multiple resources, or Rich Authorization Requests. Group claims are copied
only for an audience listed in `audienceClaims`. An ID-JAG
is returned in the RFC 8693 `access_token` response field with
`token_type: N_A`; it is not a bearer access token for an MCP or A2A server.
The requesting client authenticates to Dex with its client secret; its
authentication at the Resource Authorization Server is independent.

MCP clients and servers still need authorization discovery, ID-JAG redemption
and resource-bound access tokens. A2A services still need their own security
scheme declarations and token validation. These are separate from issuance
at Dex. This flow uses `scope` and `resource`, not Rich Authorization Requests.
Requests containing `authorization_details` are rejected with
`invalid_authorization_details`, including empty values and malformed JSON,
as proposed in [dexidp/dex#5237](https://github.com/dexidp/dex/pull/5237).
Dex implements no Rich Authorization Request types in this flow.
