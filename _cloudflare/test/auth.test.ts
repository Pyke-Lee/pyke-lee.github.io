import { SignJWT, exportJWK, generateKeyPair } from "jose";
import { beforeAll, describe, expect, it, vi } from "vitest";
import app from "../src/index.tsx";

const TEAM = "https://example.cloudflareaccess.com";
const DB = { prepare: () => ({ all: async () => ({ results: [] }) }) };
const access = { DB, ACCESS_TEAM_DOMAIN: TEAM, ACCESS_AUD: "aud" };

let sign: (claims: { iss?: string; aud?: string; exp?: string }) => Promise<string>;

beforeAll(async () => {
  const { publicKey, privateKey } = await generateKeyPair("RS256");
  const jwk = { ...(await exportJWK(publicKey)), kid: "k", alg: "RS256" };
  vi.stubGlobal("fetch", async () => Response.json({ keys: [jwk] }));
  sign = ({ iss = TEAM, aud = "aud", exp = "1h" }) =>
    new SignJWT({ email: "me@example.com" })
      .setProtectedHeader({ alg: "RS256", kid: "k" })
      .setIssuer(iss).setAudience(aud).setIssuedAt().setExpirationTime(exp)
      .sign(privateKey);
});

const open = (env: object, headers: Record<string, string> = {}, path = "/admin/", method = "GET") =>
  app.request(path, { method, headers }, env);

describe("관리 페이지 접근", () => {
  it("올바른 서명이면 열린다", async () => {
    const response = await open(access, { "cf-access-jwt-assertion": await sign({}) });
    expect(response.status).toBe(200);
    expect(await response.text()).toContain("me@example.com");
  });

  it.each([
    ["다른 앱의 서명", { aud: "other" }],
    ["다른 팀의 서명", { iss: "https://evil.cloudflareaccess.com" }],
    ["만료된 서명", { exp: "-1h" }],
  ])("%s은 거부한다", async (_, claims) => {
    expect((await open(access, { "cf-access-jwt-assertion": await sign(claims) })).status).toBe(403);
  });

  it("로그인이 없거나 Access 설정이 비어 있으면 거부한다", async () => {
    expect((await open(access)).status).toBe(403);
    const token = await sign({});
    expect((await open({ DB, ACCESS_TEAM_DOMAIN: "", ACCESS_AUD: "" }, { "cf-access-jwt-assertion": token })).status).toBe(403);
  });

  it("내 PC용 로그인은 Cloudflare를 거친 요청에서 동작하지 않는다", async () => {
    const env = { ...access, DEV_ADMIN_EMAIL: "local@example.com" };
    expect((await open(env)).status).toBe(200);
    expect((await open(env, { "cf-ray": "1" })).status).toBe(403);
  });

  it("x-admin 헤더가 없는 변경 요청은 거부한다", async () => {
    const headers = { "cf-access-jwt-assertion": await sign({}) };
    expect((await open(access, headers, "/admin/api/pages/1", "DELETE")).status).toBe(403);
  });
});

describe("관리 페이지 주소 분리", () => {
  const env = { ...access, ADMIN_HOST: "admin.pyke.kr", SITE_URL: "https://pyke.kr/" };

  it("사이트 주소에서는 로그인해도 관리 페이지가 없다", async () => {
    const headers = { "cf-access-jwt-assertion": await sign({}) };
    expect((await open(env, headers, "https://pyke.kr/admin/")).status).toBe(404);
    expect((await open(env, headers, "https://pyke.kr/admin")).status).toBe(404);
    expect((await open(env, headers, "https://pyke.kr/")).status).toBe(200);
  });

  it.each(["/unity/?a=1", "/admin/"])("www 주소는 pyke.kr로 넘긴다: %s", async (path) => {
    const response = await open(env, {}, `https://www.pyke.kr${path}`);
    expect(response.status).toBe(301);
    expect(response.headers.get("location")).toBe(`https://pyke.kr${path}`);
  });

  it("관리 주소로 들어가면 관리 페이지가 열리고 로그인은 그대로 필요하다", async () => {
    expect((await open(env, {}, "https://admin.pyke.kr/")).headers.get("location")).toBe("/admin/");
    expect((await open(env, {}, "https://admin.pyke.kr/admin/")).status).toBe(403);
    const response = await open(env, { "cf-access-jwt-assertion": await sign({}) }, "https://admin.pyke.kr/admin/");
    expect(response.status).toBe(200);
    expect(await response.text()).toContain('href="https://pyke.kr/"');
  });
});
