import { parseBody, serializeBody, youtubeId } from './blocks.js';

const state = JSON.parse(document.getElementById('state').textContent);
const $ = (id) => document.getElementById(id);
const form = $('editor');
const { category, group, slug, sort, published } = form.elements;
const saveButton = form.querySelector('[type=submit]');
const preview = $('preview');

const { meta } = state;
// 영상을 하나만 적던 예전 형식도 같은 입력칸에서 고치도록 목록으로 옮깁니다.
for (const video of meta.videos ?? []) {
  if (!video.youtube) continue;
  video.clips = [{ youtube: video.youtube }, ...(video.clips ?? [])];
  delete video.youtube;
}
let bodyMode = 'blocks';
let markdown = '';
let blocks = parseBody(state.body);
let dirty = false;

/** 요소를 만듭니다. on으로 시작하는 값은 이벤트, 나머지는 속성입니다. */
function h(tag, props = {}, ...children) {
  const element = document.createElement(tag);
  for (const [key, value] of Object.entries(props)) {
    if (value === undefined || value === false) continue;
    if (key.startsWith('on')) element.addEventListener(key.slice(2), value);
    else if (key === 'value') element.value = value;
    else element.setAttribute(key, value === true ? '' : value);
  }
  element.append(...children.flat().filter((child) => child != null && child !== false));
  return element;
}

// ── 상태 표시와 서버 요청 ──
function showStatus(text, isError = false) {
  $('status').textContent = text;
  $('status').classList.toggle('error', isError);
}

async function request(method, url, body) {
  let response;
  try {
    response = await fetch(url, {
      method,
      headers: { 'x-admin': '1', ...(body instanceof FormData ? {} : { 'content-type': 'application/json' }) },
      body: body instanceof FormData ? body : JSON.stringify(body),
      redirect: 'error',
    });
  } catch {
    throw new Error('연결할 수 없습니다. 새 탭에서 관리 페이지를 열어 다시 로그인한 뒤 시도해 주세요.');
  }
  if (!response.ok) {
    const data = await response.json().catch(() => null);
    throw new Error(data?.error ?? `요청에 실패했습니다. (${response.status})`);
  }
  return response;
}

async function attempt(action) {
  try {
    return await action();
  } catch (error) {
    showStatus(error.message, true);
  }
}

// ── 미리보기 ──
const currentPath = () => (state.isHome ? '/' : `/${category.value}/${group.value}/${slug.value || 'preview'}/`);
const content = () => ({ meta, body: bodyMode === 'markdown' ? markdown : serializeBody(blocks) });

let previewTimer;
let previewRun = 0;
let previewScroll = 0;

async function updatePreview() {
  const run = ++previewRun;
  const body = { path: currentPath(), ...content() };
  if (!meta.title?.trim()) body.meta = { ...meta, title: '제목 없음' };
  $('address').textContent = body.path;
  try {
    const html = await (await request('POST', '/admin/api/preview', body)).text();
    if (run !== previewRun) return;
    preview.srcdoc = html;
    if ($('status').classList.contains('error')) showStatus(dirty ? '저장하지 않은 변경이 있습니다.' : '');
  } catch (error) {
    if (run === previewRun) showStatus(error.message, true);
  }
}
preview.addEventListener('load', () => preview.contentWindow.postMessage({ scrollY: previewScroll }, '*'));
addEventListener('message', (e) => {
  if (e.source === preview.contentWindow && typeof e.data?.scrollY === 'number') previewScroll = e.data.scrollY;
});

function changed() {
  dirty = true;
  showStatus('저장하지 않은 변경이 있습니다.');
  clearTimeout(previewTimer);
  previewTimer = setTimeout(updatePreview, 400);
}

// 지운 줄이나 블록을 한 번 되돌릴 수 있게 합니다.
let undo = null;
function offerUndo(message, restore) {
  undo = restore;
  changed();
  showStatus(message);
  $('undo').hidden = false;
}
function clearUndo() {
  undo = null;
  $('undo').hidden = true;
}
$('undo').addEventListener('click', () => {
  undo?.();
  clearUndo();
  changed();
});

