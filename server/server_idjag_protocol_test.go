package server

import (
	"encoding/json"
	"net/http"
	"testing"

	jose "github.com/go-jose/go-jose/v4"
	"github.com/stretchr/testify/require"

	"github.com/dexidp/dex/server/grants"
	"github.com/dexidp/dex/server/oauth2"
	"github.com/dexidp/dex/server/signer"
	"github.com/dexidp/dex/server/tokens"
	"github.com/dexidp/dex/storage"
)

func TestIDJAGTokenEndpoint(t *testing.T) {
	httpServer, server := newIDJAGTestServer(t, map[string]grants.IDJAGPolicy{
		"client_1": {
			AllowedAudiences:  []string{idJAGAudience},
			AllowedScopes:     []string{"chat.read"},
			AudienceClientIDs: map[string]string{idJAGAudience: "backend-client"},
		},
	}, nil)
	t.Cleanup(httpServer.Close)

	subjectToken := signSubjectToken(t, server, "client_1", "mock", true)
	values := idJAGRequest(subjectToken)
	values.Set("scope", "chat.read chat.write")
	values.Set("resource", "https://api.chat.example/messages")
	response, err := httpServer.Client().PostForm(httpServer.URL+"/token", values)
	require.NoError(t, err)
	t.Cleanup(func() { require.NoError(t, response.Body.Close()) })
	require.Equal(t, http.StatusOK, response.StatusCode)
	require.Equal(t, "no-store", response.Header.Get("Cache-Control"))
	require.Equal(t, "no-cache", response.Header.Get("Pragma"))

	var body tokens.Response
	require.NoError(t, json.NewDecoder(response.Body).Decode(&body))
	require.Equal(t, oauth2.TokenTypeIDJAG, body.IssuedTokenType)
	require.Equal(t, "N_A", body.TokenType)
	require.Equal(t, "chat.read", body.Scope)
	require.Empty(t, body.RefreshToken)

	signed, err := jose.ParseSignedCompact(body.AccessToken, []jose.SignatureAlgorithm{jose.RS256})
	require.NoError(t, err)
	require.Equal(t, oauth2.JWTTypeIDJAG, signed.Signatures[0].Protected.ExtraHeaders[jose.HeaderType])
	payload, err := signed.Verify(&testKey.PublicKey)
	require.NoError(t, err)
	var claims tokens.IDJAGClaims
	require.NoError(t, json.Unmarshal(payload, &claims))
	require.Equal(t, "backend-client", claims.ClientID)
	require.Equal(t, idJAGAudience, claims.Audience)
	require.Equal(t, "https://api.chat.example/messages", claims.Resource)
	require.Equal(t, "chat.read", claims.Scope)
	require.Equal(t, jwtSubject(t, subjectToken), claims.Subject)
}

func TestIDJAGPolicyWithTokenExchangeDisabled(t *testing.T) {
	httpServer, server := newIDJAGTestServer(t, map[string]grants.IDJAGPolicy{
		"client_1": {AllowedAudiences: []string{idJAGAudience}},
	}, func(configuration *Config) {
		err := configuration.Storage.UpdateClient(t.Context(), "client_1", func(client storage.Client) (storage.Client, error) {
			client.GrantTypes = []string{oauth2.GrantTypeAuthorizationCode, oauth2.GrantTypeRefreshToken}
			return client, nil
		})
		require.NoError(t, err)
	})
	t.Cleanup(httpServer.Close)

	accessToken, _, err := server.issuer.SignAccessToken(t.Context(), tokens.Authorization{
		Client:      storage.Client{ID: "client_1"},
		Claims:      storage.Claims{UserID: "user"},
		Scopes:      []string{"openid"},
		ConnectorID: "mock",
	})
	require.NoError(t, err)
	require.Equal(t, signer.TypeAccessToken, tokenTyp(t, accessToken))

	values := idJAGRequest(signSubjectToken(t, server, "client_1", "mock", true))
	response := postToken(t, server, httpServer, values)
	require.Equal(t, http.StatusBadRequest, response.Code)
	var body map[string]any
	require.NoError(t, json.Unmarshal(response.Body.Bytes(), &body))
	require.Equal(t, oauth2.UnauthorizedClient, body["error"])
	require.NotContains(t, body, "access_token")
}
