package server

import (
	"encoding/base64"
	"encoding/json"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"
	"time"

	"github.com/coreos/go-oidc/v3/oidc"
	"github.com/stretchr/testify/require"
	xoauth2 "golang.org/x/oauth2"

	"github.com/dexidp/dex/connector"
	"github.com/dexidp/dex/connector/mock"
	"github.com/dexidp/dex/server/connectors"
	"github.com/dexidp/dex/server/grants"
	"github.com/dexidp/dex/server/internal"
	"github.com/dexidp/dex/server/oauth2"
	"github.com/dexidp/dex/server/tokens"
	"github.com/dexidp/dex/storage"
)

// jwtGroups returns the groups claim of a signed token without verifying it.
func jwtGroups(t *testing.T, token string) []string {
	t.Helper()
	parts := strings.Split(token, ".")
	require.Len(t, parts, 3)
	payload, err := base64.RawURLEncoding.DecodeString(parts[1])
	require.NoError(t, err)
	var claims struct {
		Groups []string `json:"groups"`
	}
	require.NoError(t, json.Unmarshal(payload, &claims))
	return claims.Groups
}

// TestGroupsPrefixCodeAndRefresh logs in with the auth code flow and refreshes,
// with OIDCGroupsPrefix on. Every token carries the mock connector's group with
// the connector ID in front, once.
func TestGroupsPrefixCodeAndRefresh(t *testing.T) {
	ctx := t.Context()
	state := "state"

	httpServer, s := newTestServer(t, func(c *Config) {
		c.OIDCGroupsPrefix = true
	})
	defer httpServer.Close()

	p, err := oidc.NewProvider(ctx, httpServer.URL)
	require.NoError(t, err)

	var config *xoauth2.Config
	var token *xoauth2.Token
	client := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/callback" {
			http.Redirect(w, r, config.AuthCodeURL(state), http.StatusSeeOther)
			return
		}
		q := r.URL.Query()
		if errType := q.Get("error"); errType != "" {
			t.Errorf("got error from server %s: %s", errType, q.Get("error_description"))
			w.WriteHeader(http.StatusInternalServerError)
			return
		}
		tok, err := config.Exchange(ctx, q.Get("code"))
		if err != nil {
			t.Errorf("failed to exchange code for token: %v", err)
			return
		}
		token = tok
		w.WriteHeader(http.StatusOK)
	}))
	defer client.Close()

	redirectURL := client.URL + "/callback"
	require.NoError(t, s.storage.CreateClient(ctx, storage.Client{
		ID:           "testclient",
		Secret:       "testclientsecret",
		RedirectURIs: []string{redirectURL},
	}))
	config = &xoauth2.Config{
		ClientID:     "testclient",
		ClientSecret: "testclientsecret",
		Endpoint:     p.Endpoint(),
		Scopes:       []string{oidc.ScopeOpenID, "groups", "offline_access"},
		RedirectURL:  redirectURL,
	}

	resp, err := http.Get(client.URL + "/login")
	require.NoError(t, err)
	resp.Body.Close()
	require.NotNil(t, token, "login did not return a token")

	want := []string{"mock:authors"}
	require.Equal(t, want, jwtGroups(t, token.AccessToken), "access token after login")
	require.Equal(t, want, jwtGroups(t, token.Extra("id_token").(string)), "ID token after login")

	expired := &xoauth2.Token{RefreshToken: token.RefreshToken, Expiry: time.Now().Add(-time.Hour)}
	token, err = config.TokenSource(ctx, expired).Token()
	require.NoError(t, err)
	require.Equal(t, want, jwtGroups(t, token.AccessToken), "access token after refresh")
	require.Equal(t, want, jwtGroups(t, token.Extra("id_token").(string)), "ID token after refresh")

	// The stored refresh token keeps the groups without the prefix, so the next
	// refresh does not prefix them twice.
	var rt internal.RefreshToken
	require.NoError(t, internal.Unmarshal(token.RefreshToken, &rt))
	stored, err := s.storage.GetRefresh(ctx, rt.RefreshId)
	require.NoError(t, err)
	require.Equal(t, []string{"authors"}, stored.Claims.Groups)
}

