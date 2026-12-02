import SwiftUI
import AppKit

@MainActor final class Ledger: ObservableObject {
    @Published var notes:[WorkItem]=[]
    @Published var proposals:[WorkItem]=[]
    @Published var reviewed:[String:Review]=[:]
    @Published var loading=false
    @Published var configured = UserDefaults.standard.string(forKey:"WorkLogFolder") != nil
    @Published var demo = false
    @Published var notice=""
    @Published var folder:URL
    let transcriptFolder:URL
    let reviewFile:URL
    init() {
        let home=FileManager.default.homeDirectoryForCurrentUser
        let defaultRoot=home.appendingPathComponent("Documents/Obsidian Vault/Work Logs",isDirectory:true)
        folder=UserDefaults.standard.string(forKey:"WorkLogFolder").map{URL(fileURLWithPath:$0,isDirectory:true)} ?? defaultRoot
        transcriptFolder=home.appendingPathComponent(".codex/sessions",isDirectory:true)
        reviewFile=home.appendingPathComponent("Library/Application Support/LocalWorkLog/review.json")
        if let bytes=try? Data(contentsOf:reviewFile) {
            do {reviewed=try JSONDecoder().decode([String:Review].self,from:bytes)}
            catch {notice="이전 검토 파일을 읽지 못했어. 새 검토 저장을 잠시 막았어."; readFailed=true}
        }
    }
    private var readFailed=false
    @Published private(set) var suggested:[WorkItem]=[]
    private func refreshSuggestions() { suggested=WorkLog.pending(proposals,notes:notes,reviews:reviewed) }
    var history:[WorkItem] {
        (notes+reviewed.values.filter{ !$0.skipped }.map(\.item)).sorted { ($0.day,$0.title) > ($1.day,$1.title) }
    }
    func selectFolder() {
        let panel=NSOpenPanel()
        panel.canChooseFiles=false; panel.canChooseDirectories=true; panel.allowsMultipleSelection=false
        panel.directoryURL=folder
        panel.message="읽기 전용으로 가져올 Work Logs 폴더를 골라줘."
        if panel.runModal() == .OK, let url=panel.url {
            folder=url; configured=true; demo=false; notes=[]; proposals=[]; refreshSuggestions(); UserDefaults.standard.set(url.path,forKey:"WorkLogFolder")
            Task {await reload()}
        }
    }
    func reload() async {
        guard configured && !demo && !loading else {return}
        loading=true
        let n=folder, c=transcriptFolder
        let data=await Task.detached { () -> (Result<[WorkItem],Error>, Result<[WorkItem],Error>) in
            (Result{try WorkLog.notes(n)},Result{try WorkLog.recent(c)})
        }.value
        var errors:[String]=[]
        if readFailed {errors.append("검토 기록 파일을 읽지 못해 새 검토 저장은 잠겨 있어.")}
        switch data.0 {
        case .success(let x): notes=x
        case .failure: errors.append("Work Logs 폴더를 읽지 못했어. 상단 폴더 버튼으로 다시 선택해줘.")
        }
        switch data.1 {
        case .success(let x): proposals=x
        case .failure: errors.append("Codex 세션을 읽지 못했어. 기존 후보는 유지했어.")
        }
        notice=errors.joined(separator:"\n"); refreshSuggestions(); loading=false
    }
    func showDemo() {
        guard !loading else { return }
        demo=true
        let day=WorkLog.day(Date())
        notes=[
            WorkItem(id:"demo-1",day:day,title:"샘플 · API 응답 오류 확인",project:"샘플 프로젝트",body:"증상\n일부 목록 요청이 DEMO-42 오류로 실패.\n\n해결\n조회 범위를 나눠 같은 조건으로 다시 요청.\n\n검증\n샘플 데이터에서 두 경계값 통과.",source:nil)
        ]
        proposals=[WorkItem(id:"demo-2",day:day,title:"샘플 · 설정 변경 검토",project:"샘플 프로젝트",body:"개발계 확인 결과만 기록됨. 운영 반영 미확인.",source:nil,stage:.checked)]
        notice="샘플 모드. 이 데이터는 가짜이며 저장하지 않아."
        refreshSuggestions()
    }
    func review(_ original:WorkItem, edited:WorkItem, skipped:Bool) -> Bool {
        guard !readFailed && !demo else { return false }
        var next=reviewed
        var item=edited
        item.id=original.id; item.stage=original.stage
        if let old=next[original.id]?.item { item.affectedDays=Array(Set(item.days+old.days)).sorted() }
        if skipped, var old=next[item.id], !old.skipped {
            old.dismissedStage=original.stage
            next[item.id]=old
        } else {
            next[item.id]=Review(item:item,skipped:skipped)
        }
        do {
            try FileManager.default.createDirectory(at:reviewFile.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            try JSONEncoder().encode(next).write(to:reviewFile,options:.atomic)
            reviewed=next; refreshSuggestions()
            return true
        } catch { notice="검토 상태를 저장하지 못했어. 기존 상태는 유지했어."; return false }
    }
}

enum SceneTab:String, CaseIterable { case search="검색", calendar="달력", review="검토 대기" }

@main struct LocalWorkLogApp: App {
    @StateObject var ledger=Ledger()
    var body:some Scene {
        WindowGroup("작업일지",id:"main") {
            RootView().environmentObject(ledger)
                .frame(minWidth:900,minHeight:560)
                .task { await ledger.reload() }
        }.defaultSize(width:1180,height:720)
    }
}

struct RootView: View {
    @EnvironmentObject var ledger:Ledger
    @State var tab:SceneTab = .search
    @State var query=""
    @State var project=""
    @State var selectedID:String?
    @State var period=0
    @State var month=Date()
    @State var selectedDay=WorkLog.day(Date())
    var projects:[String] { Array(Set(ledger.history.map(\.project)+ledger.suggested.map(\.project))).sorted() }
    var byProject:[WorkItem] { ledger.history.filter{project.isEmpty || $0.project==project} }
    var results:[WorkItem] {
        let cutoff = period==0 ? "" : WorkLog.day(WorkLog.calendar.date(byAdding:.day,value:1-period,to:Date()) ?? Date())
        let words=WorkLog.folded(query).split(whereSeparator:{$0.isWhitespace})
        return byProject.filter { row in
            let text=WorkLog.folded(row.searchText)
            return row.days.contains(where:{$0>=cutoff}) && words.allSatisfy{text.contains($0)}
        }
    }
    var candidates:[WorkItem] { ledger.suggested.filter{project.isEmpty || $0.project==project} }
    var calendarRows:[WorkItem] { byProject.filter{$0.days.contains(selectedDay)} }
    var rows:[WorkItem] { switch tab { case .search: results; case .calendar: calendarRows; case .review: candidates } }
    var active:WorkItem? { rows.first(where:{$0.id==selectedID}) ?? rows.first }
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:14) {
                Label("작업일지",systemImage:"book.closed").font(.headline)
                Spacer()
                Picker("보기",selection:$tab) { ForEach(SceneTab.allCases,id:\.self){Text($0 == .review ? "검토 대기 \(ledger.suggested.count)" : $0.rawValue).tag($0)} }
                    .pickerStyle(.segmented).labelsHidden().frame(width:330)
                Spacer()
                if ledger.loading { ProgressView().controlSize(.small) }
                Button { ledger.selectFolder() } label:{ Image(systemName:"folder") }.help("Work Logs 폴더 선택").accessibilityLabel("Work Logs 폴더 선택")
                Button { Task {await ledger.reload()} } label:{ Image(systemName:"arrow.clockwise") }.help("로컬 기록 다시 읽기").accessibilityLabel("로컬 기록 다시 읽기").keyboardShortcut("r",modifiers:.command)
            }.padding(.horizontal,17).padding(.vertical,11)
            if !ledger.configured && !ledger.demo {
                HStack {
                    Text("기존 기록을 보려면 옵시디언 Work Logs 폴더를 선택해줘.").frame(maxWidth:.infinity,alignment:.leading)
                    Button("샘플 보기"){ ledger.showDemo() }
                    Button("폴더 선택"){ ledger.selectFolder() }.buttonStyle(.borderedProminent)
                }.padding(10)
            }
            if !ledger.notice.isEmpty {
                Label(ledger.notice,systemImage:"exclamationmark.triangle").frame(maxWidth:.infinity,alignment:.leading)
                    .padding(10).background(Color.orange.opacity(0.14))
            }
            Divider()
            HSplitView {
                sidebar.frame(minWidth:145,idealWidth:185,maxWidth:235)
                center.frame(minWidth:330,idealWidth:435)
                Group {
                    if let item=active {
                        if tab == .review { ReviewDetail(item:item).id(item.id) }
                        else { Detail(item:item).id(item.id) }
                    } else {
                        VStack(spacing:8) {
                            Image(systemName:"doc.text.magnifyingglass").font(.system(size:28))
                            Text("표시할 기록이 없어").font(.headline)
                        }.foregroundStyle(.secondary).frame(maxWidth:.infinity,maxHeight:.infinity)
                    }
                }.frame(minWidth:310,idealWidth:520,maxWidth:.infinity,maxHeight:.infinity)
            }
            Divider()
            HStack {
                Label(tab == .review ? "최근 7일 · 최근 변경 세션 최대 40개" : "로컬 작업일지 \(ledger.history.count)건",systemImage:"internaldrive")
                Spacer()
                Text("원본 훅·옵시디언 읽기 전용")
            }.font(.caption).foregroundStyle(.secondary).padding(.horizontal,15).padding(.vertical,7)
        }
        .onChange(of:tab) { _,_ in selectedID=nil }
    }
    var sidebar:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:6) {
                Text("프로젝트").font(.caption.bold()).foregroundStyle(.secondary).padding(.leading,9).padding(.bottom,3)
                filterRow("전체 프로젝트",value:"",icon:"tray")
                ForEach(projects,id:\.self){filterRow($0,value:$0,icon:"folder")}
                if tab == .search {
                    Divider().padding(.vertical,8)
                    Text("기간").font(.caption.bold()).foregroundStyle(.secondary).padding(.leading,9)
                    Picker("기간",selection:$period) { Text("전체").tag(0); Text("최근 7일").tag(7); Text("최근 30일").tag(30); Text("최근 90일").tag(90) }
                        .labelsHidden().padding(.horizontal,8)
                }
            }.padding(12)
        }.background(.regularMaterial)
    }
    func filterRow(_ label:String,value:String,icon:String) -> some View {
        Button { project=value; selectedID=nil } label: {
            Label(label,systemImage:icon).lineLimit(1).frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,9).padding(.vertical,6)
                .background(project==value ? Color.accentColor.opacity(0.16) : .clear,in:RoundedRectangle(cornerRadius:6))
        }.buttonStyle(.plain)
    }
    @ViewBuilder var center:some View {
        VStack(spacing:0) {
            if tab == .search {
                HStack(spacing:8){
                    Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                    TextField("이슈 번호, 에러 문구, 작업 키워드",text:$query).textFieldStyle(.plain)
                    if !query.isEmpty {Button {query=""} label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain).accessibilityLabel("검색어 지우기")}
                }.padding(10).background(.quaternary.opacity(0.45),in:RoundedRectangle(cornerRadius:8)).padding(12)
            } else if tab == .calendar {
                MonthView(month:$month,selectedDay:$selectedDay,items:byProject).padding(12)
            } else {
                VStack(alignment:.leading,spacing:4) {
                    Text("완료·검증 후보").font(.headline)
                    Text("결과가 명시된 Codex 답변만 후보로 보여줘. 확정하기 전 원본을 확인할 수 있어.").font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth:.infinity,alignment:.leading).padding(12)
            }
            Divider()
            if rows.isEmpty {
                Text(ledger.loading ? "읽는 중…" : (tab == .review ? "지금 표시할 검토 후보가 없어." : "조건에 맞는 기록이 없어."))
                    .foregroundStyle(.secondary).frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:2) {
                        ForEach(rows){ entry in
                            Button {selectedID=entry.id} label: {
                                VStack(alignment:.leading,spacing:4) {
                                    Text(entry.title).font(.body.weight(.medium)).lineLimit(2)
                                    Text([entry.day,entry.project,entry.stage?.title].compactMap{$0}.joined(separator:"  ·  "))
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }.frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,8).padding(.horizontal,10)
                                 .background(active?.id==entry.id ? Color.accentColor.opacity(0.14) : .clear,in:RoundedRectangle(cornerRadius:7))
                            }.buttonStyle(.plain)
                        }
                    }.padding(8)
                }
            }
        }
    }
}

