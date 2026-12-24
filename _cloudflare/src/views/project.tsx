import type { Child } from "hono/jsx";
import { raw } from "hono/html";
import type { PageSummary } from "../db.ts";
import { type Clip, clipsOf, type Meta, type Person, type Video } from "../markdown.ts";
import { Layout } from "./layout.tsx";

const MetaItem = ({ label, children }: { label: string; children?: Child }) => (
  <div class="meta-item">
    <span class="meta-label">{label}</span>
    <span class="meta-value">{children}</span>
  </div>
);

const personText = ({ name, role }: Person) => (role ? `${name} (${role})` : name);

const PersonTags = ({ people }: { people: Person[] }) => (
  <>
    {people.map((person) =>
      person.url ? (
        <a class="tag" href={person.url} target="_blank" rel="noopener">{personText(person)}</a>
      ) : (
        <span class="tag">{personText(person)}</span>
      ),
    )}
  </>
);

const PersonCards = ({ people }: { people: Person[] }) => (
  <span class="people">
    {people.map(({ name, url, role, image, note }) => (
      <span class="person">
        {image ? (
          <img src={image} alt="" loading="lazy" referrerpolicy="no-referrer" />
        ) : (
          <span class="person-initial" aria-hidden="true">{[...name][0]}</span>
        )}
        <span>
          {url ? <a href={url} target="_blank" rel="noopener">{name}</a> : <strong>{name}</strong>}
          {role && <small>{role}</small>}
          {note && <small>{note}</small>}
        </span>
      </span>
    ))}
  </span>
);

/** 사진이나 비고가 있는 목록은 카드로, 이름과 역할만 있으면 태그로 보여 줍니다. */
const People = ({ people }: { people: Person[] }) =>
  people.some(({ image, note }) => image || note) ? <PersonCards people={people} /> : <PersonTags people={people} />;

const Youtube = ({ id, title }: { id: string; title: string }) => (
  <div class="video-wrap">
    <iframe
      src={`https://www.youtube-nocookie.com/embed/${encodeURIComponent(id)}?rel=0`}
      title={title}
      loading="lazy"
      allow="accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture; web-share"
      allowfullscreen
    ></iframe>
  </div>
);

function MetaTable({ meta }: { meta: Meta }) {
  const { period, members, role, tech, github, date, state, team, credits, link, copyright } = meta;
  if (![period, members, role, tech, github, date, state, team, credits, link, copyright].some(Boolean)) return null;
  return (
    <div class="project-meta">
      {period && <MetaItem label="개발 기간">{period}</MetaItem>}
      {members && <MetaItem label="인원">{members}</MetaItem>}
      {role && <MetaItem label="담당">{role}</MetaItem>}
      {tech && <MetaItem label="기술 스택">{tech.map((t) => <span class="tag">{t}</span>)}</MetaItem>}
      {github && (
        <MetaItem label="소스코드">
          <a href={github} target="_blank" rel="noopener">GitHub 저장소</a>
        </MetaItem>
      )}
      {date && <MetaItem label="기간">{date}</MetaItem>}
      {state && (
        <MetaItem label="상태">
          <span class={`tag state-tag state-${state.toLowerCase()}`}>{state}</span>
        </MetaItem>
      )}
      {team && <MetaItem label="제작"><People people={team} /></MetaItem>}
      {credits && <MetaItem label="크레딧"><People people={credits} /></MetaItem>}
      {link && <MetaItem label="링크"><PersonTags people={link} /></MetaItem>}
      {copyright && (
        <MetaItem label="저작권">
          <span>
            © Copyright{" "}
            {copyright.map(({ name, url, role: owner }, i) => (
              <>
                {i > 0 && " · "}
                {url ? <a href={url} target="_blank" rel="noopener">{name}</a> : name}
                {owner && ` (${owner})`}
              </>
            ))}
          </span>
        </MetaItem>
      )}
    </div>
  );
}

