import SwiftUI
import AppKit
import WidgetKit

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
            catch {notice="Could not read previous reviews. Saving new reviews is disabled."; readFailed=true}
        }
    }
    private var readFailed=false
    private var notesLoaded = false
    private func updateWidget() {
        guard notesLoaded, !demo, let url = WidgetSnapshot.fileURL(),
              let data = try? JSONEncoder().encode(WidgetSnapshot.make(from: history, for: Date())),
              (try? Data(contentsOf: url)) != data else { return }
        do {
            try data.write(to: url, options: .atomic)
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.kind)
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.calendarKind)
        } catch {
            NSLog("WorkLog: daily widget summary could not be saved.")
        }
    }
    @Published private(set) var suggested:[WorkItem]=[]
    private func refreshSuggestions() { suggested=WorkLog.pending(proposals,notes:notes,reviews:reviewed) }
    var history:[WorkItem] {
        (notes+reviewed.values.filter{ !$0.skipped }.map(\.item)).sorted { ($0.day,$0.title) > ($1.day,$1.title) }
    }
    func selectFolder() {
        let panel=NSOpenPanel()
        panel.canChooseFiles=false; panel.canChooseDirectories=true; panel.allowsMultipleSelection=false
        panel.directoryURL=folder
        panel.message="Choose the Work Logs folder to read from."
        if panel.runModal() == .OK, let url=panel.url {
            folder=url; configured=true; demo=false; notesLoaded=false; notes=[]; proposals=[]; refreshSuggestions(); UserDefaults.standard.set(url.path,forKey:"WorkLogFolder")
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
        if readFailed {errors.append("Could not read saved reviews. Saving new reviews is disabled.")}
        switch data.0 {
        case .success(let x): notes=x; notesLoaded=true
        case .failure: errors.append("Could not read Work Logs. Choose the folder again using the toolbar.")
        }
        switch data.1 {
        case .success(let x): proposals=x
        case .failure: errors.append("Could not read Codex sessions. Existing suggestions were kept.")
        }
        notice=errors.joined(separator:"\n"); refreshSuggestions(); loading=false; updateWidget()
    }
    func showDemo() {
        guard !loading else { return }
        demo=true
        let day=WorkLog.day(Date())
        notes=[
            WorkItem(id:"demo-1",day:day,title:"Sample · Investigate an API response error",project:"Sample Project",body:"Symptom\nSome list requests failed with DEMO-42.\n\nFix\nSplit the range and retried with the same filters.\n\nVerification\nBoth boundary cases passed with sample data.",source:nil)
        ]
        proposals=[WorkItem(id:"demo-2",day:day,title:"Sample · Review a configuration change",project:"Sample Project",body:"Verified in development. Production deployment is unconfirmed.",source:nil,stage:.checked)]
        notice="Sample mode. This data is fictional and is not saved."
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
            reviewed=next; refreshSuggestions(); updateWidget()
            return true
        } catch { notice="Could not save the review. The previous state was kept."; return false }
    }
}

enum SceneTab:String, CaseIterable { case search="Search", calendar="Calendar", review="To Review" }