// ── 파일 올리기 ──
const IMAGES = 'image/png,image/jpeg,image/webp,image/gif,image/avif';

function pickFile(accept) {
  const input = $('file');
  input.accept = accept;
  input.value = '';
  return new Promise((resolve) => {
    input.onchange = () => resolve(input.files[0]);
    input.click();
  });
}

async function upload(file) {
  showStatus('파일을 올리는 중입니다.');
  const body = new FormData();
  body.append('file', file);
  const { url } = await (await request('POST', '/admin/api/media', body)).json();
  showStatus('파일을 올렸습니다.');
  return url;
}

/** 작게 보이는 사진은 폭을 줄인 WebP로 올립니다. */
async function shrink(file, width = 800) {
  const image = await createImageBitmap(file);
  const scale = Math.min(1, width / image.width);
  const canvas = document.createElement('canvas');
  canvas.width = Math.round(image.width * scale);
  canvas.height = Math.round(image.height * scale);
  canvas.getContext('2d').drawImage(image, 0, 0, canvas.width, canvas.height);
  const blob = await new Promise((resolve) => canvas.toBlob(resolve, 'image/webp', 0.85));
  return new File([blob], 'thumbnail', { type: blob.type });
}

const baseName = (file) => file.name.replace(/\.[^.]+$/, '').replace(/[[\]]/g, '');

// ── 마크다운을 쓰는 칸 ── (execCommand를 써야 Ctrl+Z로 되돌릴 수 있습니다)
function insert(area, text) {
  area.focus();
  document.execCommand('insertText', false, text);
}

const insertFiles = (area, files) => attempt(async () => {
  for (const file of files) {
    const url = await upload(file);
    insert(area, `${file.type.startsWith('image/') ? '!' : ''}[${baseName(file)}](${url})\n`);
  }
});

function acceptFiles(area) {
  area.addEventListener('paste', (e) => {
    if (!e.clipboardData.files.length) return;
    e.preventDefault();
    insertFiles(area, [...e.clipboardData.files]);
  });
  area.addEventListener('dragover', (e) => {
    e.preventDefault();
    area.classList.add('drop');
  });
  area.addEventListener('dragleave', () => area.classList.remove('drop'));
  area.addEventListener('drop', (e) => {
    area.classList.remove('drop');
    if (!e.dataTransfer.files.length) return;
    e.preventDefault();
    insertFiles(area, [...e.dataTransfer.files]);
  });
}

function textTools(area) {
  const button = (label, make, name) => h('button', {
    type: 'button',
    title: name,
    'aria-label': name,
    onclick: () => insert(area, make(area.value.slice(area.selectionStart, area.selectionEnd))),
  }, label);
  const eachLine = (prefix) => (s) => (s || '항목').split('\n').map((line, i) => `${prefix(i)}${line}`).join('\n');
  const fileButton = (label, accept) => h('button', { type: 'button', onclick: async () => {
    const file = await pickFile(accept);
    if (file) insertFiles(area, [file]);
  } }, label);
  return [
    button(h('b', {}, 'B'), (s) => `**${s || '굵은 글자'}**`, '굵게'),
    button(h('i', {}, 'I'), (s) => `*${s || '기울인 글자'}*`, '기울임'),
    button(h('s', {}, 'S'), (s) => `~~${s || '지운 글자'}~~`, '취소선'),
    button('링크', (s) => `[${s || '링크 이름'}](https://)`),
    button('목록', eachLine(() => '- ')),
    button('번호', eachLine((i) => `${i + 1}. `)),
    button('인용', eachLine(() => '> ')),
    button('표', () => '\n\n| 제목 | 제목 |\n|---|---|\n| 내용 | 내용 |\n'),
    fileButton('이미지', IMAGES),
    fileButton('파일', `${IMAGES},application/pdf`),
  ];
}

