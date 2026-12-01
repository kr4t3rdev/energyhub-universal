import { afterEach, expect, it, vi } from "vitest";
import { GET } from "./route";

afterEach(() => vi.unstubAllEnvs());

it("keeps the pilot unavailable without a dedicated database", async () => {
  vi.stubEnv("BETTER_AUTH_URL", "http://localhost:3000");
  vi.stubEnv("BETTER_AUTH_SECRET", "local-test-secret-not-used-outside-tests");
  vi.stubEnv("BETTER_AUTH_DATABASE_URL", "");
  vi.stubEnv("BETTER_AUTH_API_AUDIENCE", "https://api.energyhub.local");
  const response = await GET(new Request("http://localhost:3000/api/better-auth/jwks"));
  expect(response.status).toBe(404);
});

it("keeps the pilot unavailable without an API resource audience", async () => {
  vi.stubEnv("BETTER_AUTH_URL", "http://localhost:3000");
  vi.stubEnv("BETTER_AUTH_SECRET", "local-test-secret-not-used-outside-tests");
  vi.stubEnv("BETTER_AUTH_DATABASE_URL", "postgres://localhost/unused");
  vi.stubEnv("BETTER_AUTH_API_AUDIENCE", "");
  const response = await GET(new Request("http://localhost:3000/api/better-auth/jwks"));
  expect(response.status).toBe(404);
});
