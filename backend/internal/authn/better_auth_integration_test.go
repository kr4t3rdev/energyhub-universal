package authn

import (
	"context"
	"crypto/rand"
	"crypto/rsa"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	jose "github.com/go-jose/go-jose/v4"
)

const betterAuthTestAudience = "https://api.energyhub.local"

func newBetterAuthTestIssuer(t *testing.T) (*httptest.Server, func(string, string, time.Time, string) string) {
	t.Helper()
	privateKey, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}
	var server *httptest.Server
	handler := http.HandlerFunc(func(writer http.ResponseWriter, request *http.Request) {
		switch request.URL.Path {
		case "/.well-known/openid-configuration":
			writer.Header().Set("Content-Type", "application/json")
			_ = json.NewEncoder(writer).Encode(map[string]any{
				"issuer":   server.URL,
				"jwks_uri": server.URL + "/jwks",
			})
		case "/jwks":
			writer.Header().Set("Content-Type", "application/json")
			_ = json.NewEncoder(writer).Encode(jose.JSONWebKeySet{Keys: []jose.JSONWebKey{{
				Key:       privateKey.Public(),
				KeyID:     "better-auth-test-key",
				Algorithm: string(jose.RS256),
				Use:       "sig",
			}}})
		default:
			http.NotFound(writer, request)
		}
	})
	server = httptest.NewTLSServer(handler)
	t.Cleanup(server.Close)

	issue := func(issuer, audience string, expiresAt time.Time, tokenType string) string {
		signer, err := jose.NewSigner(
			jose.SigningKey{Algorithm: jose.RS256, Key: privateKey},
			(&jose.SignerOptions{}).WithType(jose.ContentType(tokenType)).WithHeader("kid", "better-auth-test-key"),
		)
		if err != nil {
			t.Fatal(err)
		}
		now := time.Now()
		claims, err := json.Marshal(map[string]any{
			"iss": issuer,
			"sub": "better-auth|user-1",
			"aud": audience,
			"iat": now.Unix(),
			"exp": expiresAt.Unix(),
		})
		if err != nil {
			t.Fatal(err)
		}
		token, err := signer.Sign(claims)
		if err != nil {
			t.Fatal(err)
		}
		raw, err := token.CompactSerialize()
		if err != nil {
			t.Fatal(err)
		}
		return raw
	}
	return server, issue
}

func TestBetterAuthVerifierChecksSignatureIssuerAudienceExpiryAndAccessType(t *testing.T) {
	server, issue := newBetterAuthTestIssuer(t)
	config := BetterAuthConfig{Issuer: server.URL, Audience: betterAuthTestAudience}
	verifier, err := NewBetterAuthVerifier(context.Background(), config, server.Client())
	if err != nil {
		t.Fatal(err)
	}

	valid := issue(server.URL, betterAuthTestAudience, time.Now().Add(time.Minute), "at+jwt")
	principal, err := verifier.Verify(context.Background(), valid)
	if err != nil {
		t.Fatal(err)
	}
	if principal.Subject != "better-auth|user-1" {
		t.Fatalf("subject = %q, want better-auth|user-1", principal.Subject)
	}

	tests := []struct {
		name  string
		token string
	}{
		{name: "wrong issuer", token: issue("https://other-issuer.local", betterAuthTestAudience, time.Now().Add(time.Minute), "at+jwt")},
		{name: "wrong audience", token: issue(server.URL, "https://api.other.local", time.Now().Add(time.Minute), "at+jwt")},
		{name: "expired", token: issue(server.URL, betterAuthTestAudience, time.Now().Add(-time.Minute), "at+jwt")},
		{name: "identity token", token: issue(server.URL, betterAuthTestAudience, time.Now().Add(time.Minute), "JWT")},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if _, err := verifier.Verify(context.Background(), test.token); err == nil {
				t.Fatal("Verify() accepted invalid token")
			}
		})
	}
}