// ── 정보 입력칸 ──
const PERSON = [
  { key: 'name', label: '이름', list: 'people' },
  { key: 'role', label: '역할', kind: 'tags', hint: '입력 후 Enter', list: 'roles' },
  { key: 'url', label: '주소', type: 'url', hint: 'https://...' },
];
const PROFILE = [
  ...PERSON,
  { key: 'image', label: '프로필 사진', kind: 'avatar' },
  { key: 'note', label: '비고' },
];

const FIELDS = {
  author: { label: '이름' },
  title: { label: '제목', required: true },
  subtitle: { label: '한 줄 소개' },
  menu: { label: '메뉴에 보일 짧은 이름', hint: '비우면 제목을 씁니다' },
  thumbnail: { label: '썸네일', kind: 'thumbnail' },
  youtube_id: { label: '유튜브 영상', hint: '영상 주소를 붙여 넣으세요', clean: youtubeId },
  period: { label: '개발 기간', hint: '2026.01 ~ 2026.02 (약 2개월)' },
  members: { label: '인원', hint: '1인 개발' },
  role: { label: '담당' },
  tech: { label: '기술 스택', kind: 'tags', hint: '입력 후 Enter' },
  github: { label: '소스코드 주소', type: 'url', hint: 'https://github.com/...' },
  date: { label: '기간', hint: '2026.01.01 ~ 2026.01.31' },
  state: { label: '상태', kind: 'select', options: ['In-Progress', 'Updating', 'Live', 'Delivered'] },
  team: { label: '제작', kind: 'rows', columns: PROFILE, roster: true },
  credits: { label: '크레딧', kind: 'rows', columns: PROFILE, roster: true },
  link: {
    label: '링크',
    kind: 'rows',
    columns: [{ key: 'name', label: '이름' }, { key: 'url', label: '주소', type: 'url' }],
    presets: ['GitHub', 'Modrinth', 'CurseForge', '웹사이트'].map((name) => ({ name })),
  },
  copyright: { label: '저작권', kind: 'rows', columns: PERSON, roster: true },
  videos: {
    label: '회차',
    kind: 'rows',
    columns: [
      { key: 'date', label: '날짜' },
      { key: 'title', label: '회차 제목' },
      { key: 'member', label: '멤버' },
      { key: 'desc', label: '설명', wide: true },
      { key: 'clips', label: '영상 (두 개 이상이면 옆으로 넘겨 봅니다)', kind: 'clips', wide: true },
    ],
  },
  history: { label: '이력', kind: 'rows', columns: [{ key: 'date', label: '날짜' }, { key: 'text', label: '내용' }] },
};

const COMMON = ['title', 'subtitle', 'menu', 'thumbnail'];
const VISIBLE = {
  home: ['author', 'role', 'tech', 'history', 'title'],
  minecraft: [...COMMON, 'date', 'state', 'link', 'team', 'credits', 'copyright', 'videos'],
  project: [...COMMON, 'youtube_id', 'period', 'members', 'role', 'tech', 'github', 'team', 'credits'],
};
/** 기본 탭이 아닌 곳에 두는 항목 */
const TAB_OF = { team: 'people', credits: 'people', copyright: 'people', videos: 'videos' };

const isEmpty = (value) => value === undefined || value === '' || (Array.isArray(value) && value.length === 0);

function textInput(target, { key, label, type, hint, required, clean, list }) {
  const input = h('input', {
    type: type ?? 'text',
    value: target[key] ?? '',
    placeholder: hint,
    required,
    list,
    autocomplete: 'off',
    'aria-label': label,
    oninput: () => { target[key] = clean ? clean(input.value) : input.value; },
    onchange: clean && (() => { input.value = target[key]; }),
  });
  return input;
}

