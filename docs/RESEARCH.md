# CursorFlow 및 유사 앱 조사 (2026-12-06)

## 벤치마크: CursorFlow: Mouse Highlighter
- **형태와 가격:** macOS 14+ 메뉴바 앱. 무료 + Pro 일회성 $4.99. 2025년 4월 Product Hunt에 출시.
- **링크:** https://apps.apple.com/us/app/cursorflow/id6744538347, https://www.producthunt.com/posts/cursorflow
- **무료 기능:**
  - 커서 헤일로(링/원판, 크기·색·투명도 조절)
  - 클릭 리플과 클릭 사운드
  - Find My Cursor(흔들기 또는 단축키)
- **Pro 기능:**
  - 트레일(Lightning/Rainbow/Magic Wand)
  - 스포트라이트
  - 돋보기(1.5~6배)
  - 화면 그리기
  - 좌/우 클릭 색 분리
- **권한:** 손쉬운 사용·입력 모니터링 권한이 필요 없다고 주장.
- **동명 제품:** Framer 플러그인, cursorflow.js(npm), Cursor IDE용 CLI가 있음. 모두 이번 기획과는 무관.

## 유사 앱
| 이름 | 플랫폼 | 가격 | 차별점 |
|---|---|---|---|
| Presentify | macOS | $14.99 | 헤일로에 화면 주석 결합 |
| Mouseposé (Boinx) | macOS | 연 플랜(약 $9.99/년, 미확정) | 스포트라이트, 클릭 링, 키 입력 표시 |
| Cursor Pro | macOS | $14.99 | 하이라이트, 클릭 시각화, 돋보기 |
| Cursor Highlighter | macOS | $2.99 | 저가 단일 기능 |
| Screen Studio | macOS | $9~29/월 | 녹화 후 커서 효과·자동 줌 |
| Cursorful | Chrome / Mac / Win | Pro $79 | 자동 줌, 커서 스무딩 |
| PowerToys Mouse Utilities | Windows | 무료 | 하이라이터, Find My Mouse, 크로스헤어 |
| cursor-effects | 웹 JS | MIT | 웹용 장식 효과 |

## 사용자 불만과 요청 (차별화 기회)
- **세밀한 조절:** HEX와 컬러피커로 색 지정, 투명도·크기·페이드 정밀 조절.
- **단축키:** 기능별 켜고 끄기.
- **용도별 프리셋:** 녹화용·발표용 등 설정 저장, 앱에 따라 자동 전환.
- **멀티 모니터 안정성:** Presentify 돋보기가 보조 모니터에서 안 된다는 리뷰가 있음.
- **클릭 애니메이션:** 너무 약하다는 평이 있음.
- **무료 범위:** 무료로 쓸 수 있는 스타일이 더 많았으면 한다는 요청.
- **메뉴바 표시:** 메뉴바 라벨이 지나치게 크다는 지적.

리뷰 수가 적어 표본은 작다.

## 기술 (macOS)
- **오버레이 창:** 테두리 없는 투명 NSWindow에 `ignoresMouseEvents = true`.
  - 창 레벨을 높이고 collectionBehavior에 `canJoinAllSpaces`·`fullScreenAuxiliary`를 넣어 모든 Space와 전체화면 위에 띄운다.
  - 모니터마다 창을 하나씩 둔다.
- **마우스 좌표:** `NSEvent.addGlobalMonitorForEvents`로 받는다. 마우스 이벤트만이면 보통 별도 권한이 필요 없다.
- **키 입력 표시:** 손쉬운 사용 또는 입력 모니터링 권한이 필요하다. 그래서 MVP에서 제외를 권장한다.
- **알려진 이슈:** Sonoma에서 투명 창이 클릭을 통과시키지 않는 회귀가 보고됐다. 출처: https://developer.apple.com/forums/thread/737584
- **렌더링:** 파티클이 많으면 Core Animation이나 Metal을 쓴다.

## 확인 못 한 것
- CursorFlow 제작사의 실체.
- CursorFlow의 내부 구현.
- Mouseposé의 정확한 가격.
- Reddit 등 커뮤니티의 불만 글.
