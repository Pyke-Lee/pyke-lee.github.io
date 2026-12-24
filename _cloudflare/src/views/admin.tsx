import type { Child } from "hono/jsx";
import { raw } from "hono/html";
import { CATEGORIES, HOME_PATH, capitalize, parsePath } from "../categories.ts";
import type { EditablePage, PageSummary } from "../db.ts";
import { type Meta, splitSource } from "../markdown.ts";
import { groupByCategory } from "./layout.tsx";

/** 관리 화면 위쪽에 보이는 정보 */
export interface AdminContext {
  email: string;
  siteUrl: string;
}

function AdminLayout({ title, admin, children }: { title: string; admin: AdminContext; children?: Child }) {
  return (
    <>
      {raw("<!doctype html>")}
      <html lang="ko">
        <head>
          <meta charset="utf-8" />
          <meta name="viewport" content="width=device-width, initial-scale=1" />
          <meta name="robots" content="noindex" />
          <title>{title} | 포트폴리오 관리</title>
          <link rel="stylesheet" href="/assets/admin.css" />
        </head>
        <body>
          <header class="bar">
            <a class="brand" href="/admin/">포트폴리오 관리</a>
            <a href={admin.siteUrl} target="_blank">사이트 보기</a>
            <span class="email">{admin.email}</span>
          </header>
          {children}
        </body>
      </html>
    </>
  );
}

const formatDate = (iso: string) =>
  new Intl.DateTimeFormat("ko-KR", { dateStyle: "medium", timeStyle: "short", timeZone: "Asia/Seoul" }).format(new Date(iso));

export function AdminList({ pages, admin }: { pages: PageSummary[]; admin: AdminContext }) {
  const home = pages.find((page) => page.path === HOME_PATH);
  return (
    <AdminLayout title="목록" admin={admin}>
      <main class="list">
        <div class="list-head">
          <h1>프로젝트</h1>
          {home && <a class="button" href={`/admin/edit/${home.id}`}>홈 소개 수정</a>}
          <a class="button primary" href="/admin/new">새 프로젝트</a>
        </div>
        {groupByCategory(pages).map(({ category, items }) => (
          <section>
            <h2>{category.label}</h2>
            <ul>
              {items.map(({ page, group }) => (
                <li>
                  <a href={`/admin/edit/${page.id}`}>
                    <span class="name">{page.title}</span>
                    {!page.published && <span class="draft">비공개</span>}
                    <span class="detail">{capitalize(group)}</span>
                    <time class="detail" datetime={page.updatedAt}>{formatDate(page.updatedAt)}</time>
                  </a>
                </li>
              ))}
            </ul>
          </section>
        ))}
      </main>
    </AdminLayout>
  );
}

/** 새 프로젝트를 만들 때 미리 채워 두는 값 */
const PROJECT_DEFAULTS: Partial<Meta> = { members: "1인 개발" };
const MINECRAFT_DEFAULTS: Partial<Meta> = {
  state: "In-Progress",
  team: [{ name: "파이크", role: "Lead, Developer" }],
  copyright: [{ name: "Erudites", url: "https://erudites.dev/" }],
};

/** 지금까지 쓴 사람과 팀. 이름을 고르면 주소와 사진이 함께 채워집니다. */
function collectPeople(pages: PageSummary[]) {
  const people: Record<string, { url: string; image: string }> = {};
  const roles = new Set<string>();
  for (const { meta } of pages) {
    for (const { name, url, image, role } of [...(meta.team ?? []), ...(meta.credits ?? []), ...(meta.copyright ?? [])]) {
      const known = people[name];
      people[name] = { url: url || known?.url || "", image: image || known?.image || "" };
      role?.split(",").forEach((part) => roles.add(part.trim()));
    }
  }
  return { people, roles: [...roles].filter(Boolean).sort() };
}

const TABS = [
  { id: "basic", label: "기본" },
  { id: "people", label: "인물" },
  { id: "videos", label: "영상" },
  { id: "body", label: "본문" },
];

const VIEWS = [
  { id: "edit", label: "작성" },
  { id: "split", label: "나란히" },
  { id: "preview", label: "미리보기" },
];

