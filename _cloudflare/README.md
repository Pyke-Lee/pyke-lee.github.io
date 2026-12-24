# pyke.kr 포트폴리오

Cloudflare Workers에서 도는 포트폴리오 사이트와 관리 페이지입니다. TypeScript와 Hono로 만들었습니다.

- 글과 정보는 **D1**(데이터베이스), 이미지는 **R2**(파일 저장소)에 저장합니다.
- `/admin/`에서 입력칸이나 마크다운으로 추가, 수정, 삭제하며 저장하면 빌드 없이 바로 반영됩니다.
- 기존 Jekyll 사이트의 디자인과 프로젝트 주소를 그대로 씁니다.

폴더 이름이 `_`로 시작해서 Jekyll은 이 폴더를 무시합니다. 옮기기 전까지 기존 사이트에 영향이 없습니다.

## 내 PC에서 보기

Node.js 22 이상이 필요합니다.

```
npm install
copy .dev.vars.example .dev.vars
npm run setup:local
npm run dev
```

`http://localhost:8787/`이 사이트, `http://localhost:8787/admin/`이 관리 페이지입니다. 여기서 고친 내용은 내 PC에만 저장됩니다.

## Cloudflare에 처음 올리기

1. 로그인하고 저장소를 만듭니다. R2는 Cloudflare 대시보드에서 먼저 켜야 할 수 있습니다.
   ```
   npx wrangler login
   npx wrangler d1 create portfolio
   npx wrangler r2 bucket create portfolio-media
   ```
2. 출력된 `database_id`를 `wrangler.jsonc`에 넣습니다.
3. 기존 프로젝트를 옮깁니다.
   ```
   npm run setup:remote
   ```
4. 배포합니다. `pyke.kr`과 `admin.pyke.kr`에 바로 연결됩니다. `www.pyke.kr`로 들어오면 `pyke.kr`로 넘어갑니다.
   ```
   npm run deploy
   ```
   `pyke.kr`이 다른 곳(GitHub Pages 등)을 가리키는 DNS 레코드가 있으면 바꿀지 물어봅니다. 되돌릴 때를 위해 기존 레코드를 먼저 적어 두세요.

## 관리 페이지 로그인 켜기 (Cloudflare Access)

1. Cloudflare 대시보드의 Zero Trust > Access > Applications에서 self-hosted 앱을 만듭니다. 주소는 `admin.pyke.kr`, 정책은 Allow에 본인 이메일만 넣습니다.
2. `wrangler.jsonc`에 값을 넣고 `npm run deploy`를 실행합니다.
   - `ACCESS_TEAM_DOMAIN`: `https://팀이름.cloudflareaccess.com`
   - `ACCESS_AUD`: 1번 앱의 AUD 값

두 값이 비어 있거나 로그인 서명이 맞지 않으면 관리 페이지는 열리지 않습니다. `pyke.kr/admin/`은 없는 페이지로 나옵니다.

## 글 쓰기

관리 페이지는 탭으로 나뉩니다. 영상 탭은 Minecraft 분류에만 나옵니다. 한 회차에 영상을 여러 개 넣으면 공개 페이지에서 옆으로 넘겨 봅니다.

- **기본, 인물, 영상:** 입력칸을 채웁니다. 인물은 명단에서 고르면 주소와 사진이 함께 채워집니다. 사진이나 비고가 있으면 공개 페이지에 카드로 나옵니다.
- **본문:** 글, 제목, 코드, 이미지, 영상 블록을 쌓거나, 마크다운으로 바꿔 직접 씁니다. 언제든 오갈 수 있습니다.

저장할 때는 아래 형식의 마크다운 하나로 합쳐집니다. `seed/content`의 파일도 같은 형식입니다.

| 항목 | 뜻 |
|---|---|
| `title` | 제목 (필수) |
| `subtitle` | 한 줄 소개 |
| `menu` | 메뉴에 보일 짧은 이름 |
| `thumbnail` | 카드 이미지. 없으면 유튜브 썸네일을 씁니다 |
| `youtube_id`, `period`, `members`, `role`, `tech`, `github` | 주로 WinAPI, DirectX, Unity 프로젝트에 씁니다 |
| `date`, `state`, `team`, `credits`, `link`, `copyright`, `videos` | 주로 Minecraft 프로젝트에 씁니다 |

분류를 늘리려면 `src/categories.ts`를 고칩니다.

## 명령어

| 명령 | 하는 일 |
|---|---|
| `npm run dev` | 내 PC에서 실행 |
| `npm run check` | 타입 검사 |
| `npm test` | 테스트 |
| `npm run seed` | `seed/content`에서 `seed/seed.sql`을 다시 만들기 |
| `npm run deploy` | Cloudflare에 배포 |