/** 누르기 전에는 썸네일만 보여 줍니다. 유튜브 창 위에서는 손가락으로 밀어도 넘어가지 않기 때문입니다. */
const Carousel = ({ clips, label }: { clips: Clip[]; label: string }) => (
  <div class="carousel" role="group" aria-label={label}>
    <ul class="carousel-track" tabindex={0} aria-label="영상 목록">
      {clips.map(({ youtube, title, name }, i) => {
        const caption = [name, title].filter(Boolean).join(" · ") || `영상 ${i + 1}`;
        return (
          <li class="carousel-slide">
            <a class="video-cover" href={`https://www.youtube.com/watch?v=${encodeURIComponent(youtube)}`} target="_blank" rel="noopener" data-youtube={youtube} data-title={caption} aria-label={`${caption} 재생`}>
              <img src={`https://img.youtube.com/vi/${encodeURIComponent(youtube)}/hqdefault.jpg`} alt="" loading="lazy" />
              <span class="video-play" aria-hidden="true"></span>
            </a>
            <p class="carousel-caption">{name && <strong>{name}</strong>}{title ?? (name ? "" : caption)}</p>
          </li>
        );
      })}
    </ul>
    <div class="carousel-nav" hidden>
      <button type="button" data-step="-1" aria-label="이전 영상">‹</button>
      <span class="carousel-count" aria-live="polite">1 / {clips.length}</span>
      <button type="button" data-step="1" aria-label="다음 영상">›</button>
    </div>
  </div>
);

function VideoClips({ video }: { video: Video }) {
  const clips = clipsOf(video);
  if (clips.length > 1) return <Carousel clips={clips} label={`${video.date ?? video.title ?? ""} 영상 ${clips.length}개`.trim()} />;
  const [clip] = clips;
  return clip ? <Youtube id={clip.youtube} title={clip.title ?? video.title ?? "영상"} /> : null;
}

/** 영상이 하나뿐인 회차는 그 영상의 제목을 회차 정보에 함께 보여 줍니다. */
function titleOf(video: Video): string | undefined {
  const [clip, ...rest] = clipsOf(video);
  return video.title ?? (rest.length ? undefined : clip?.title);
}

const Videos = ({ videos }: { videos: NonNullable<Meta["videos"]> }) => (
  <>
    <hr class="video-divider" />
    <div class="video-list">
      {videos.map((video) => (
        <div class="video-item">
          <div class="project-meta">
            {video.date && <MetaItem label="기간">{video.date}</MetaItem>}
            {titleOf(video) && <MetaItem label="제목">{titleOf(video)}</MetaItem>}
            {video.desc && <MetaItem label="설명">{video.desc}</MetaItem>}
            {video.member && <MetaItem label="멤버">{video.member}</MetaItem>}
          </div>
          <VideoClips video={video} />
        </div>
      ))}
    </div>
  </>
);

interface ProjectProps {
  path: string;
  meta: Meta;
  html: string;
  pages: PageSummary[];
  /** 관리 페이지의 미리보기 창에서 스크롤 위치를 유지합니다. */
  preview?: boolean;
}

export function ProjectPage({ path, meta, html, pages, preview }: ProjectProps) {
  return (
    <Layout title={meta.title} description={meta.subtitle} pages={pages} current={path}>
      <article class="project">
        <header class="project-header">
          <h1 class="project-title">{meta.title}</h1>
          {meta.subtitle && <p class="project-subtitle">{meta.subtitle}</p>}
        </header>
        {meta.youtube_id && <Youtube id={meta.youtube_id} title={meta.title} />}
        <MetaTable meta={meta} />
        <div class="project-body">{raw(html)}</div>
        {meta.videos && meta.videos.length > 0 && <Videos videos={meta.videos} />}
      </article>
      {meta.videos?.some((video) => clipsOf(video).length > 1) && <script src="/assets/carousel.js" defer></script>}
      {html.includes("<pre>") && (
        <>
          <link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/@catppuccin/highlightjs@1.0.1/css/catppuccin-latte.min.css" />
          <script src="https://cdnjs.cloudflare.com/ajax/libs/highlight.js/11.9.0/highlight.min.js" defer></script>
          <script src="/assets/code.js" defer></script>
        </>
      )}
      {preview && <script src="/assets/preview.js"></script>}
    </Layout>
  );
}
