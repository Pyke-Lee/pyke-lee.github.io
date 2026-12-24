import { describe, expect, it } from "vitest";
import { SourceError, clipsOf, composeSource, renderSource } from "../src/markdown.ts";

const render = (body: string) => renderSource(`---\ntitle: 제목\n---\n${body}`).html;

describe("renderSource", () => {
  it("괄호 뒤에 조사가 붙어도 굵게 표시한다", () => {
    expect(render("**보스(Master Sura)**를 담당")).toBe("<p><strong>보스(Master Sura)</strong>를 담당</p>\n");
  });

  it("코드 안의 별표는 그대로 둔다", () => {
    expect(render("`a ** b` 와 **`c`**")).toBe("<p><code>a ** b</code> 와 <strong><code>c</code></strong></p>\n");
  });

  it("접는 코드 안의 빈 줄과 특수 문자를 보존한다", () => {
    const html = render("<details class=\"code-block\">\n<summary>a.h</summary>\n\n```cpp\nmap<int> a;\n\nb && c;\n```\n\n</details>");
    expect(html).toContain('<pre><code class="language-cpp">map&lt;int&gt; a;\n\nb &amp;&amp; c;\n</code></pre>');
  });

  it("같은 제목에는 서로 다른 id를 붙인다", () => {
    expect(render("## 개요\n\n## 개요")).toBe('<h2 id="개요">개요</h2>\n<h2 id="개요-1">개요</h2>\n');
  });

  it("Windows 줄바꿈과 날짜 값을 처리한다", () => {
    const { meta } = renderSource("---\r\ntitle: 제목\r\nvideos:\r\n  - date: 2026-06-11\r\n---\r\n");
    expect(meta.videos).toEqual([{ date: "2026-06-11" }]);
  });

  it("한 회차에 영상을 여러 개 적을 수 있다", () => {
    const videos = [{ date: "2026-10-17", clips: [{ youtube: "aaa", name: "핑맨" }, { youtube: "bbb", title: "" }, {}] }];
    const { meta } = renderSource(composeSource({ title: "제목", videos }, ""));
    expect(meta.videos).toEqual([{ date: "2026-10-17", clips: [{ youtube: "aaa", name: "핑맨" }, { youtube: "bbb" }] }]);
    expect(clipsOf({ youtube: "ccc" })).toEqual([{ youtube: "ccc", title: undefined }]);
  });

  it.each([
    ["정보 영역 없음", "본문만"],
    ["제목 없음", "---\nsubtitle: a\n---\n"],
    ["오타가 난 항목", "---\ntitle: a\nsubtitel: b\n---\n"],
    ["목록이 아닌 team", "---\ntitle: a\nteam: 1인\n---\n"],
    ["주소가 빠진 영상", "---\ntitle: a\nvideos:\n  - clips:\n      - title: b\n---\n"],
    ["깨진 YAML", "---\ntitle: [a\n---\n"],
  ])("%s이면 이유를 알려 준다", (_, source) => {
    expect(() => renderSource(source)).toThrow(SourceError);
  });
});
