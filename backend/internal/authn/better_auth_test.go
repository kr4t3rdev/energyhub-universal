package authn

import (
	"context"
	"encoding/base64"
	"errors"
	"strings"
	"testing"

	"github.com/coreos/go-oidc/v3/oidc"
)

func TestBetterAuthVerifierRequiresJWTAccessTokenType(t *testing.T) {
	tests := []struct {
		name string
		typ  string
		want bool
	}{
		{name: "access token", typ: "at+jwt", want: true},
		{name: "identity token", typ: "JWT"},
		{name: "missing type"},
		{name: "unsupported type", typ: "application/jwt"},
	}

	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			verifier := &BetterAuthVerifier{
				verifier: &fakeOIDCTokenVerifier{token: &oidc.IDToken{Subject: "better-auth|user-1"}},
			}
			principal, err := verifier.Verify(context.Background(), tokenWithType(test.typ))
			if test.want {
				if err != nil || principal.Subject != "better-auth|user-1" {
					t.Fatalf("Verify() = (%#v, %v), want verified subject", principal, err)
				}
				return
			}
			if !errors.Is(err, ErrInvalidBetterAuthToken) {
				t.Fatalf("Verify() error = %v, want ErrInvalidBetterAuthToken", err)
			}
		})
	}
}

func TestBetterAuthVerifierHidesOIDCVerificationErrors(t *testing.T) {
	verifier := &BetterAuthVerifier{
		verifier: &fakeOIDCTokenVerifier{err: errors.New("private key and token details")},
	}
	_, err := verifier.Verify(context.Background(), tokenWithType("at+jwt"))
	if !errors.Is(err, ErrInvalidBetterAuthToken) {
		t.Fatalf("Verify() error = %v, want ErrInvalidBetterAuthToken", err)
	}
	if strings.Contains(err.Error(), "private key") {
		t.Fatal("OIDC verification details leaked")
	}
}

func TestBetterAuthVerifierRejectsUnavailableVerifierAndMissingSubject(t *testing.T) {
	var unavailable *BetterAuthVerifier
	if _, err := unavailable.Verify(context.Background(), tokenWithType("at+jwt")); !errors.Is(err, ErrBetterAuthVerifierUnavailable) {
		t.Fatalf("unavailable verifier error = %v", err)
	}

	verifier := &BetterAuthVerifier{verifier: &fakeOIDCTokenVerifier{token: &oidc.IDToken{}}}
	if _, err := verifier.Verify(context.Background(), tokenWithType("at+jwt")); !errors.Is(err, ErrInvalidBetterAuthPrincipal) {
		t.Fatalf("missing subject error = %v", err)
	}
}

func TestBetterAuthConfigRequiresSecureIssuerExceptLiteralLoopback(t *testing.T) {
	valid := []string{
		"https://auth.energyhub.example",
		"http://127.0.0.1:3000",
		"http://[::1]:3000",
	}
	for _, issuer := range valid {
		t.Run("valid "+issuer, func(t *testing.T) {
			config := BetterAuthConfig{Issuer: issuer, Audience: "https://api.energyhub.example"}
			if err := config.Validate(); err != nil {
				t.Fatalf("Validate() error = %v", err)
			}
		})
	}
	invalid := []string{
		"",
		"http://auth.energyhub.example",
		"http://localhost:3000",
		"https://user:pass@auth.energyhub.example",
		"https://auth.energyhub.example?tenant=one",
		"https://auth.energyhub.example/#fragment",
	}
	for _, issuer := range invalid {
		t.Run("invalid "+issuer, func(t *testing.T) {
			config := BetterAuthConfig{Issuer: issuer, Audience: "https://api.energyhub.example"}
			if err := config.Validate(); !errors.Is(err, ErrInvalidBetterAuthConfig) {
				t.Fatalf("Validate() error = %v, want ErrInvalidBetterAuthConfig", err)
			}
		})
	}
}

func TestBetterAuthConfigRequiresAudience(t *testing.T) {
	config := BetterAuthConfig{Issuer: "https://auth.energyhub.example"}
	if err := config.Validate(); !errors.Is(err, ErrInvalidBetterAuthConfig) {
		t.Fatalf("Validate() error = %v, want ErrInvalidBetterAuthConfig", err)
	}
}

func TestBetterAuthConfigDetectsLoopbackDevelopmentIssuer(t *testing.T) {
	if !(BetterAuthConfig{Issuer: "http://127.0.0.1:3000"}).UsesLoopbackHTTPIssuer() {
		t.Fatal("loopback issuer was not detected")
	}
	if (BetterAuthConfig{Issuer: "https://auth.energyhub.example"}).UsesLoopbackHTTPIssuer() {
		t.Fatal("HTTPS issuer reported as loopback HTTP")
	}
}

func tokenWithType(typ string) string {
	header := `{"alg":"RS256"`
	if typ != "" {
		header += `,"typ":"` + typ + `"`
	}
	header += `}`
	return base64.RawURLEncoding.EncodeToString([]byte(header)) + ".payload.signature"
}