@main struct LocalWorkLogApp: App {
    @StateObject var ledger=Ledger()
    var body:some Scene {
        WindowGroup("WorkLog",id:"main") {
            RootView().environmentObject(ledger)
                .frame(minWidth:900,minHeight:560)
                .task { await ledger.reload() }
        }.defaultSize(width:1180,height:720)
    }
}

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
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
                Label("WorkLog",systemImage:"book.closed").font(.headline)
                Spacer()
                Picker("View",selection:$tab) { ForEach(SceneTab.allCases,id:\.self){Text($0 == .review ? "To Review \(ledger.suggested.count)" : $0.rawValue).tag($0)} }
                    .pickerStyle(.segmented).labelsHidden().frame(width:330)
                Spacer()
                if ledger.loading { ProgressView().controlSize(.small) }
                Button { ledger.selectFolder() } label:{ Image(systemName:"folder") }.help("Choose Work Logs folder").accessibilityLabel("Choose Work Logs folder")
                Button { Task {await ledger.reload()} } label:{ Image(systemName:"arrow.clockwise") }.help("Reload local records").accessibilityLabel("Reload local records").keyboardShortcut("r",modifiers:.command)
            }.padding(.horizontal,17).padding(.vertical,11)
            if !ledger.configured && !ledger.demo {
                HStack {
                    Text("Choose the Obsidian Work Logs folder to see your records.").frame(maxWidth:.infinity,alignment:.leading)
                    Button("Show Sample"){ ledger.showDemo() }
                    Button("Choose Folder"){ ledger.selectFolder() }.buttonStyle(.borderedProminent)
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
                            Text("No records to show").font(.headline)
                        }.foregroundStyle(.secondary).frame(maxWidth:.infinity,maxHeight:.infinity)
                    }
                }.frame(minWidth:310,idealWidth:520,maxWidth:.infinity,maxHeight:.infinity)
            }
            Divider()
            HStack {
                Label(tab == .review ? "Last 7 days · Up to 40 recently changed sessions" : "Local records: \(ledger.history.count)",systemImage:"internaldrive")
                Spacer()
                Text("Hook and Obsidian files are read-only")
            }.font(.caption).foregroundStyle(.secondary).padding(.horizontal,15).padding(.vertical,7)
        }
        .onChange(of:tab) { _,_ in selectedID=nil }
        .onOpenURL { url in
            guard let day = WidgetSnapshot.linkedDay(url), let date = WorkLog.date(day) else { return }
            project = ""; selectedID = nil
            month = date; selectedDay = day; tab = .calendar
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await ledger.reload() } }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            Task { await ledger.reload() }
        }
    }
    var sidebar:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:6) {
                Text("Projects").font(.caption.bold()).foregroundStyle(.secondary).padding(.leading,9).padding(.bottom,3)
                filterRow("All Projects",value:"",icon:"tray")
                ForEach(projects,id:\.self){filterRow($0,value:$0,icon:"folder")}
                if tab == .search {
                    Divider().padding(.vertical,8)
                    Text("Date Range").font(.caption.bold()).foregroundStyle(.secondary).padding(.leading,9)
                    Picker("Date Range",selection:$period) { Text("All Time").tag(0); Text("Last 7 Days").tag(7); Text("Last 30 Days").tag(30); Text("Last 90 Days").tag(90) }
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
                    TextField("Issue ID, error text, or keyword",text:$query).textFieldStyle(.plain)
                    if !query.isEmpty {Button {query=""} label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain).accessibilityLabel("Clear Search")}
                }.padding(10).background(.quaternary.opacity(0.45),in:RoundedRectangle(cornerRadius:8)).padding(12)
            } else if tab == .calendar {
                MonthView(month:$month,selectedDay:$selectedDay,items:byProject).padding(12)
            } else {
                VStack(alignment:.leading,spacing:4) {
                    Text("Suggested Work Records").font(.headline)
                    Text("Only Codex replies with a stated result are suggested. Check the source before saving.").font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth:.infinity,alignment:.leading).padding(12)
            }
            Divider()
            if rows.isEmpty {
                Text(ledger.loading ? "Loading…" : (tab == .review ? "No suggestions to review." : "No matching records."))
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
    var yearMonth:String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.calendar = WorkLog.calendar
        formatter.timeZone = WorkLog.seoul
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: monthStart)
    }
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
                Button("Today"){month=Date();selectedDay=WorkLog.day(month)}
                Button {move(-1)} label:{Image(systemName:"chevron.left")}.accessibilityLabel("Previous Month")
                Button {move(1)} label:{Image(systemName:"chevron.right")}.accessibilityLabel("Next Month")
            }
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:3),count:7),spacing:3) {
                ForEach(Array(["Sun","Mon","Tue","Wed","Thu","Fri","Sat"].enumerated()),id:\.offset){_,s in Text(s).font(.caption).foregroundStyle(.secondary)}
                ForEach(Array(cells.enumerated()),id:\.offset){_,d in
                    if let d {
                        let key=WorkLog.day(d)
                        let count=counts[key,default:0]
                        Button {selectedDay=key} label:{
                            VStack(spacing:2) {
                                Text(String(WorkLog.calendar.component(.day,from:d))).font(.callout)
                                Text(count == 0 ? " " : "\(count)").font(.system(size:9)).foregroundStyle(.secondary)
                            }.frame(maxWidth:.infinity,minHeight:34)
                             .background(selectedDay==key ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.035),in:RoundedRectangle(cornerRadius:5))
                        }.buttonStyle(.plain).accessibilityLabel("\(key), \(count) records")
                    } else { Color.clear.frame(height:34) }
                }
            }
            Text("Records for " + selectedDay).font(.caption.bold()).frame(maxWidth:.infinity,alignment:.leading)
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
                        Link(source.hasPrefix("codex:") ? "Open Codex Session" : "Open Original Markdown",destination:url)
                    }
                    Spacer()
                    Button("Copy",systemImage:"doc.on.doc"){NSPasteboard.general.clearContents(); NSPasteboard.general.setString(item.body,forType:.string)}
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
            Text(item.stage?.title ?? "To Review").font(.headline)
            TextField("Work Title",text:$title).font(.title3)
            TextEditor(text:$bodyText).font(.body).border(.quaternary)
            HStack {
                if let link=item.source,let url=URL(string:link){ Link("Open Codex Session",destination:url) }
                Spacer()
                Button("Skip"){ _=ledger.review(item,edited:item,skipped:true) }.disabled(ledger.demo)
                Button("Save to WorkLog") {
                    var e=item;e.title=title.trimmingCharacters(in:.whitespacesAndNewlines);e.body=bodyText
                    _=ledger.review(item,edited:e,skipped:false)
                }.buttonStyle(.borderedProminent).disabled(ledger.demo || title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
            Text("Saved and skipped reviews stay in this app. Obsidian is not changed.").font(.caption).foregroundStyle(.secondary)
        }.padding(20).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
}