/** 목록에서 한 칸 위로 올리거나 지우는 버튼 */
function listButtons(list, index, render, name) {
  return [
    h('button', { type: 'button', class: 'icon', title: '위로', 'aria-label': `${name} 위로`, disabled: index === 0, onclick: () => {
      list.splice(index - 1, 2, list[index], list[index - 1]);
      render();
      changed();
    } }, '↑'),
    h('button', { type: 'button', class: 'icon', title: '삭제', 'aria-label': `${name} 삭제`, onclick: () => {
      const [removed] = list.splice(index, 1);
      render();
      offerUndo(`${name}을(를) 지웠습니다.`, () => {
        list.splice(index, 0, removed);
        render();
      });
    } }, '×'),
  ];
}

/** 태그를 넣고 빼는 칸. 값은 read로 읽고 write로 바꿉니다. */
function tagInput({ label, hint, list }, read, write) {
  const box = h('div', { class: 'tags' });
  const render = (focus) => {
    const tags = read();
    const add = () => {
      const added = input.value.split(',').map((t) => t.trim()).filter((t) => t && !tags.includes(t));
      if (!added.length) return false;
      write([...tags, ...added]);
      changed();
      return true;
    };
    const input = h('input', {
      placeholder: hint, list, 'aria-label': `${label} 추가`, autocomplete: 'off',
      onkeydown: (e) => {
        if (e.isComposing || (e.key !== 'Enter' && e.key !== ',')) return;
        e.preventDefault();
        if (add()) render(true);
      },
      onblur: () => { if (add()) render(); },
    });
    box.replaceChildren(
      ...tags.map((tag, i) => h('span', { class: 'tag' }, tag,
        h('button', { type: 'button', 'aria-label': `${tag} 빼기`, onclick: () => {
          write(tags.filter((_, j) => j !== i));
          render(true);
          changed();
        } }, '×'))),
      input,
    );
    if (focus) input.focus();
  };
  render();
  return box;
}

const tagsField = (key, field) => tagInput(field, () => meta[key] ?? [], (tags) => { meta[key] = tags; });

/** 주소를 붙여 넣거나 파일을 올리는 프로필 사진 칸 */
function avatarInput(row, column) {
  const input = textInput(row, { ...column, type: 'text', hint: '사진 주소' });
  const image = h('img', { alt: '' });
  const show = () => {
    image.hidden = !row.image;
    if (row.image) image.src = row.image;
  };
  input.addEventListener('input', show);
  show();
  const button = h('button', { type: 'button', class: 'button', onclick: () => attempt(async () => {
    const file = await pickFile('image/png,image/jpeg,image/webp');
    if (!file) return;
    row.image = input.value = await upload(await shrink(file, 160));
    show();
    changed();
  }) }, '올리기');
  return h('div', { class: 'avatar' }, image, input, button);
}

const splitRoles = (role) => (role ?? '').split(',').map((part) => part.trim()).filter(Boolean);

const CLIP = [
  { key: 'youtube', label: '유튜브 주소', hint: '영상 주소를 붙여 넣으세요', clean: youtubeId },
  { key: 'name', label: '누구의 영상', hint: '비워도 됩니다', list: 'people' },
  { key: 'title', label: '영상 제목', hint: '비워도 됩니다' },
];

/** 한 회차에 영상을 여러 개 넣는 칸 */
function clipsInput(row, { key }) {
  const box = h('div', { class: 'clips' });
  const render = () => {
    const clips = row[key] ?? [];
    box.replaceChildren(
      ...clips.map((clip, i) => h('div', { class: 'clip' },
        h('div', { class: 'cells' }, CLIP.map((column) => h('label', { class: 'cell' }, column.label, textInput(clip, column)))),
        h('div', { class: 'row-buttons' }, listButtons(clips, i, render, `영상 ${i + 1}번`)))),
      h('button', { type: 'button', class: 'add', onclick: () => {
        (row[key] ??= []).push({});
        render();
        changed();
        box.querySelector('.clip:nth-last-child(2) input').focus();
      } }, '+ 영상 추가'),
    );
  };
  render();
  return box;
}