export function AdminEditor({ page, pages, admin }: { page?: EditablePage; pages: PageSummary[]; admin: AdminContext }) {
  const isHome = page?.path === HOME_PATH;
  const info = page && parsePath(page.path);
  const { people, roles } = collectPeople(pages);
  const state = {
    id: page?.id ?? null,
    version: page?.version ?? null,
    isHome,
    group: info?.group ?? null,
    groups: Object.fromEntries(CATEGORIES.map((c) => [c.id, c.groups])),
    defaults: Object.fromEntries(CATEGORIES.map((c) => [c.id, c.id === "minecraft" ? MINECRAFT_DEFAULTS : PROJECT_DEFAULTS])),
    people,
    ...(page ? splitSource(page.source) : { meta: {}, body: "" }),
  };
  return (
    <AdminLayout title={page?.title ?? "새 프로젝트"} admin={admin}>
      <form class="editor" id="editor" data-view="split">
        <div class="head">
          <h1>{isHome ? "홈 소개" : (page?.title ?? "새 프로젝트")}</h1>
          <p id="status" role="status"></p>
          <button type="button" class="button" id="undo" hidden>되돌리기</button>
          <div class="actions">
            {page && !isHome && <button type="button" class="button danger" id="delete">삭제</button>}
            <button type="submit" class="button primary">저장</button>
          </div>
        </div>
        <div class="nav">
          <div class="tabs" role="tablist" hidden={isHome}>
            {TABS.map(({ id, label }) => (
              <button type="button" role="tab" id={`tab-${id}`} aria-controls={`panel-${id}`} data-tab={id}>{label}</button>
            ))}
          </div>
          <div class="switch" role="group" aria-label="보기 방식">
            {VIEWS.map(({ id, label }) => (
              <button type="button" data-view={id} aria-pressed={String(id === "split")}>{label}</button>
            ))}
          </div>
        </div>

        <div class="panes">
          <div class="pane">
            <section id="panel-basic" role="tabpanel" aria-labelledby="tab-basic">
              {!isHome && (
                <div class="place">
                  <label class="field">
                    <span class="label">분류</span>
                    <select name="category">
                      {CATEGORIES.map((c) => <option value={c.id} selected={c === info?.category}>{c.label}</option>)}
                    </select>
                  </label>
                  <label class="field">
                    <span class="label">그룹</span>
                    <select name="group"></select>
                  </label>
                  <label class="field grow">
                    <span class="label">주소 이름 <em>영문 소문자, 숫자, -, _</em></span>
                    <input name="slug" value={info?.slug ?? ""} required pattern="[a-z0-9][a-z0-9_\-]*" placeholder="my-project" autocomplete="off" />
                  </label>
                  <label class="field narrow">
                    <span class="label">순서 <em>작을수록 앞</em></span>
                    <input name="sort" type="number" step="1" value={String(page?.sort ?? 1000)} required />
                  </label>
                  <label class="toggle">
                    <input name="published" type="checkbox" role="switch" checked={page?.published ?? false} />
                    공개
                  </label>
                </div>
              )}
              <div class="info" id="info-basic"></div>
            </section>
            <section id="panel-people" role="tabpanel" aria-labelledby="tab-people" hidden>
              <div class="info" id="info-people"></div>
            </section>
            <section id="panel-videos" role="tabpanel" aria-labelledby="tab-videos" hidden>
              <div class="info" id="info-videos"></div>
            </section>
            <section id="panel-body" role="tabpanel" aria-labelledby="tab-body" hidden>
              <div class="switch" role="group" aria-label="본문 작성 방식">
                <button type="button" data-body="blocks" aria-pressed="true">블록</button>
                <button type="button" data-body="markdown" aria-pressed="false">마크다운</button>
              </div>
              <div id="blocks"></div>
              <div id="markdown" hidden></div>
            </section>
          </div>
          <div class="preview">
            <p><span>미리보기</span><span id="address"></span></p>
            <iframe id="preview" title="미리보기" sandbox="allow-scripts"></iframe>
          </div>
        </div>
        <input type="file" id="file" hidden />
        <datalist id="people">{Object.keys(people).map((name) => <option value={name}></option>)}</datalist>
        <datalist id="roles">{roles.map((role) => <option value={role}></option>)}</datalist>
      </form>
      <script type="application/json" id="state">{raw(JSON.stringify(state).replaceAll("<", "\\u003c"))}</script>
      <script type="module" src="/assets/admin.js"></script>
    </AdminLayout>
  );
}