// TestGroupsPrefixTokenExchange exchanges a token whose issuer asserts another
// connector's group and a built-in Kubernetes one. Both get the prefix of the
// connector that returned them, unless that connector is configured without it.
func TestGroupsPrefixTokenExchange(t *testing.T) {
	ConnectorsConfig["assertedGroups"] = func() connectors.ConnectorConfig { return assertedGroupsConfig{} }
	t.Cleanup(func() { delete(ConnectorsConfig, "assertedGroups") })

	asserted := []string{"giantswarm-ad:admins", "system:masters"}
	prefixed := []string{"customer:giantswarm-ad:admins", "customer:system:masters"}

	for _, tc := range []struct {
		name          string
		prefix        bool
		withoutPrefix map[string]bool
		want          []string
	}{
		{name: "prefix off", want: asserted},
		{name: "prefix on", prefix: true, want: prefixed},
		{name: "connector without prefix", prefix: true, withoutPrefix: map[string]bool{"customer": true}, want: asserted},
		{name: "another connector without prefix", prefix: true, withoutPrefix: map[string]bool{"hub": true}, want: prefixed},
	} {
		for _, tokenType := range []string{oauth2.TokenTypeID, oauth2.TokenTypeAccess} {
			t.Run(tc.name+"/"+tokenType, func(t *testing.T) {
				httpServer, s := newTestServer(t, func(c *Config) {
					c.OIDCGroupsPrefix = tc.prefix
					c.TokenExchangeWithoutGroupsPrefix = tc.withoutPrefix
					require.NoError(t, c.Storage.CreateClient(t.Context(), storage.Client{ID: "client_1", Secret: "secret_1"}))
					require.NoError(t, c.Storage.CreateConnector(t.Context(), storage.Connector{
						ID: "customer", Type: "assertedGroups", Name: "Customer", ResourceVersion: "1",
					}))
				})
				defer httpServer.Close()

				require.Equal(t, tc.want, jwtGroups(t, exchangeToken(t, s, httpServer, "customer", tokenType)))
			})
		}
	}
}

// TestGroupsPrefixTokenExchangeIDJAG: an ID-JAG requested with an exchanged ID
// token as its subject carries the prefixed groups of that token.
func TestGroupsPrefixTokenExchangeIDJAG(t *testing.T) {
	httpServer, s := newIDJAGTestServer(t, map[string]grants.IDJAGPolicy{
		"client_1": {
			AllowedAudiences: []string{"https://resource.example.com"},
			AudienceClaims:   map[string][]string{"https://resource.example.com": {"groups"}},
		},
	}, func(c *Config) { c.OIDCGroupsPrefix = true })
	defer httpServer.Close()

	req := idJAGRequest(exchangeToken(t, s, httpServer, "mock", oauth2.TokenTypeID))
	req.Set("audience", "https://resource.example.com")
	rr := postToken(t, s, httpServer, req)
	require.Equal(t, http.StatusOK, rr.Code, rr.Body.String())

	var res tokens.Response
	require.NoError(t, json.NewDecoder(rr.Result().Body).Decode(&res))
	require.Equal(t, []string{"mock:authors"}, jwtGroups(t, res.AccessToken))
}

// exchangeToken exchanges a token through connectorID as client_1.
func exchangeToken(t *testing.T, s *Server, httpServer *httptest.Server, connectorID, requestedType string) string {
	t.Helper()
	rr := postToken(t, s, httpServer, url.Values{
		"grant_type":           {oauth2.GrantTypeTokenExchange},
		"connector_id":         {connectorID},
		"scope":                {"openid groups"},
		"requested_token_type": {requestedType},
		"subject_token_type":   {oauth2.TokenTypeID},
		"subject_token":        {"foobar"},
		"client_id":            {"client_1"},
		"client_secret":        {"secret_1"},
	})
	require.Equal(t, http.StatusOK, rr.Code, rr.Body.String())

	var res tokens.Response
	require.NoError(t, json.NewDecoder(rr.Result().Body).Decode(&res))
	return res.AccessToken
}

// assertedGroupsConfig opens a connector whose issuer asserts groups outside
// its own namespace.
type assertedGroupsConfig struct{}

func (assertedGroupsConfig) Open(_ string, logger *slog.Logger) (connector.Connector, error) {
	return &mock.Callback{
		Identity: connector.Identity{UserID: "1", Username: "jane", Groups: []string{"giantswarm-ad:admins", "system:masters"}},
		Logger:   logger,
	}, nil
}
