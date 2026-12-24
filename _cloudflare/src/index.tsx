import { Hono } from "hono";
import { etag } from "hono/etag";
import { admin } from "./admin.tsx";
import type { AppEnv } from "./auth.ts";
import { HOME_PATH, parsePath } from "./categories.ts";
import { findHtml, listPages } from "./db.ts";
import { serveMedia } from "./media.ts";
import { HomePage } from "./views/home.tsx";
import { Layout } from "./views/layout.tsx";
import { ProjectPage } from "./views/project.tsx";

const app = new Hono<AppEnv>();

// www로 들어오면 www를 뺀 주소로 넘깁니다.
app.use(async (c, next) => {
  const url = new URL(c.req.url);
  if (!url.hostname.startsWith("www.")) return next();
  return c.redirect(`https://${url.hostname.slice(4)}${url.pathname}${url.search}`, 301);
});

// ADMIN_HOST를 정하면 관리 페이지는 그 주소에서만 열립니다. 비어 있으면 어느 주소에서든 /admin/으로 엽니다.
app.use(async (c, next) => {
  const adminHost: string = c.env.ADMIN_HOST;
  if (!adminHost) return next();
  const { hostname, pathname } = new URL(c.req.url);
  const isAdminPath = pathname === "/admin" || pathname.startsWith("/admin/");
  if (hostname !== adminHost) return isAdminPath ? c.notFound() : next();
  return pathname === "/" ? c.redirect("/admin/") : next();
});

app.get("/admin", (c) => c.redirect("/admin/"));
app.route("/admin", admin);
app.route("/admin/", admin);

app.get("/media/:key{.+}", async (c) => {
  return (await serveMedia(c.env.MEDIA, c.req.param("key"), c.req.raw)) ?? c.notFound();
});

app.get("/", etag(), async (c) => {
  const pages = await listPages(c.env.DB, true);
  const home = pages.find((page) => page.path === HOME_PATH);
  c.header("cache-control", "no-cache");
  return c.html(<HomePage profile={home?.meta} pages={pages} />);
});

app.get("/:category/:group/:slug/", etag(), async (c) => {
  const path = c.req.path;
  if (!parsePath(path)) return c.notFound();
  const [pages, html] = await Promise.all([listPages(c.env.DB, true), findHtml(c.env.DB, path)]);
  const page = pages.find((p) => p.path === path);
  if (!page || html === null) return c.notFound();
  c.header("cache-control", "no-cache");
  return c.html(<ProjectPage path={path} meta={page.meta} html={html} pages={pages} />);
});

// GitHub Pages처럼 끝에 /가 없는 주소도 받아 줍니다.
app.get("/:category/:group/:slug", (c) => {
  const path = `${c.req.path}/`;
  return parsePath(path) ? c.redirect(path, 301) : c.notFound();
});

app.notFound((c) =>
  c.html(
    <Layout title="페이지를 찾을 수 없습니다" pages={[]} current="">
      <section class="page-section">
        <h1>페이지를 찾을 수 없습니다</h1>
        <p><a href="/">홈으로 가기</a></p>
      </section>
    </Layout>,
    404,
  ),
);

export default app;
