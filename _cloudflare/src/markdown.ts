import { Marked } from "marked";
import { parse, stringify } from "yaml";

export interface Person {
  name: string;
  url?: string;
  /** 여러 개면 쉼표로 나눕니다. */
  role?: string;
  /** 프로필 사진 주소 */
  image?: string;
  note?: string;
}

/** 한 회차에 딸린 영상 하나 */
export interface Clip {
  youtube: string;
  title?: string;
  /** 누구의 영상인지 */
  name?: string;
}

/** 콘텐츠 한 회차. 영상이 하나면 `youtube`만 적고, 여러 개면 `clips`에 적습니다. */
export interface Video {
  title?: string;
  date?: string;
  desc?: string;
  member?: string;
  youtube?: string;
  clips?: Clip[];
}

/** 한 회차의 영상을 적은 방식과 관계없이 목록으로 돌려줍니다. */
export const clipsOf = ({ youtube, title, clips = [] }: Video): Clip[] =>
  youtube ? [{ youtube, title }, ...clips] : clips;

/** 마크다운 맨 위 `---` 사이에 적는 정보 */
export interface Meta {
  title: string;
  /** 메뉴에 제목 대신 보여 줄 짧은 이름 */
  menu?: string;
  subtitle?: string;
  thumbnail?: string;
  tech?: string[];
  role?: string;
  // WinAPI, DirectX, Unity
  youtube_id?: string;
  period?: string;
  members?: string;
  github?: string;
  // Minecraft
  date?: string;
  state?: string;
  team?: Person[];
  credits?: Person[];
  link?: Person[];
  copyright?: Person[];
  videos?: Video[];
  // 홈
  author?: string;
  history?: { date?: string; text: string }[];
}

export interface Document {
  meta: Meta;
  html: string;
}

/** 작성자가 고칠 수 있는 오류. 메시지를 관리 페이지에 그대로 보여 줍니다. */
export class SourceError extends Error {}

const TEXT_FIELDS = [
  "title", "menu", "subtitle", "thumbnail", "role", "youtube_id", "period",
  "members", "github", "date", "state", "author",
] as const;

const LIST_FIELDS = {
  team: "name",
  credits: "name",
  link: "name",
  copyright: "name",
  videos: null,
  history: "text",
} as const;

/** 오류 메시지에 쓰는 이름. 편집 화면의 입력칸 이름과 같습니다. */
const LABELS: Record<string, string> = {
  title: "제목", menu: "메뉴 이름", subtitle: "한 줄 소개", thumbnail: "썸네일", tech: "기술 스택", role: "담당",
  youtube_id: "유튜브 영상", period: "개발 기간", members: "인원", github: "소스코드", date: "기간", state: "상태",
  team: "제작", credits: "크레딧", link: "링크", copyright: "저작권", videos: "영상 목록", author: "이름", history: "이력",
};
const REQUIRED_LABELS = { name: "이름", text: "내용", youtube: "유튜브 주소" };
const nameOf = (key: string) => `${LABELS[key]}(\`${key}\`)`;

/** 줄 안에 다시 목록을 적는 항목과, 그 목록의 필수 칸 */
const NESTED_FIELDS: Record<string, { key: string; required: keyof typeof REQUIRED_LABELS }> = {
  videos: { key: "clips", required: "youtube" },
};

const isScalar = (value: unknown) => ["string", "number", "boolean"].includes(typeof value);

function readRows(
  key: string,
  value: unknown,
  required: keyof typeof REQUIRED_LABELS | null,
  nested?: (typeof NESTED_FIELDS)[string],
): Record<string, unknown>[] {
  if (!Array.isArray(value)) throw new SourceError(`${nameOf(key)} 항목은 \`- \`로 시작하는 목록으로 적어 주세요.`);
  return value.map((item: unknown) => {
    if (typeof item !== "object" || item === null || Array.isArray(item)) {
      throw new SourceError(`${nameOf(key)} 목록의 형식을 확인해 주세요.`);
    }
    const row: Record<string, unknown> = {};
    for (const [k, v] of Object.entries(item)) {
      if (v === null) continue;
      if (k === nested?.key) row[k] = readRows(key, v, nested.required);
      else if (isScalar(v)) row[k] = String(v);
      else throw new SourceError(`${nameOf(key)} 목록의 형식을 확인해 주세요.`);
    }
    if (required && !row[required]) throw new SourceError(`${nameOf(key)}에 빠진 칸이 있습니다: ${REQUIRED_LABELS[required]}`);
    return row;
  });
}

