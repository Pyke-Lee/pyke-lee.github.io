/** 데이터베이스 표를 만들고, 기존 프로젝트와 썸네일을 옮깁니다. 여러 번 실행해도 됩니다. */
import { spawnSync } from "node:child_process";
import { readdirSync } from "node:fs";

const target = process.argv[2];
if (target !== "--local" && target !== "--remote") {
  console.error("사용법: npm run setup:local 또는 npm run setup:remote");
  process.exit(1);
}

function wrangler(...args) {
  const { status } = spawnSync(process.execPath, ["node_modules/wrangler/bin/wrangler.js", ...args, target], { stdio: "inherit" });
  if (status !== 0) process.exit(status ?? 1);
}

wrangler("d1", "migrations", "apply", "portfolio");
wrangler("d1", "execute", "portfolio", "--file", "seed/seed.sql", "--yes");
for (const name of readdirSync("seed/media")) {
  wrangler("r2", "object", "put", `portfolio-media/thumbnails/${name}`, "--file", `seed/media/${name}`, "--content-type", "image/webp");
}