function columnInput(row, column) {
  if (column.kind === 'clips') return clipsInput(row, column);
  if (column.kind === 'tags') return tagInput(column, () => splitRoles(row[column.key]), (tags) => { row[column.key] = tags.join(', '); });
  if (column.kind === 'avatar') return avatarInput(row, column);
  return textInput(row, column);
}

function rowsField(key, { label, columns, presets = [], roster = false }) {
  const box = h('div', { class: 'rows' });
  const add = (row) => {
    (meta[key] ??= []).push(row);
    render();
    changed();
    const inputs = [...box.querySelectorAll('.row:nth-last-child(2) input')];
    (inputs.find((input) => !input.value) ?? inputs[0]).focus();
  };
  const fillKnown = (row) => {
    const known = state.people[row.name];
    let filled = false;
    for (const { key: column } of columns) {
      if (!known?.[column] || row[column]) continue;
      row[column] = known[column];
      filled = true;
    }
    return filled;
  };
  const render = () => {
    const rows = meta[key] ?? [];
    box.replaceChildren(
      ...rows.map((row, i) => {
        const inputs = columns.map((column) => {
          const control = columnInput(row, column);
          // 태그와 사진 칸에는 버튼이 들어 있어 label로 감싸지 않습니다.
          return h(column.kind ? 'div' : 'label', { class: column.wide ? 'cell wide' : 'cell' }, column.label, control);
        });
        // 전에 쓴 이름을 적으면 비어 있는 주소와 사진을 채워 줍니다.
        if (roster) {
          inputs[0].addEventListener('change', () => {
            if (fillKnown(row)) {
              render();
              changed();
            }
          });
        }
        return h('div', { class: 'row' },
          h('div', { class: 'cells' }, inputs),
          h('div', { class: 'row-buttons' }, listButtons(rows, i, render, `${label} ${i + 1}번`)));
      }),
      h('div', { class: 'adds' },
        roster && Object.keys(state.people).length > 0 && h('select', {
          class: 'add', 'aria-label': `${label} 명단에서 고르기`,
          onchange: (e) => {
            const row = { name: e.target.value };
            fillKnown(row);
            add(row);
          },
        }, new Option('명단에서 고르기', ''), Object.keys(state.people).map((name) => new Option(name))),
        presets.map((preset) => h('button', { type: 'button', class: 'add', onclick: () => add({ ...preset }) }, `+ ${preset.name}`)),
        h('button', { type: 'button', class: 'add', onclick: () => add({}) }, presets.length || roster ? '+ 직접 입력' : `+ ${label} 추가`)),
    );
  };
  render();
  return box;
}

function thumbnailField(key) {
  const box = h('div', { class: 'thumbnail' });
  const set = (url) => {
    meta[key] = url;
    render();
    changed();
  };
  const render = () => box.replaceChildren(
    ...(meta[key] ? [h('img', { src: meta[key], alt: '지금 썸네일' })] : [h('span', { class: 'hint' }, '없으면 유튜브 썸네일을 씁니다')]),
    h('button', { type: 'button', class: 'button', onclick: () => attempt(async () => {
      const file = await pickFile('image/png,image/jpeg,image/webp');
      if (file) set(await upload(await shrink(file)));
    }) }, meta[key] ? '이미지 바꾸기' : '이미지 고르기'),
    ...(meta[key] ? [h('button', { type: 'button', class: 'button', onclick: () => set('') }, '빼기')] : []),
  );
  render();
  return box;
}

function selectField(key, { options, label }) {
  const current = meta[key] ?? '';
  const values = ['', ...options, ...(current && !options.includes(current) ? [current] : [])];
  return h('select', { 'aria-label': label, onchange: (e) => { meta[key] = e.target.value; } },
    values.map((value) => new Option(value || '표시 안 함', value, false, value === current)));
}