function readMeta(yaml: string): Meta {
  let data: unknown;
  try {
    data = parse(yaml);
  } catch (error) {
    throw new SourceError(`맨 위 정보 영역을 읽을 수 없습니다: ${(error as Error).message}`);
  }
  if (typeof data !== "object" || data === null || Array.isArray(data)) {
    throw new SourceError("맨 위 정보 영역에 `title: 제목` 형태로 내용을 적어 주세요.");
  }

  const input = data as Record<string, unknown>;
  const meta: Record<string, unknown> = {};

  for (const key of Object.keys(input)) {
    const known = (TEXT_FIELDS as readonly string[]).includes(key) || key in LIST_FIELDS || key === "tech";
    if (!known) throw new SourceError(`\`${key}\`는 사용할 수 없는 항목입니다.`);
  }
  for (const key of TEXT_FIELDS) {
    const value = input[key];
    if (value === undefined || value === null) continue;
    if (!isScalar(value)) throw new SourceError(`${nameOf(key)}에는 글자만 적을 수 있습니다.`);
    meta[key] = String(value);
  }
  if (input.tech != null) {
    if (!Array.isArray(input.tech) || !input.tech.every(isScalar)) {
      throw new SourceError("기술 스택(`tech`)은 `[C++, DirectX11]` 형태로 적어 주세요.");
    }
    meta.tech = input.tech.map(String);
  }
  for (const [key, required] of Object.entries(LIST_FIELDS)) {
    const value = input[key];
    if (value === undefined || value === null) continue;
    meta[key] = readRows(key, value, required, NESTED_FIELDS[key]);
  }

  if (!meta.title) throw new SourceError("제목(`title`)을 적어 주세요.");
  return meta as unknown as Meta;
}

const escapeAttribute = (text: string) => text.replaceAll("&", "&amp;").replaceAll('"', "&quot;");

function createMarked(): Marked {
  const usedIds = new Map<string, number>();
  return new Marked({
    gfm: true,
    extensions: [
      {
        // 표준 마크다운은 `**보스(Sura)**를`처럼 괄호 뒤에 조사가 붙으면 굵게 처리하지 못합니다.
        name: "strong",
        level: "inline",
        start: (src) => src.indexOf("**"),
        tokenizer(src) {
          const match = /^\*\*(?![\s*])((?:`[^`]*`|[^`])*?[^\s*])\*\*(?!\*)/.exec(src);
          if (!match || match[1]!.includes("\n\n")) return undefined;
          return { type: "strong", raw: match[0], text: match[1]!, tokens: this.lexer.inlineTokens(match[1]!) };
        },
      },
    ],
    renderer: {
      heading({ tokens, depth, text }) {
        const base = text.toLowerCase().replace(/[^\p{L}\p{N}\s_-]/gu, "").trim().replace(/\s/g, "-") || "section";
        const count = usedIds.get(base) ?? 0;
        usedIds.set(base, count + 1);
        const id = count ? `${base}-${count}` : base;
        return `<h${depth} id="${escapeAttribute(id)}">${this.parser.parseInline(tokens)}</h${depth}>\n`;
      },
    },
  });
}

/** 마크다운 원본을 맨 위 정보와 본문으로 나눕니다. */
export function splitSource(source: string): { meta: Meta; body: string } {
  const text = source.replace(/^\uFEFF/, "").replaceAll("\r\n", "\n");
  const match = /^---\n([\s\S]*?)\n---[ \t]*(?:\n|$)/.exec(text);
  if (!match) throw new SourceError("맨 위에 `---`로 감싼 정보 영역이 필요합니다.");
  return { meta: readMeta(match[1]!), body: text.slice(match[0].length).trim() };
}

/** 입력칸의 값을 마크다운 원본으로 합칩니다. 비워 둔 칸은 빠집니다. 형식 검사는 읽을 때 합니다. */
export function composeSource(meta: Record<string, unknown>, body: string): string {
  /** 빈 값, 빈 줄, 빈 목록을 안쪽부터 걷어 냅니다. 남는 것이 없으면 undefined입니다. */
  const compact = (value: unknown): unknown => {
    if (value == null || typeof value !== "object") return value != null && String(value).trim() !== "" ? value : undefined;
    if (Array.isArray(value)) {
      const items = value.map(compact).filter((item) => item !== undefined);
      return items.length ? items : undefined;
    }
    const entries = Object.entries(value).flatMap(([k, v]) => {
      const kept = compact(v);
      return kept === undefined ? [] : [[k, kept]];
    });
    return entries.length ? Object.fromEntries(entries) : undefined;
  };
  const filled = compact(meta);
  const yaml = filled ? stringify(filled, { lineWidth: 0 }) : "";
  const text = body.replaceAll("\r\n", "\n").trim();
  return `---\n${yaml}---\n${text && `\n${text}\n`}`;
}

/** 마크다운 원본을 정보와 본문 HTML로 바꿉니다. 원본은 로그인한 본인만 쓰므로 HTML 태그도 허용합니다. */
export function renderSource(source: string): Document {
  const { meta, body } = splitSource(source);
  return { meta, html: createMarked().parse(body, { async: false }) };
}