struct MonthView:View {
    @Binding var month:Date
    @Binding var selectedDay:String
    var items:[WorkItem]
    var monthStart:Date { WorkLog.calendar.dateInterval(of:.month,for:month)?.start ?? month }
    var yearMonth:String { String(WorkLog.day(monthStart).prefix(7)).replacingOccurrences(of:"-",with:"년 ")+"월" }
    var cells:[Date?] {
        let c=WorkLog.calendar
        let blank=c.component(.weekday,from:monthStart)-1
        let count=c.range(of:.day,in:.month,for:monthStart)?.count ?? 30
        let dates=(0..<count).map{c.date(byAdding:.day,value:$0,to:monthStart)}
        let end=(7-(blank+count)%7)%7
        return Array(repeating:nil,count:blank)+dates+Array(repeating:nil,count:end)
    }
    var totals:[String:Int] { var a:[String:Int]=[:]; for i in items { for d in i.days {a[d,default:0]+=1} }; return a }
    func move(_ value:Int) {
        month=WorkLog.calendar.date(byAdding:.month,value:value,to:monthStart) ?? month
        selectedDay=WorkLog.day(month)
    }
    var body:some View {
        let counts=totals
        VStack(spacing:8) {
            HStack {
                Text(yearMonth).font(.title3.bold())
                Spacer()
                Button("오늘"){month=Date();selectedDay=WorkLog.day(month)}
                Button {move(-1)} label:{Image(systemName:"chevron.left")}.accessibilityLabel("이전 달")
                Button {move(1)} label:{Image(systemName:"chevron.right")}.accessibilityLabel("다음 달")
            }
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:3),count:7),spacing:3) {
                ForEach(Array(["일","월","화","수","목","금","토"].enumerated()),id:\.offset){_,s in Text(s).font(.caption).foregroundStyle(.secondary)}
                ForEach(Array(cells.enumerated()),id:\.offset){_,d in
                    if let d {
                        let key=WorkLog.day(d)
                        let count=counts[key,default:0]
                        Button {selectedDay=key} label:{
                            VStack(spacing:2) {
                                Text(String(WorkLog.calendar.component(.day,from:d))).font(.callout)
                                Text(count == 0 ? " " : "\(count)건").font(.system(size:9)).foregroundStyle(.secondary)
                            }.frame(maxWidth:.infinity,minHeight:34)
                             .background(selectedDay==key ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.035),in:RoundedRectangle(cornerRadius:5))
                        }.buttonStyle(.plain).accessibilityLabel("\(key), 작업 \(count)건")
                    } else { Color.clear.frame(height:34) }
                }
            }
            Text(selectedDay + " 기록").font(.caption.bold()).frame(maxWidth:.infinity,alignment:.leading)
        }
    }
}