function renderInfo() {
  const kind = state.isHome ? 'home' : category.value === 'minecraft' ? 'minecraft' : 'project';
  // 다른 분류의 항목이라도 값이 있으면 보여 줘서, 모르는 사이에 남지 않게 합니다.
  const keys = [...VISIBLE[kind], ...Object.keys(FIELDS).filter((key) => !VISIBLE[kind].includes(key) && !isEmpty(meta[key]))];
  const fields = { basic: [], people: [], videos: [] };
  for (const key of keys) {
    const field = { ...FIELDS[key], key };
    if (state.isHome && key === 'title') field.label = '브라우저 탭 제목';
    if (state.isHome && key === 'role') field.label = '한 줄 소개';
    const custom = { rows: rowsField, tags: tagsField, thumbnail: thumbnailField }[field.kind];
    const label = h('span', { class: field.required ? 'label required' : 'label' }, field.label);
    fields[TAB_OF[key] ?? 'basic'].push(custom
      ? h('div', { class: 'field wide' }, label, custom(key, field))
      : h('label', { class: 'field' }, label, field.kind === 'select' ? selectField(key, field) : textInput(meta, field)));
  }
  for (const [tab, items] of Object.entries(fields)) {
    $(`info-${tab}`).replaceChildren(...items);
    $(`tab-${tab}`).hidden = items.length === 0;
  }
}

// ── 본문 블록 ──
const LANGUAGES = [['cpp', 'C++ / HLSL'], ['csharp', 'C#'], ['java', 'Java'], ['javascript', 'JavaScript'], ['json', 'JSON'], ['yaml', 'YAML'], ['', '일반 글자']];

const BLOCKS = {
  text: { label: '글', make: () => ({ type: 'text', text: '' }) },
  heading: { label: '제목', make: () => ({ type: 'heading', level: 2, text: '' }) },
  code: { label: '코드', make: () => ({ type: 'code', file: '', note: '', language: 'cpp', code: '' }) },
  image: { label: '이미지', make: () => ({ type: 'image', alt: '', url: '' }) },
  video: { label: '영상', make: () => ({ type: 'video', youtube: '', title: '' }) },
};

const areaFor = (block, key, props) => {
  const area = h('textarea', {
    spellcheck: 'false', rows: Math.min(24, Math.max(3, block[key].split('\n').length)), value: block[key],
    oninput: () => { block[key] = area.value; }, ...props,
  });
  return area;
};

const labelled = (label, control, className) => h('label', { class: className }, label, control);

const EDITORS = {
  text(block) {
    const area = areaFor(block, 'text', { 'aria-label': '글', placeholder: '내용을 적어 주세요. 이미지를 붙여 넣거나 끌어다 놓아도 됩니다.' });
    acceptFiles(area);
    return { tools: textTools(area), body: [area] };
  },
  heading(block) {
    const level = h('select', { 'aria-label': '제목 크기', onchange: () => { block.level = Number(level.value); } },
      new Option('큰 제목', '2', false, block.level === 2), new Option('작은 제목', '3', false, block.level === 3));
    return { body: [h('div', { class: 'inline' }, level, textInput(block, { key: 'text', label: '제목', hint: '제목' }))] };
  },
  code(block) {
    const known = LANGUAGES.some(([value]) => value === block.language);
    const options = known ? LANGUAGES : [...LANGUAGES, [block.language, block.language]];
    const language = h('select', { onchange: () => { block.language = language.value; } },
      options.map(([value, label]) => new Option(label, value, false, value === block.language)));
    const area = areaFor(block, 'code', { class: 'mono', 'aria-label': '코드', placeholder: '코드를 붙여 넣으세요' });
    return { body: [
      h('div', { class: 'cells' },
        labelled('파일 이름', textInput(block, { key: 'file', label: '파일 이름', hint: '비우면 펼친 채로 보입니다' })),
        labelled('설명', textInput(block, { key: 'note', label: '설명' })),
        labelled('언어', language)),
      area,
    ] };
  },
  image(block) {
    const box = h('div', { class: 'thumbnail' });
    const render = () => box.replaceChildren(
      ...(block.url ? [h('img', { src: block.url, alt: '' })] : []),
      h('button', { type: 'button', class: 'button', onclick: () => attempt(async () => {
        const file = await pickFile(IMAGES);
        if (!file) return;
        block.url = await upload(file);
        render();
        changed();
      }) }, block.url ? '이미지 바꾸기' : '이미지 고르기'),
      labelled('이미지 설명', textInput(block, { key: 'alt', label: '이미지 설명' }), 'grow'),
    );
    render();
    return { body: [box] };
  },
  video(block) {
    return { body: [h('div', { class: 'cells' },
      labelled('유튜브 주소', textInput(block, { key: 'youtube', label: '유튜브 주소', clean: youtubeId })),
      labelled('제목', textInput(block, { key: 'title', label: '제목' })))] };
  },
};

