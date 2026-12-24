import type { Meta } from "./markdown.ts";

export interface PageSummary {
  id: number;
  path: string;
  title: string;
  meta: Meta;
  published: boolean;
  sort: number;
  updatedAt: string;
}

export interface EditablePage extends PageSummary {
  source: string;
  version: number;
}

export interface PageInput {
  path: string;
  source: string;
  meta: Meta;
  html: string;
  published: boolean;
  sort: number;
}

interface Row {
  id: number;
  path: string;
  title: string;
  meta: string;
  published: number;
  sort: number;
  updated_at: string;
}

const SUMMARY = "id, path, title, meta, published, sort, updated_at";

const toSummary = (row: Row): PageSummary => ({
  id: row.id,
  path: row.path,
  title: row.title,
  meta: JSON.parse(row.meta) as Meta,
  published: row.published === 1,
  sort: row.sort,
  updatedAt: row.updated_at,
});

export async function listPages(db: D1Database, onlyPublished: boolean): Promise<PageSummary[]> {
  const where = onlyPublished ? "WHERE published = 1" : "";
  const { results } = await db.prepare(`SELECT ${SUMMARY} FROM pages ${where} ORDER BY sort, id`).all<Row>();
  return results.map(toSummary);
}

export async function findHtml(db: D1Database, path: string): Promise<string | null> {
  return db.prepare("SELECT html FROM pages WHERE path = ? AND published = 1").bind(path).first<string>("html");
}

export async function findForEdit(db: D1Database, id: number): Promise<EditablePage | null> {
  const row = await db
    .prepare(`SELECT ${SUMMARY}, source, version FROM pages WHERE id = ?`)
    .bind(id)
    .first<Row & { source: string; version: number }>();
  return row && { ...toSummary(row), source: row.source, version: row.version };
}

export async function createPage(db: D1Database, page: PageInput): Promise<{ id: number; version: number }> {
  const row = await db
    .prepare(
      `INSERT INTO pages (path, title, source, meta, html, published, sort)
       VALUES (?, ?, ?, ?, ?, ?, ?) RETURNING id, version`,
    )
    .bind(page.path, page.meta.title, page.source, JSON.stringify(page.meta), page.html, Number(page.published), page.sort)
    .first<{ id: number; version: number }>();
  return row!;
}

/** 읽은 뒤에 다른 창에서 먼저 저장했다면 아무것도 바꾸지 않고 null을 돌려줍니다. */
export async function updatePage(db: D1Database, id: number, version: number, page: PageInput): Promise<number | null> {
  return db
    .prepare(
      `UPDATE pages SET path = ?, title = ?, source = ?, meta = ?, html = ?, published = ?, sort = ?,
         version = version + 1, updated_at = strftime('%Y-%m-%dT%H:%M:%SZ', 'now')
       WHERE id = ? AND version = ? RETURNING version`,
    )
    .bind(
      page.path, page.meta.title, page.source, JSON.stringify(page.meta), page.html,
      Number(page.published), page.sort, id, version,
    )
    .first<number>("version");
}

export async function deletePage(db: D1Database, id: number): Promise<boolean> {
  const { meta } = await db.prepare("DELETE FROM pages WHERE id = ? AND path <> '/'").bind(id).run();
  return meta.changes > 0;
}
