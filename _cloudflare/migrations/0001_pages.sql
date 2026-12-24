CREATE TABLE pages (
  id         INTEGER PRIMARY KEY,
  path       TEXT    NOT NULL UNIQUE,          -- 예: /directx/team/tales_of_arise/
  title      TEXT    NOT NULL,
  source     TEXT    NOT NULL,                 -- 관리 페이지에서 편집하는 마크다운 원본
  meta       TEXT    NOT NULL,                 -- 원본 앞부분(front matter)을 JSON으로 바꾼 값
  html       TEXT    NOT NULL,                 -- 저장할 때 미리 변환해 둔 본문
  published  INTEGER NOT NULL DEFAULT 0,
  sort       INTEGER NOT NULL DEFAULT 0,
  version    INTEGER NOT NULL DEFAULT 1,       -- 두 창에서 동시에 고칠 때 덮어쓰기를 막는 용도
  updated_at TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%SZ', 'now'))
);
