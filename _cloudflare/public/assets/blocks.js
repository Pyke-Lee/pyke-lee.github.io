// 마크다운 본문을 블록으로 나누고 다시 합칩니다.
// 블록으로 표현할 수 없는 내용은 모두 "글" 블록에 원문 그대로 남겨서 사라지지 않게 합니다.

const escapeHtml = (s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');
const unescapeHtml = (s) => s.replaceAll('&lt;', '<').replaceAll('&gt;', '>').replaceAll('&quot;', '"').replaceAll('&amp;', '&');

const FENCE = '(`{3,})([\\w+#-]*)\\n([\\s\\S]*?)\\n?\\2';
const PATTERNS = [
  {
    regex: new RegExp(`^<details class="code-block">\\n<summary>([^<\\n]*?)(?: ?<span class="file-badge">([^<\\n]*)</span>)?</summary>\\n\\n${FENCE.replace('\\2', '\\3')}\\n\\n</details>(?=\\n|$)`),
    read: ([, file, note = '', , language, code]) => ({ type: 'code', file: unescapeHtml(file), note: unescapeHtml(note), language, code }),
    // 파일 이름이 비어 있으면 펼친 코드가 되므로, 그런 원문은 글로 둡니다.
    accept: ([, file]) => file.trim() !== '',
  },
  {
    regex: new RegExp(`^${FENCE.replace('\\2', '\\1')}(?=\\n|$)`),
    read: ([, , language, code]) => ({ type: 'code', file: '', note: '', language, code }),
  },
  {
    regex: /^(#{2,3}) +([^\n]+?)(?=\n|$)/,
    read: ([, marks, text]) => ({ type: 'heading', level: marks.length, text }),
  },
  {
    regex: /^!\[([^\]\n]*)\]\(([^)\s]+)\)(?=\n\n|\n?$)/,
    read: ([, alt, url]) => ({ type: 'image', alt, url }),
    needsBlankBefore: true,
  },
  {
    regex: /^<div class="video-wrap"><iframe src="https:\/\/www\.youtube-nocookie\.com\/embed\/([\w-]+)\?rel=0" title="([^"\n]*)" loading="lazy" allowfullscreen><\/iframe><\/div>(?=\n\n|\n?$)/,
    read: ([, youtube, title]) => ({ type: 'video', youtube, title: unescapeHtml(title) }),
  },
];

export function parseBody(body) {
  const blocks = [];
  let rest = body.replaceAll('\r\n', '\n').trim();
  let text = [];
  const flush = () => {
    const value = text.join('\n').replace(/^\n+|\s+$/g, '');
    if (value) blocks.push({ type: 'text', text: value });
    text = [];
  };

  while (rest) {
    let found = null;
    for (const { regex, read, accept, needsBlankBefore } of PATTERNS) {
      const match = regex.exec(rest);
      if (!match || (accept && !accept(match))) continue;
      if (needsBlankBefore && text.length && text.at(-1) !== '') continue;
      found = { block: read(match), length: match[0].length };
      break;
    }
    if (found) {
      flush();
      blocks.push(found.block);
      rest = rest.slice(found.length).replace(/^\n+/, '');
      continue;
    }
    // 다른 HTML 접기 영역이나 ~~~ 코드는 안을 나누지 않고 통째로 옮깁니다.
    const whole = /^<details[\s\S]*?\n<\/details>[^\n]*|^(~{3,})[\s\S]*?\n\1[^\n]*|^[^\n]*/.exec(rest)[0];
    text.push(whole);
    rest = rest.slice(whole.length).replace(/^\n/, '');
  }
  flush();
  return blocks;
}

function serializeBlock(block) {
  switch (block.type) {
    case 'heading':
      return block.text.trim() && `${'#'.repeat(block.level)} ${block.text.trim()}`;
    case 'image':
      return block.url.trim() && `![${block.alt.replace(/[[\]\n]/g, ' ').trim()}](${encodeURI(decodeURI(block.url.trim())).replace(/[()]/g, escape)})`;
    case 'video':
      return block.youtube && `<div class="video-wrap"><iframe src="https://www.youtube-nocookie.com/embed/${block.youtube}?rel=0" title="${escapeHtml(block.title)}" loading="lazy" allowfullscreen></iframe></div>`;
    case 'code': {
      if (!block.code.trim() && !block.file.trim()) return '';
      const longest = Math.max(2, ...(block.code.match(/`+/g) ?? []).map((ticks) => ticks.length));
      const fence = '`'.repeat(longest + 1);
      const code = `${fence}${block.language}\n${block.code}\n${fence}`;
      if (!block.file.trim()) return code;
      const note = block.note.trim() && ` <span class="file-badge">${escapeHtml(block.note.trim())}</span>`;
      return `<details class="code-block">\n<summary>${escapeHtml(block.file.trim())}${note}</summary>\n\n${code}\n\n</details>`;
    }
    default:
      return block.text.trim() && block.text.replace(/^\n+|\s+$/g, '');
  }
}

export const serializeBody = (blocks) => blocks.map(serializeBlock).filter(Boolean).join('\n\n');

/** 유튜브 주소를 통째로 붙여 넣어도 영상 ID만 남깁니다. */
export function youtubeId(input) {
  const text = input.trim();
  const match = /(?:youtu\.be\/|[?&]v=|\/(?:embed|shorts|live)\/)([\w-]{11})/.exec(text);
  return match ? match[1] : text.replace(/[^\w-]/g, '');
}