function renderBlocks(focusIndex) {
  if (state.isHome) return;
  const adder = (index) => h('div', { class: index === blocks.length ? 'adder last' : 'adder' },
    h('span', {}, index === blocks.length ? '블록 추가' : '여기에 추가'),
    Object.values(BLOCKS).map(({ label, make }) => h('button', { type: 'button', onclick: () => {
      blocks.splice(index, 0, make());
      renderBlocks(index);
      changed();
    } }, label)));
  $('blocks').replaceChildren(...blocks.flatMap((block, i) => {
    const { label } = BLOCKS[block.type];
    const { tools = [], body } = EDITORS[block.type](block);
    return [
      adder(i),
      h('div', { class: `block block-${block.type}` },
        h('div', { class: 'block-head' },
          h('span', { class: 'label' }, label),
          h('div', { class: 'block-tools' }, tools),
          listButtons(blocks, i, renderBlocks, `${label} 블록`)),
        body),
    ];
  }), adder(blocks.length));
  if (typeof focusIndex === 'number') {
    const added = $('blocks').querySelectorAll('.block')[focusIndex];
    added.querySelector('textarea, input, .button')?.focus();
  }
}

// ── 분류와 그룹 ──
function fillGroups(selected) {
  group.replaceChildren(...state.groups[category.value].map((name) =>
    new Option(name[0].toUpperCase() + name.slice(1), name, false, name === selected)));
}

/** 새 글이면 분류에 맞는 기본값을 채웁니다. 직접 고친 값은 건드리지 않습니다. */
function applyDefaults(previous) {
  if (state.id !== null) return;
  for (const [key, value] of Object.entries(state.defaults[previous] ?? {})) {
    if (JSON.stringify(meta[key]) === JSON.stringify(value)) delete meta[key];
  }
  for (const [key, value] of Object.entries(state.defaults[category.value])) {
    if (isEmpty(meta[key])) meta[key] = structuredClone(value);
  }
}

if (!state.isHome) {
  fillGroups(state.group);
  applyDefaults();
  let previous = category.value;
  category.addEventListener('change', () => {
    fillGroups();
    applyDefaults(previous);
    renderInfo();
    previous = category.value;
  });
}

// ── 탭과 보기 방식 ──
function press(attribute, value) {
  form.querySelectorAll(`button[data-${attribute}]`).forEach((button) => {
    button.setAttribute('aria-pressed', String(button.dataset[attribute] === value));
  });
}

const tabs = [...form.querySelectorAll('[role=tab]')];
function showTab(id) {
  for (const tab of tabs) {
    const selected = tab.dataset.tab === id;
    tab.setAttribute('aria-selected', String(selected));
    tab.tabIndex = selected ? 0 : -1;
    $(`panel-${tab.dataset.tab}`).hidden = !selected;
  }
}
tabs.forEach((tab) => {
  tab.addEventListener('click', () => showTab(tab.dataset.tab));
  tab.addEventListener('keydown', (e) => {
    const step = { ArrowLeft: -1, ArrowRight: 1 }[e.key];
    if (!step) return;
    const visible = tabs.filter((t) => !t.hidden);
    const next = visible.at((visible.indexOf(tab) + step) % visible.length);
    showTab(next.dataset.tab);
    next.focus();
  });
});

