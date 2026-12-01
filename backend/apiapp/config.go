package apiapp

import (
	"errors"
	"fmt"
	"net/url"
	"strings"

	"energyhub-universal/backend/internal/authn"
)

var (
	ErrIncompleteAuthConfig     = errors.New("authentication configuration is incomplete")
	ErrIncompleteDatabaseConfig = errors.New("database configuration is incomplete")
)

type Config struct {
	AuthProvider      string
	Auth              authn.Auth0Config
	BetterAuth        authn.BetterAuthConfig
	DatabaseURL       string
	CORSAllowedOrigin string
}

func (c Config) AuthenticationEnabled() bool {
	switch c.AuthProvider {
	case "auth0":
		return c.Auth.Issuer != "" && c.Auth.Audience != ""
	case "better-auth":
		return c.BetterAuth.Issuer != "" && c.BetterAuth.Audience != ""
	default:
		return false
	}
}

// LoadConfig requires authentication and the database to be configured
// together. A partial deployment must not expose database-backed routes.
func LoadConfig(getenv func(string) string) (Config, error) {
	if getenv == nil {
		return Config{}, errors.New("environment reader is required")
	}

	issuer := strings.TrimSpace(getenv("AUTH0_ISSUER"))
	audience := strings.TrimSpace(getenv("AUTH0_AUDIENCE"))
	betterAuthIssuer := strings.TrimSpace(getenv("BETTER_AUTH_ISSUER"))
	betterAuthAudience := strings.TrimSpace(getenv("BETTER_AUTH_AUDIENCE"))
	authProvider := strings.TrimSpace(getenv("AUTH_PROVIDER"))
	databaseURL := strings.TrimSpace(getenv("DATABASE_URL"))
	corsAllowedOrigin := strings.TrimSpace(getenv("CORS_ALLOWED_ORIGIN"))
	if corsAllowedOrigin != "" {
		if err := validateCORSOrigin(corsAllowedOrigin); err != nil {
			return Config{}, err
		}
	}

	auth0Configured := issuer != "" || audience != ""
	betterAuthConfigured := betterAuthIssuer != "" || betterAuthAudience != ""
	if auth0Configured && (issuer == "" || audience == "") {
		return Config{}, fmt.Errorf("%w: set both AUTH0_ISSUER and AUTH0_AUDIENCE", ErrIncompleteAuthConfig)
	}
	if betterAuthConfigured && (betterAuthIssuer == "" || betterAuthAudience == "") {
		return Config{}, fmt.Errorf("%w: set both BETTER_AUTH_ISSUER and BETTER_AUTH_AUDIENCE", ErrIncompleteAuthConfig)
	}
	var auth0 authn.Auth0Config
	if auth0Configured {
		auth0 = authn.Auth0Config{Issuer: issuer, Audience: audience}
		if err := auth0.Validate(); err != nil {
			return Config{}, err
		}
	}
	var betterAuth authn.BetterAuthConfig
	if betterAuthConfigured {
		betterAuth = authn.BetterAuthConfig{Issuer: betterAuthIssuer, Audience: betterAuthAudience}
		if err := betterAuth.Validate(); err != nil {
			return Config{}, err
		}
	}

	if authProvider == "" && auth0Configured {
		authProvider = "auth0"
	}
	if authProvider == "" && !betterAuthConfigured {
		if databaseURL != "" {
			return Config{}, fmt.Errorf("%w: configure AUTH_PROVIDER and issuer/audience to enable the database", ErrIncompleteAuthConfig)
		}
		return Config{CORSAllowedOrigin: corsAllowedOrigin}, nil
	}
	switch authProvider {
	case "auth0":
		if !auth0Configured {
			return Config{}, fmt.Errorf("%w: AUTH_PROVIDER=auth0 requires AUTH0_ISSUER and AUTH0_AUDIENCE", ErrIncompleteAuthConfig)
		}
	case "better-auth":
		if !betterAuthConfigured {
			return Config{}, fmt.Errorf("%w: AUTH_PROVIDER=better-auth requires BETTER_AUTH_ISSUER and BETTER_AUTH_AUDIENCE", ErrIncompleteAuthConfig)
		}
	case "":
		return Config{}, fmt.Errorf("%w: set AUTH_PROVIDER to auth0 or better-auth", ErrIncompleteAuthConfig)
	default:
		return Config{}, fmt.Errorf("%w: AUTH_PROVIDER must be auth0 or better-auth", ErrIncompleteAuthConfig)
	}
	if databaseURL == "" {
		return Config{}, fmt.Errorf("%w: set DATABASE_URL to read memberships", ErrIncompleteDatabaseConfig)
	}

	return Config{
		AuthProvider:      authProvider,
		Auth:              auth0,
		BetterAuth:        betterAuth,
		DatabaseURL:       databaseURL,
		CORSAllowedOrigin: corsAllowedOrigin,
	}, nil
}

func validateCORSOrigin(origin string) error {
	parsed, err := url.Parse(origin)
	if err != nil || parsed == nil || parsed.Opaque != "" || parsed.User != nil || parsed.Hostname() == "" || parsed.RawQuery != "" || parsed.Fragment != "" || parsed.Path != "" {
		return errors.New("CORS_ALLOWED_ORIGIN must be an HTTP(S) origin without a path")
	}
	if parsed.Scheme != "https" && parsed.Scheme != "http" {
		return errors.New("CORS_ALLOWED_ORIGIN must be an HTTP(S) origin without a path")
	}
	if parsed.Host == "" || strings.ContainsAny(parsed.Host, " \t\r\n") {
		return errors.New("CORS_ALLOWED_ORIGIN must be an HTTP(S) origin without a path")
	}
	return nil
}
