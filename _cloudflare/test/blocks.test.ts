import { globSync, readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
// @ts-expect-error 브라우저에서 그대로 쓰는 자바스크립트 파일입니다.
import { parseBody, serializeBody, youtubeId } from "../public/assets/blocks.js";
import { composeSource, renderSource, splitSource } from "../src/markdown.ts";

describe("입력칸과 저장된 마크다운 오가기", () => {
  it.each(globSync("seed/content/**/*.md"))("%s의 내용이 그대로 유지된다", (file) => {
    const source = readFileSync(file, "utf8");
    const { meta, body } = splitSource(source);
    const roundTrip = composeSource({ ...meta }, serializeBody(parseBody(body)));
    expect(renderSource(roundTrip)).toEqual(renderSource(source));
  });

  it("모든 블록을 저장했다가 다시 읽을 수 있다", () => {
    const blocks = [
      { type: "heading", level: 3, text: "제목" },
      { type: "text", text: "글\n\n- 목록" },
      { type: "code", file: "a<b>.h", note: "A & B", language: "cpp", code: "\tint a;\n\n```\n## 제목 아님" },
      { type: "code", file: "", note: "", language: "", code: "그냥" },
      { type: "image", alt: "그림", url: "/media/a.png" },
      { type: "video", youtube: "gHBg1JuK-28", title: '"영상"' },
    ];
    expect(parseBody(serializeBody(blocks))).toEqual(blocks);
  });

  it("블록으로 나타낼 수 없는 내용은 글로 남긴다", () => {
    const body = "앞 문장\n![a](b.png)\n\n<details>\n<summary>x</summary>\n\n## 안쪽\n\n</details>\n\n~~~\n## 코드\n~~~";
    expect(parseBody(body)).toEqual([{ type: "text", text: body }]);
  });

  it("비워 둔 칸과 줄은 저장하지 않는다", () => {
    const source = composeSource({ title: "a", menu: " ", tech: [], team: [{}, { name: "b", url: "" }] }, "");
    expect(splitSource(source).meta).toEqual({ title: "a", team: [{ name: "b" }] });
  });
});

it.each([
  ["https://www.youtube.com/watch?v=gHBg1JuK-28&t=3", "gHBg1JuK-28"],
  ["https://youtu.be/gHBg1JuK-28?si=x", "gHBg1JuK-28"],
  ["gHBg1JuK-28", "gHBg1JuK-28"],
])("%s에서 영상 ID를 꺼낸다", (input, id) => {
  expect(youtubeId(input)).toBe(id);
});
