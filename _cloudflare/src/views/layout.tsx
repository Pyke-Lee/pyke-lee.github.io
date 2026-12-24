import type { Child } from "hono/jsx";
import { raw } from "hono/html";
import { CATEGORIES, capitalize, parsePath } from "../categories.ts";
import type { PageSummary } from "../db.ts";

/** 분류 순서, 그 안에서 그룹 순서(Personal, Team 등), 그 안에서 지정한 순서로 묶습니다. */
export function groupByCategory(pages: PageSummary[]) {
  return CATEGORIES.map((category) => {
    const items = pages.flatMap((page) => {
      const info = parsePath(page.path);
      return info?.category === category ? [{ page, group: info.group }] : [];
    });
    const order = category.groups as readonly string[];
    items.sort((a, b) => order.indexOf(a.group) - order.indexOf(b.group));
    return { category, items };
  }).filter(({ items }) => items.length > 0);
}

function Menu({ pages, current }: { pages: PageSummary[]; current: string }) {
  return (
    <nav class="menu" id="menu" aria-label="사이드 메뉴">
      <h2 class="menu-title">MENU</h2>
      <div class="divider"></div>
      {groupByCategory(pages).map(({ category, items }) => (
        <>
          <h3 class="section-title">{category.label} Projects</h3>
          <ul class="submenu" role="list">
            {items.map(({ page, group }) => (
              <li>
                <a
                  href={page.path}
                  class={page.path === current ? "active" : undefined}
                  aria-current={page.path === current ? "page" : undefined}
                >
                  {capitalize(group)} │ {page.meta.menu ?? page.title}
                </a>
              </li>
            ))}
          </ul>
          <div class="divider"></div>
        </>
      ))}
    </nav>
  );
}

interface LayoutProps {
  title?: string;
  description?: string;
  pages: PageSummary[];
  current: string;
  children?: Child;
}

export function Layout({ title, description, pages, current, children }: LayoutProps) {
  return (
    <>
      {raw("<!doctype html>")}
      <html lang="ko">
        <head>
          <meta charset="utf-8" />
          <meta name="viewport" content="width=device-width, initial-scale=1" />
          <meta name="description" content={description ?? "Seongho의 Unity / DirectX / Minecraft 프로젝트 포트폴리오"} />
          <meta property="og:title" content={title ?? "Seongho's Homepage"} />
          <meta property="og:description" content={description ?? "Unity, DirectX, Minecraft 프로젝트 모음"} />
          <meta property="og:type" content="website" />
          <title>{title ? `${title} | Seongho` : "Seongho's Homepage"}</title>
          <link rel="stylesheet" href="/assets/styles.css" />
        </head>
        <body>
          <a href="#content" class="visually-hidden-focusable">본문으로 건너뛰기</a>
          <header class="topbar" role="banner">
            <button class="btn" type="button" aria-label="메뉴" aria-controls="menu" aria-expanded="false" data-menu-toggle>
              <i class="burger"><span></span></i>
            </button>
            <a class="btn home" href="/" aria-label="홈">
              <svg class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                <path d="M3 10.5 12 3l9 7.5"></path>
                <path d="M5 10v9a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-9"></path>
              </svg>
            </a>
          </header>
          <Menu pages={pages} current={current} />
          <div class="overlay" id="overlay" data-menu-toggle tabindex={-1} aria-hidden="true"></div>
          <main id="content">{children}</main>
          <script src="/assets/main.js"></script>
        </body>
      </html>
    </>
  );
}