function showView(view) {
  form.dataset.view = view;
  press('view', view);
}
form.querySelectorAll('button[data-view]').forEach((button) => {
  button.addEventListener('click', () => showView(button.dataset.view));
});

// 비어 있는 필수 칸이 다른 탭에 있으면 그 탭을 열어 줍니다.
form.addEventListener('invalid', (e) => {
  showTab(e.target.closest('[role=tabpanel]').id.replace('panel-', ''));
  if (form.dataset.view === 'preview') showView('edit');
}, true);

// ── 본문을 블록과 마크다운으로 오가기 ──
function showBody(next) {
  if (next === bodyMode) return;
  if (next === 'markdown') {
    markdown = serializeBody(blocks);
    const area = h('textarea', { class: 'mono wrap', 'aria-label': '본문 마크다운', spellcheck: 'false', value: markdown, oninput: () => { markdown = area.value; } });
    acceptFiles(area);
    const snippet = (label, block) => h('button', { type: 'button', onclick: () => insert(area, `\n\n${serializeBody([block])}\n`) }, label);
    $('markdown').replaceChildren(h('div', { class: 'block-tools' },
      snippet('제목', { type: 'heading', level: 2, text: '제목' }),
      textTools(area),
      snippet('접는 코드', { type: 'code', file: '파일 이름', note: '설명', language: 'cpp', code: '// 코드' })), area);
  } else {
    blocks = parseBody(markdown);
    renderBlocks();
  }
  bodyMode = next;
  $('blocks').hidden = next !== 'blocks';
  $('markdown').hidden = next !== 'markdown';
  press('body', next);
  clearUndo();
}
form.querySelectorAll('[data-body]').forEach((button) => {
  button.addEventListener('click', () => showBody(button.dataset.body));
});

// ── 저장과 삭제 ──
form.addEventListener('input', (e) => {
  if (e.target.id !== 'file') changed();
});
form.addEventListener('keydown', (e) => {
  // 입력칸에서 Enter를 눌렀을 때 실수로 저장되지 않게 합니다.
  if (e.key === 'Enter' && e.target.tagName === 'INPUT') e.preventDefault();
});
form.addEventListener('submit', async (e) => {
  e.preventDefault();
  const sent = JSON.stringify(content());
  saveButton.disabled = true;
  await attempt(async () => {
    const body = {
      ...content(),
      path: currentPath(),
      sort: state.isHome ? 0 : Number(sort.value),
      published: state.isHome || published.checked,
      version: state.version,
    };
    const saved = await (state.id === null
      ? await request('POST', '/admin/api/pages', body)
      : await request('PUT', `/admin/api/pages/${state.id}`, body)).json();
    dirty = sent !== JSON.stringify(content());
    if (state.id === null) {
      dirty = false;
      location.replace(`/admin/edit/${saved.id}`);
      return;
    }
    state.version = saved.version;
    clearUndo();
    showStatus(body.published ? '저장했습니다. 사이트에 바로 반영됩니다.' : '저장했습니다. 비공개라 사이트에는 보이지 않습니다.');
  });
  saveButton.disabled = false;
});

$('delete')?.addEventListener('click', () => {
  if (!confirm('이 프로젝트를 삭제할까요? 되돌릴 수 없습니다. 잠시 숨기려면 "공개"를 끄고 저장하세요.')) return;
  attempt(async () => {
    await request('DELETE', `/admin/api/pages/${state.id}`, {});
    dirty = false;
    location.href = '/admin/';
  });
});

addEventListener('keydown', (e) => {
  if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 's') {
    e.preventDefault();
    form.requestSubmit();
  }
});
addEventListener('beforeunload', (e) => {
  if (dirty) e.preventDefault();
});

renderInfo();
renderBlocks();
showTab('basic');
updatePreview();
