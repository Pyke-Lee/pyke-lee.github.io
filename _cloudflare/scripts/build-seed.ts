/** seed/content의 마크다운을 D1에 넣을 seed/seed.sql로 만듭니다. 이미 있는 주소는 건드리지 않습니다. */
import { globSync, readFileSync, writeFileSync } from "node:fs";
import { parsePath } from "../src/categories.ts";
import { renderSource } from "../src/markdown.ts";

const ROOT = "seed/content";
const quote = (text: string) => `'${text.replaceAll("'", "''")}'`;

const files = globSync("**/*.md", { cwd: ROOT }).map((file) => file.replaceAll("\\", "/")).sort();
const statements = files.flatMap((file, index) => {
  const path = file === "home.md" ? "/" : `/${file.replace(/\.md$/, "")}/`;
  if (path !== "/" && !parsePath(path)) throw new Error(`분류에 맞지 않는 위치입니다: ${file}`);
  const source = readFileSync(`${ROOT}/${file}`, "utf8").replaceAll("\r\n", "\n");
  const { meta, html } = renderSource(source);
  const sort = path === "/" ? 0 : (index + 1) * 10;
  // D1은 SQL 한 문장이 100KB를 넘을 수 없어서 본문 HTML은 따로 넣습니다.
  return [
    `INSERT OR IGNORE INTO pages (path, title, source, meta, html, published, sort) VALUES (${[
      quote(path), quote(meta.title), quote(source), quote(JSON.stringify(meta)), "''", 1, sort,
    ].join(", ")});`,
    ...(html ? [`UPDATE pages SET html = ${quote(html)} WHERE path = ${quote(path)} AND html = '' AND version = 1;`] : []),
  ];
});

const tooLong = statements.find((statement) => Buffer.byteLength(statement) > 100_000);
if (tooLong) throw new Error(`100KB를 넘는 문장이 있습니다: ${tooLong.slice(0, 120)}`);

writeFileSync("seed/seed.sql", `${statements.join("\n")}\n`);
console.log(`${files.length}개 페이지 → seed/seed.sql`);
