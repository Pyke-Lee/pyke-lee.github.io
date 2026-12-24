/** 홈 카드와 메뉴에 나오는 순서 그대로입니다. 분류를 늘리려면 여기만 고치면 됩니다. */
export const CATEGORIES = [
  { id: "winapi", label: "WinAPI", groups: ["personal", "team"] },
  { id: "directx", label: "DirectX", groups: ["personal", "team"] },
  { id: "unity", label: "Unity", groups: ["personal", "team"] },
  { id: "minecraft", label: "Minecraft", groups: ["contents", "mod", "server"] },
] as const;

export const HOME_PATH = "/";

export type Category = (typeof CATEGORIES)[number];

export interface PathInfo {
  category: Category;
  group: string;
  slug: string;
}

/** `/분류/그룹/이름/` 형태의 주소를 나눕니다. 규칙에 맞지 않으면 null입니다. */
export function parsePath(path: string): PathInfo | null {
  const match = /^\/([a-z]+)\/([a-z]+)\/([a-z0-9][a-z0-9_-]*)\/$/.exec(path);
  if (!match) return null;
  const [, id, group, slug] = match as unknown as [string, string, string, string];
  const category = CATEGORIES.find((c) => c.id === id);
  if (!category || !(category.groups as readonly string[]).includes(group)) return null;
  return { category, group, slug };
}

export const capitalize = (text: string) => text.charAt(0).toUpperCase() + text.slice(1);
