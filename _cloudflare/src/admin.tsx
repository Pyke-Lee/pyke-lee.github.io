import { type Context, Hono } from "hono";
import { bodyLimit } from "hono/body-limit";
import { type AppEnv, requireAdmin } from "./auth.ts";
import { HOME_PATH, parsePath } from "./categories.ts";
import { type PageInput, createPage, deletePage, findForEdit, listPages, updatePage } from "./db.ts";
import { SourceError, composeSource, renderSource } from "./markdown.ts";
import { MAX_UPLOAD_BYTES, saveUpload } from "./media.ts";
import { type AdminContext, AdminEditor, AdminList } from "./views/admin.tsx";
import { HomePage } from "./views/home.tsx";
import { ProjectPage } from "./views/project.tsx";

export const admin = new Hono<AppEnv>();

admin.use(requireAdmin);
admin.use(async (c, next) => {
  // 다른 사이트는 이 헤더를 붙일 수 없으므로, 로그인된 브라우저를 이용한 위조 요청을 막습니다.
  if (c.req.method !== "GET" && c.req.header("x-admin") !== "1") return c.json({ error: "잘못된 요청입니다." }, 403);
  await next();
  c.header("cache-control", "no-store");
  c.header("x-frame-options", "DENY");
});

admin.onError((error, c) => {
  if (error instanceof SourceError) return c.json({ error: error.message }, 400);
  if (/UNIQUE constraint failed/.test(error.message)) {
    return c.json({ error: "같은 주소를 쓰는 프로젝트가 이미 있습니다." }, 409);
  }
  console.error(error);
  return c.json({ error: "서버에서 오류가 발생했습니다. 잠시 뒤 다시 시도해 주세요." }, 500);
});

const contextOf = (c: Context<AppEnv>): AdminContext => ({
  email: c.var.email,
  siteUrl: c.env.ADMIN_HOST ? c.env.SITE_URL : "/",
});

admin.get("/", async (c) => c.html(<AdminList pages={await listPages(c.env.DB, false)} admin={contextOf(c)} />));
admin.get("/new", async (c) => c.html(<AdminEditor pages={await listPages(c.env.DB, false)} admin={contextOf(c)} />));
admin.get("/edit/:id{[0-9]+}", async (c) => {
  const [page, pages] = await Promise.all([
    findForEdit(c.env.DB, Number(c.req.param("id"))),
    listPages(c.env.DB, false),
  ]);
  return page ? c.html(<AdminEditor page={page} pages={pages} admin={contextOf(c)} />) : c.notFound();
});

const readSource = (input: Record<string, unknown>) =>
  composeSource((input.meta ?? {}) as Record<string, unknown>, String(input.body ?? ""));

function readPage(body: Record<string, unknown>): PageInput {
  const path = String(body.path ?? "");
  const sort = Number(body.sort);
  if (path !== HOME_PATH && !parsePath(path)) throw new SourceError("주소는 영문 소문자, 숫자, -, _ 만 쓸 수 있습니다.");
  if (!Number.isInteger(sort)) throw new SourceError("순서는 정수로 적어 주세요.");
  const source = readSource(body);
  return { path, sort, source, published: body.published === true, ...renderSource(source) };
}

admin.post("/api/pages", async (c) => {
  const page = readPage(await c.req.json<Record<string, unknown>>());
  if (page.path === HOME_PATH) throw new SourceError("홈은 새로 만들 수 없습니다.");
  return c.json(await createPage(c.env.DB, page), 201);
});

admin.put("/api/pages/:id{[0-9]+}", async (c) => {
  const id = Number(c.req.param("id"));
  const body = await c.req.json<Record<string, unknown>>();
  const page = readPage(body);
  const current = await findForEdit(c.env.DB, id);
  if (!current) return c.json({ error: "이미 삭제된 프로젝트입니다." }, 404);
  if ((current.path === HOME_PATH) !== (page.path === HOME_PATH)) throw new SourceError("홈의 주소는 바꿀 수 없습니다.");
  const version = await updatePage(c.env.DB, id, Number(body.version), page);
  if (version === null) {
    return c.json({ error: "다른 창에서 먼저 저장했습니다. 내용을 복사해 둔 뒤 새로고침해 주세요." }, 409);
  }
  return c.json({ id, version });
});

admin.delete("/api/pages/:id{[0-9]+}", async (c) => {
  const deleted = await deletePage(c.env.DB, Number(c.req.param("id")));
  return deleted ? c.json({ ok: true }) : c.json({ error: "삭제할 수 없습니다." }, 404);
});

admin.post("/api/preview", async (c) => {
  const body = await c.req.json<Record<string, unknown>>();
  const { meta, html } = renderSource(readSource(body));
  const pages = await listPages(c.env.DB, true);
  if (body.path === HOME_PATH) return c.html(<HomePage profile={meta} pages={pages} />);
  return c.html(<ProjectPage path={String(body.path)} meta={meta} html={html} pages={pages} preview />);
});

admin.post(
  "/api/media",
  bodyLimit({
    maxSize: MAX_UPLOAD_BYTES,
    onError: (c) => c.json({ error: "파일은 25MB까지 올릴 수 있습니다." }, 413),
  }),
  async (c) => {
    const { file } = await c.req.parseBody();
    if (!(file instanceof File)) return c.json({ error: "파일이 없습니다." }, 400);
    const url = await saveUpload(c.env.MEDIA, file);
    return url ? c.json({ url }, 201) : c.json({ error: "PNG, JPG, WebP, GIF, AVIF, PDF만 올릴 수 있습니다." }, 415);
  },
);