struct Detail: View {
    let item:WorkItem
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:13) {
                Text(item.project+"  ·  "+item.day).font(.caption).foregroundStyle(.secondary)
                Text(item.title).font(.title2.bold()).textSelection(.enabled)
                HStack {
                    if let source=item.source,let url=URL(string:source) {
                        Link(source.hasPrefix("codex:") ? "Codex 세션 열기" : "원본 Markdown 열기",destination:url)
                    }
                    Spacer()
                    Button("복사",systemImage:"doc.on.doc"){NSPasteboard.general.clearContents(); NSPasteboard.general.setString(item.body,forType:.string)}
                }.font(.callout)
                Divider()
                Text(item.body).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
            }.padding(22)
        }
    }
}

struct ReviewDetail:View {
    @EnvironmentObject var ledger:Ledger
    let item:WorkItem
    @State var title:String
    @State var bodyText:String
    init(item:WorkItem) {_title=State(initialValue:item.title);_bodyText=State(initialValue:item.body);self.item=item}
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text(item.project+"  ·  "+item.day).font(.caption).foregroundStyle(.secondary)
            Text(item.stage?.title ?? "검토 대기").font(.headline)
            TextField("작업 제목",text:$title).font(.title3)
            TextEditor(text:$bodyText).font(.body).border(.quaternary)
            HStack {
                if let link=item.source,let url=URL(string:link){ Link("Codex 세션 열기",destination:url) }
                Spacer()
                Button("건너뛰기"){ _=ledger.review(item,edited:item,skipped:true) }.disabled(ledger.demo)
                Button("앱에 확정") {
                    var e=item;e.title=title.trimmingCharacters(in:.whitespacesAndNewlines);e.body=bodyText
                    _=ledger.review(item,edited:e,skipped:false)
                }.buttonStyle(.borderedProminent).disabled(ledger.demo || title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
            Text("확정과 건너뛰기는 이 앱에만 저장돼. 옵시디언은 변경하지 않아.").font(.caption).foregroundStyle(.secondary)
        }.padding(20).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
}
