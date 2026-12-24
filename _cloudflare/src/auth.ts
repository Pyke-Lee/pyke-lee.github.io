import type { MiddlewareHandler } from "hono";
import { createRemoteJWKSet, jwtVerify } from "jose";

export type AppEnv = {
  Bindings: Env & { DEV_ADMIN_EMAIL?: string };
  Variables: { email: string };
};

const keySets = new Map<string, ReturnType<typeof createRemoteJWKSet>>();

function keySetFor(teamDomain: string) {
  let keys = keySets.get(teamDomain);
  if (!keys) {
    keys = createRemoteJWKSet(new URL(`${teamDomain}/cdn-cgi/access/certs`));
    keySets.set(teamDomain, keys);
  }
  return keys;
}

/**
 * Cloudflare Access가 붙여 준 서명을 Worker에서도 한 번 더 확인합니다.
 * Access 설정이 빠지거나 다른 주소로 우회해 들어와도 관리 페이지는 열리지 않습니다.
 */
export const requireAdmin: MiddlewareHandler<AppEnv> = async (c, next) => {
  // Cloudflare를 거친 요청에는 항상 cf-ray가 있으므로, 이 분기는 내 PC에서만 동작합니다.
  if (c.env.DEV_ADMIN_EMAIL && !c.req.header("cf-ray")) {
    c.set("email", c.env.DEV_ADMIN_EMAIL);
    return next();
  }

  const teamDomain: string = c.env.ACCESS_TEAM_DOMAIN;
  const audience: string = c.env.ACCESS_AUD;
  const token = c.req.header("cf-access-jwt-assertion");
  if (!teamDomain || !audience || !token) return c.text("로그인이 필요합니다.", 403);

  try {
    const { payload } = await jwtVerify(token, keySetFor(teamDomain), { issuer: teamDomain, audience });
    c.set("email", String(payload.email ?? ""));
  } catch {
    return c.text("로그인이 만료되었거나 올바르지 않습니다.", 403);
  }
  return next();
};
