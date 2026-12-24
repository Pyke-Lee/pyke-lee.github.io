import { capitalize, parsePath } from "../categories.ts";
import type { PageSummary } from "../db.ts";
import { clipsOf, type Meta } from "../markdown.ts";
import { Layout, groupByCategory } from "./layout.tsx";

function thumbnailOf({ thumbnail, youtube_id, videos }: Meta): string | undefined {
  if (thumbnail) return thumbnail;
  const youtube = youtube_id ?? clipsOf(videos?.[0] ?? {})[0]?.youtube;
  return youtube && `https://img.youtube.com/vi/${encodeURIComponent(youtube)}/mqdefault.jpg`;
}

const cssUrl = (url: string) => `url("${url.replace(/["\\\n]/g, encodeURIComponent)}")`;

function Card({ page }: { page: PageSummary }) {
  const { category, group } = parsePath(page.path)!;
  const { meta } = page;
  const thumbnail = thumbnailOf(meta);
  const badge = category.id === "minecraft" ? meta.state : capitalize(group);
  return (
    <a class="card" href={page.path}>
      <div
        class={thumbnail ? "card-thumb" : "card-thumb card-thumb-empty"}
        style={thumbnail ? `background-image:${cssUrl(thumbnail)}` : undefined}
      >
        {!thumbnail && <span class="card-thumb-title">{page.title}</span>}
        <span class="card-category">{category.label}</span>
        {badge && <span class="card-subtype">{badge}</span>}
      </div>
      <div class="card-body">
        <h2 class="card-title">{page.title}</h2>
        {meta.subtitle && <p class="card-desc">{meta.subtitle}</p>}
        {meta.tech && <div class="card-tech">{meta.tech.map((t) => <span class="tag">{t}</span>)}</div>}
      </div>
    </a>
  );
}

export function HomePage({ profile, pages }: { profile?: Meta; pages: PageSummary[] }) {
  return (
    <Layout title={profile?.title} pages={pages} current="/">
      <div class="home-page">
        {profile && (
          <section class="about">
            {profile.author && <h1 class="about-name">{profile.author}</h1>}
            {profile.role && <p class="about-role">{profile.role}</p>}
            {profile.tech && <div class="about-tech">{profile.tech.map((t) => <span class="tag">{t}</span>)}</div>}
            {profile.history && (
              <ul class="about-history">
                {profile.history.map(({ date, text }) => (
                  <li>
                    {date && <span class="history-date">{date}</span>}
                    <span class="history-text">{text}</span>
                  </li>
                ))}
              </ul>
            )}
          </section>
        )}
        <section class="projects">
          <div class="card-grid">
            {groupByCategory(pages).flatMap(({ items }) => items.map(({ page }) => <Card page={page} />))}
          </div>
        </section>
      </div>
    </Layout>
  );
}
