import { betterAuth } from "better-auth";
import { jwt } from "better-auth/plugins";
import { oauthProvider } from "@better-auth/oauth-provider";
import { Pool } from "pg";

function createAuth(baseURL: string, secret: string, connectionString: string, apiAudience: string) {
  return betterAuth({
    baseURL,
    basePath: "/api/better-auth",
    secret,
    database: new Pool({ connectionString, max: 2 }),
    emailAndPassword: { enabled: true, disableSignUp: true },
    disabledPaths: ["/token"],
    plugins: [
      jwt({
        disableSettingJwtHeader: true,
        jwks: { keyPairConfig: { alg: "RS256" } },
      }),
      oauthProvider({
        loginPage: "/sign-in",
        consentPage: "/consent",
        scopes: ["openid", "profile", "email", "offline_access"],
        accessTokenExpiresIn: 300,
        resources: [{
          identifier: apiAudience,
          name: "EnergyHub API",
          accessTokenTtl: 300,
          signingAlgorithm: "RS256",
        }],
        enforcePerClientResources: true,
        allowDynamicClientRegistration: false,
        allowUnauthenticatedClientRegistration: false,
      }),
    ],
  });
}

let auth: ReturnType<typeof createAuth> | undefined;

function handle(request: Request) {
  const { BETTER_AUTH_URL, BETTER_AUTH_SECRET, BETTER_AUTH_DATABASE_URL, BETTER_AUTH_API_AUDIENCE } = process.env;
  if (!BETTER_AUTH_URL || !BETTER_AUTH_SECRET || BETTER_AUTH_SECRET.length < 32 ||
      !BETTER_AUTH_DATABASE_URL || !BETTER_AUTH_API_AUDIENCE) {
    return new Response(null, { status: 404 });
  }

  auth ??= createAuth(BETTER_AUTH_URL, BETTER_AUTH_SECRET, BETTER_AUTH_DATABASE_URL, BETTER_AUTH_API_AUDIENCE);
  return auth.handler(request);
}

export { handle as GET, handle as POST };
