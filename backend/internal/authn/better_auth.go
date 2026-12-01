package authn

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/url"
	"strings"

	"github.com/coreos/go-oidc/v3/oidc"

	"energyhub-universal/backend/internal/authz"
)

var (
	ErrInvalidBetterAuthConfig       = errors.New("invalid Better Auth configuration")
	ErrInvalidBetterAuthToken        = errors.New("invalid Better Auth access token")
	ErrInvalidBetterAuthPrincipal    = errors.New("invalid Better Auth principal")
	ErrBetterAuthVerifierUnavailable = errors.New("Better Auth verifier unavailable")
)

type BetterAuthConfig struct {
	Issuer   string
	Audience string
}

func LoadBetterAuthConfig(getenv func(string) string) (BetterAuthConfig, error) {
	if getenv == nil {
		return BetterAuthConfig{}, ErrInvalidBetterAuthConfig
	}
	config := BetterAuthConfig{
		Issuer:   strings.TrimSpace(getenv("BETTER_AUTH_ISSUER")),
		Audience: strings.TrimSpace(getenv("BETTER_AUTH_AUDIENCE")),
	}
	if err := config.Validate(); err != nil {
		return BetterAuthConfig{}, err
	}
	return config, nil
}

func (c BetterAuthConfig) Validate() error {
	issuer, err := url.Parse(c.Issuer)
	secureTransport := err == nil && issuer.Scheme == "https"
	loopbackHTTP := err == nil && issuer.Scheme == "http" && isLoopbackIP(issuer.Hostname())
	if err != nil || (!secureTransport && !loopbackHTTP) || issuer.Host == "" ||
		issuer.User != nil || issuer.RawQuery != "" || issuer.Fragment != "" {
		return fmt.Errorf("%w: issuer must be HTTPS, or literal loopback HTTP for local development, without credentials, query, or fragment", ErrInvalidBetterAuthConfig)
	}
	if c.Audience == "" || strings.ContainsAny(c.Audience, " \t\r\n") {
		return fmt.Errorf("%w: audience must be non-empty and contain no whitespace", ErrInvalidBetterAuthConfig)
	}
	return nil
}

func (c BetterAuthConfig) UsesLoopbackHTTPIssuer() bool {
	issuer, err := url.Parse(c.Issuer)
	if err != nil || issuer.Host == "" {
		return false
	}
	return issuer.Scheme == "http" && isLoopbackIP(issuer.Hostname())
}

type BetterAuthVerifier struct {
	verifier oidcTokenVerifier
}

// NewBetterAuthVerifier discovers the configured issuer's JWKS and permits
// only RS256. The API accepts OAuth access tokens, not OIDC ID tokens.
func NewBetterAuthVerifier(ctx context.Context, config BetterAuthConfig, client *http.Client) (*BetterAuthVerifier, error) {
	if err := config.Validate(); err != nil {
		return nil, err
	}
	if ctx == nil {
		return nil, fmt.Errorf("%w: context is nil", ErrInvalidBetterAuthConfig)
	}
	if client == nil {
		client = &http.Client{Timeout: defaultHTTPTimeout}
	} else if client.Timeout == 0 {
		cloned := *client
		cloned.Timeout = defaultHTTPTimeout
		client = &cloned
	}
	discoveryContext, cancel := context.WithTimeout(ctx, discoveryTimeout)
	defer cancel()
	provider, err := oidc.NewProvider(oidc.ClientContext(discoveryContext, client), config.Issuer)
	if err != nil {
		return nil, fmt.Errorf("%w: provider discovery failed: %v", ErrInvalidBetterAuthConfig, err)
	}
	return &BetterAuthVerifier{
		verifier: provider.Verifier(&oidc.Config{
			ClientID:             config.Audience,
			SupportedSigningAlgs: []string{"RS256"},
		}),
	}, nil
}

func (v *BetterAuthVerifier) Verify(ctx context.Context, rawToken string) (authz.Principal, error) {
	if v == nil || v.verifier == nil {
		return authz.Principal{}, ErrBetterAuthVerifierUnavailable
	}
	if ctx == nil {
		return authz.Principal{}, ErrInvalidBetterAuthToken
	}
	if err := validateBetterAuthAccessTokenHeader(rawToken); err != nil {
		return authz.Principal{}, err
	}
	idToken, err := v.verifier.Verify(ctx, rawToken)
	if err != nil {
		return authz.Principal{}, fmt.Errorf("%w: token verification failed", ErrInvalidBetterAuthToken)
	}
	subject := strings.TrimSpace(idToken.Subject)
	if subject == "" {
		return authz.Principal{}, ErrInvalidBetterAuthPrincipal
	}
	return authz.Principal{Subject: subject}, nil
}

func validateBetterAuthAccessTokenHeader(token string) error {
	parts := strings.Split(token, ".")
	if len(parts) != 3 || parts[0] == "" {
		return ErrInvalidBetterAuthToken
	}
	headerBytes, err := base64.RawURLEncoding.DecodeString(parts[0])
	if err != nil {
		return ErrInvalidBetterAuthToken
	}
	var header struct {
		Algorithm string `json:"alg"`
		Type      string `json:"typ"`
	}
	if err := json.Unmarshal(headerBytes, &header); err != nil || header.Algorithm != "RS256" || header.Type != "at+jwt" {
		return ErrInvalidBetterAuthToken
	}
	return nil
}
