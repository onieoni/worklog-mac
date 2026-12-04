# 작업일지 (macOS)

SwiftUI로 만든 로컬 작업일지. macOS 14 이상 및 Swift 6을 지원하는 Command Line Tools로 빌드한다.

```sh
./test.sh
./build.sh
open build/WorkLog.app
```

- **검색:** 날짜 제목의 Markdown 파일을 읽어 제목·프로젝트·날짜·본문을 검색한다. 왼쪽에서 프로젝트·기간을 좁힌다.
- **달력:** 월간 기록 건수와 날짜별 작업. 작업이 여러 날에 걸친 경우 앱에 확정된 작업은 해당 날짜에서 모두 열 수 있다.
- **검토 대기:** 최근 7일 날짜 폴더의 일반 Codex 세션 중 최대 40개, 파일당 약 18 MB 미만을 읽는다. 마지막 답변의 명시적인 작업 결과를 후보로 분류하는 규칙 기반 초안이며 전체 완료 판정이나 배포 증명이 아니다. 이전 날짜에 시작된 세션이나 다른 기기 기록은 이 범위에서 놓칠 수 있다.
- **검토:** 제목과 요약을 수정해 앱에서 확정하거나 건너뛴다. 저장 파일은 로컬 Application Support 아래에만 둔다. 같은 단계는 다시 묻지 않고, 더 높은 단계가 새로 확인되면 다시 검토할 수 있다. 이후 원본 자동 저장, 클라우드 전송, 백그라운드 실행, 보고서는 이번 버전에 포함하지 않는다.
- **원본:** 기존 Work Logs 폴더와 Codex의 세션 파일은 읽기 전용이다. 처음 열면 옵시디언의 Work Logs 폴더를 선택한다. 앱 상단의 폴더 버튼으로 Work Logs를 바꿀 수 있다. 샘플 화면은 원본 자료 없이 볼 수 있으며 리뷰를 저장하지 않는다. 외부 모델/API·서버를 호출하지 않는다. 앱이나 macOS가 폴더 접근을 거부하면 상태를 표시한다.
- **바탕화면 위젯:** 새로 빌드한 앱을 한 번 연 다음 바탕화면 우클릭 → 위젯 편집 → 작업일지에서 추가한다. 서울 기준 날짜와 그날 달력의 기록 건수를 보여주며, 클릭하면 표시된 날짜의 달력을 연다. 앱이 기록을 다시 읽거나 검토를 확정하면 요약을 갱신한다. OS가 실제 위젯 갱신 시점을 결정하며, 새 날짜의 건수가 아직 없으면 새로고침 안내를 표시한다. 앱과 위젯 사이에 날짜·건수만 로컬로 공유한다.
- **위젯 서명:** 기본 로컬 서명으로 앱과 위젯을 빌드할 수 있지만, macOS 15 이상에서는 공유 컨테이너가 차단되어 위젯에 건수가 표시되지 않을 수 있다. 맥에 유효한 Apple Development 서명이 준비되어 있으면 `WORKLOG_TEAM_ID=팀ID WORKLOG_SIGN_IDENTITY='Apple Development: 이름' ./build.sh`로 앱과 확장을 같은 팀으로 서명한다.
- **검증:** `./test.sh`는 가짜 자료로 파싱·한국 날짜·후보 분리·실패 제외·중복 억제·단계 변경 재검토를 검사한다. `./test.sh --probe-local` 진단은 기존 자료를 읽고 건수만 출력한다. 파일에는 쓰지 않는다.

### macOS Desktop widget: Xcode build

Use the native `WorkLog.xcodeproj` when installing the desktop widget.
Build the host target `WorkLog`, which embeds the widget. Supply your own
Apple Development certificate and Team ID (never commit them):

```sh
xcodebuild -project WorkLog.xcodeproj -target WorkLog -configuration Debug \
  SYMROOT="$PWD/build/xcode-native/product" OBJROOT="$PWD/build/xcode-native/obj" \
  DEVELOPMENT_TEAM="$WORKLOG_TEAM_ID" CODE_SIGN_IDENTITY="$WORKLOG_SIGN_IDENTITY" build
codesign --verify --deep --strict build/xcode-native/product/Debug/WorkLog.app
```

After installing, open WorkLog once, then add it from macOS Edit Widgets.
The host keeps its existing preferences and writes only a date/count snapshot
to the Team-qualified app group; the widget does not read work logs directly.

The 0.2.4 native build registers a fresh widget extension. After upgrading
from 0.2.3 or earlier, remove the blank old tile and add WorkLog again.
The application identifier, calendar URL, and snapshot group stay the same.

WorkLog Today remains the small daily widget. Choose WorkLog Calendar in the
large size for the full Seoul-time month. The grid highlights today and shows
a count under dates with records. Click a date to open that date in WorkLog.
Both widgets receive only date/count data, never note content.

The calendar also supports the extra-large macOS size where available. Use the
arrow buttons to browse up to 12 months back. Click a date to preview up to two
shortened work titles; use Open in WorkLog for the full log. The private app
group stores only counts, abbreviated titles, and the selected date. The widget
never reads or exports note bodies or source links.
