import Foundation

struct WorkItem: Codable, Identifiable, Hashable {
    var id: String
    var day: String
    var title: String
    var project: String
    var body: String
    var source: String?
    var stage: Stage? = nil
    var affectedDays: [String]? = nil
    enum Stage: Int, Codable, Comparable {
        case prepared = 1, checked, pushed, deployed
        static func <(l: Self, r: Self) -> Bool { l.rawValue < r.rawValue }
        var title: String { switch self {
        case .prepared: "Prepared"; case .checked: "Verified"; case .pushed: "Pushed"; case .deployed: "Deployed"
        } }
    }
    var days: [String] { affectedDays ?? [day] }
    var searchText: String { [title, project, day, body].joined(separator:"\n") }
}

struct Review: Codable {
    var item: WorkItem
    var skipped: Bool
    var dismissedStage: WorkItem.Stage? = nil
}

enum WorkLog {
    static let seoul = TimeZone(identifier:"Asia/Seoul")!
    static var calendar: Calendar {
        var c = Calendar(identifier:.gregorian); c.timeZone = seoul; c.firstWeekday = 1; return c
    }
    static func day(_ d: Date) -> String {
        let x = calendar.dateComponents([.year,.month,.day], from:d)
        return String(format:"%04d-%02d-%02d",x.year!,x.month!,x.day!)
    }
    static func date(_ text: String) -> Date? {
        let s = text.split(separator:"-")
        guard s.count == 3, let y=Int(s[0]), let m=Int(s[1]), let d=Int(s[2]),
              let date=calendar.date(from:DateComponents(year:y,month:m,day:d)), day(date)==text else {return nil}
        return date
    }
    static func matches(_ pattern: String, _ s: String) -> [String] {
        guard let re=try? NSRegularExpression(pattern:pattern) else { return [] }
        return re.matches(in:s,range:NSRange(s.startIndex...,in:s)).compactMap { Range($0.range,in:s).map { String(s[$0]) } }
    }
    static func clean(_ s: String) -> String {
        s.replacingOccurrences(of:"(?i)(password|passwd|token|secret|api[_-]?key)(\\s*[:=]\\s*)[^\\s,;]+",with:"$1$2[가림]",options:.regularExpression)
    }
    static func folded(_ s:String) -> String {
        s.folding(options:[.diacriticInsensitive,.caseInsensitive],locale:Locale(identifier:"ko_KR"))
    }
    static func shortProject(_ title: String, _ fallback: String) -> String {
        for (pattern, name) in [("소비자원|집단분쟁|AICS|\\bKCA\\b|\\bODR\\b","소비자원 · ODR"),("신한","신한카드"),("아이스크림|\\bISE\\b","아이스크림에듀"),("빌드 포털|프런트 전용|kdev 프런트","빌드 포털"),("RAGLLM","RAGLLM"),("DAP","DAP")] {
            if !matches("(?i)"+pattern,title).isEmpty {return name}
        }
        return fallback.isEmpty ? "미분류" : fallback
    }
    static func notes(_ root: URL) throws -> [WorkItem] {
        let urls=try FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:[.isRegularFileKey,.isSymbolicLinkKey],options:[.skipsHiddenFiles])
        return urls.filter { $0.pathExtension == "md" }.flatMap { f -> [WorkItem] in
            let d=f.deletingPathExtension().lastPathComponent
            guard date(d) != nil, (try? f.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey]).isRegularFile) == true,
                  (try? f.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink) != true,
                  let s=try? String(contentsOf:f,encoding:.utf8) else {return []}
            return parseNote(s, day:d, source:f.absoluteString)
        }.sorted { $0.day > $1.day }
    }
    static func parseNote(_ text:String, day:String, source:String) -> [WorkItem] {
        var result:[WorkItem]=[], header:String?=nil, lines:[String]=[], fence=false, serial=0
        func flush() {
            let body=lines.joined(separator:"\n").trimmingCharacters(in:.whitespacesAndNewlines)
            if let h=header, !body.isEmpty {
                serial += 1
                result.append(WorkItem(id:"note|\(day)|\(serial)",day:day,title:h,project:shortProject(h,""),body:body,source:source))
            }
            lines=[]
        }
        for line in text.components(separatedBy:.newlines) {
            let t=line.trimmingCharacters(in:.whitespaces)
            if t.hasPrefix("```") || t.hasPrefix("~~~") {fence.toggle()}
            if !fence && !matches("^#{2,6}\\s+",line).isEmpty {
                flush()
                header=line.replacingOccurrences(of:"^#+\\s+",with:"",options:.regularExpression)
            } else if header != nil { lines.append(line) }
        }
        flush()
        if result.isEmpty, !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
            return [WorkItem(id:"note|"+day,day:day,title:day+" 작업일지",project:"미분류",body:text,source:source)]
        }
        return result
    }
    static func iso(_ s:String) -> Date? {
        let f=ISO8601DateFormatter(); f.formatOptions=[.withInternetDateTime,.withFractionalSeconds]
        return f.date(from:s) ?? ISO8601DateFormatter().date(from:s)
    }
    static func proposalStage(_ lead:String) -> WorkItem.Stage? {
        if !matches("미검증|미반영|아직|실패|대기|보류|필요합니다|권장|예정|가능합니다|하지 않았|남아 있",lead).isEmpty {return nil}
        if !matches("재배포.{0,18}완료|배포.{0,18}(완료|성공)|운영 반영.{0,15}완료",lead).isEmpty {return .deployed}
        if !matches("푸시.{0,18}(완료|했습니다|확인)|통합했습니다|반영했습니다|갱신했습니다|옮겼습니다|정리했습니다|적용했습니다",lead).isEmpty {return .pushed}
        if !matches("확인했습니다|검증했습니다|통과했습니다|점검.{0,15}완료|테스트.{0,15}(통과|성공)|빌드.{0,15}성공",lead).isEmpty {return .checked}
        if !matches("작성했습니다|준비.{0,10}완료",lead).isEmpty {return .prepared}
        return nil
    }
    static func transcript(_ text:String, fallbackID:String, since:String) -> [WorkItem] {
        var session=fallbackID, folder="", results:[String:WorkItem]=[:], activeTask=""
        for line in text.split(separator:"\n") {
            guard let obj=(try? JSONSerialization.jsonObject(with:Data(line.utf8))) as? [String:Any],
                  let p=obj["payload"] as? [String:Any], let type=obj["type"] as? String else {continue}
            if type=="session_meta" {
                session=p["id"] as? String ?? fallbackID
                let cwd=p["cwd"] as? String ?? ""
                if cwd.contains("/.orca/") || cwd.contains("/.codex/") || cwd.contains("/.agents/") {return []}
                folder=URL(fileURLWithPath:cwd).lastPathComponent
                continue
            }
            guard type=="response_item", p["type"] as? String=="message",
                  let dt=iso(obj["timestamp"] as? String ?? "") else {continue}
            let d=day(dt)
            guard d>=since else {continue}
            let s=(p["content"] as? [[String:Any]] ?? []).compactMap{$0["text"] as? String}.joined(separator:"\n")
            if p["role"] as? String=="user" {
                if s.contains("<environment_context>") || s.contains("<INSTRUCTIONS>") { continue }
                let ask=s.components(separatedBy:.newlines).first(where:{!$0.trimmingCharacters(in:.whitespaces).isEmpty}) ?? ""
                if ask.count>=12 && !matches("(?i)^(응|네|좋아).{0,4}(그럼|진행|해줘)?$|^(그럼|그러면|이제|네[ .]|응[ .])",ask).isEmpty {continue}
                if ask.count>=12 {activeTask=ask}
                continue
            }
            guard p["role"] as? String=="assistant", p["phase"] as? String=="final_answer" else {continue}
            // Do not copy code blocks or raw tool output into suggestions.
            let prose=s.replacingOccurrences(of:"(?s)```.*?```",with:"",options:.regularExpression)
            let normalized=prose.components(separatedBy:.newlines).map{$0.trimmingCharacters(in:.whitespaces)}.filter{!$0.isEmpty}
            guard let first=normalized.first, let stage=proposalStage(first) else { continue }
            let firstSentence=first.replacingOccurrences(of:"[*#]",with:"",options:.regularExpression)
            let visible=clean(String(normalized.prefix(4).joined(separator:"\n\n").prefix(1250)))
            let issueIDs=Set(matches("\\b[A-Z][A-Z0-9]{1,9}-[0-9]+\\b",first+" "+activeTask))
            let topic=folded(activeTask.isEmpty ? firstSentence : activeTask).replacingOccurrences(of:"\\s+",with:" ",options:.regularExpression)
            let id=issueIDs.count==1 ? "issue|"+issueIDs.first! : "session|"+session+"|"+String(topic.prefix(150))
            let old=results[id]
            if let old, let oldStage=old.stage, oldStage>stage {continue}
            let days=Set((old?.days ?? [])+[d]).sorted().reversed()
            results[id]=WorkItem(id:id,day:d,title:String(clean(firstSentence).prefix(120)),project:shortProject(first+" "+activeTask,folder),body:visible,source:"codex://threads/"+session,stage:stage,affectedDays:Array(days))
        }
        return Array(results.values)
    }
    static func recent(_ root:URL, now:Date=Date()) throws -> [WorkItem] {
        guard (try root.resourceValues(forKeys:[.isDirectoryKey])).isDirectory == true else {throw CocoaError(.fileReadNoSuchFile)}
        let since=day(calendar.date(byAdding:.day,value:-6,to:now) ?? now)
        var files:[URL]=[], results:[String:WorkItem]=[:]
        for offset in 0..<7 {
            let d=day(calendar.date(byAdding:.day,value:-offset,to:now) ?? now)
            let dir=root.appendingPathComponent(d.replacingOccurrences(of:"-",with:"/"))
            if !FileManager.default.fileExists(atPath:dir.path) { continue }
            let children=try FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:[.contentModificationDateKey,.fileSizeKey,.isSymbolicLinkKey],options:[.skipsHiddenFiles])
            files += children.filter { $0.pathExtension=="jsonl" }
        }
        let recent=files.sorted { a,b in
            ((try? a.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast) >
            ((try? b.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
        }
        for f in recent.prefix(40) {
            guard let info=try? f.resourceValues(forKeys:[.fileSizeKey,.isSymbolicLinkKey]),
                  info.isSymbolicLink != true, (info.fileSize ?? Int.max)<18_000_000,
                  let s=try? String(contentsOf:f,encoding:.utf8) else {continue}
            for next in transcript(s,fallbackID:f.deletingPathExtension().lastPathComponent,since:since) {
                if let old=results[next.id], (old.day>next.day || (old.day==next.day && (old.stage ?? .prepared)>=(next.stage ?? .prepared))) {continue}
                results[next.id]=next
            }
        }
        return Array(results.values)
    }
    static func covered(_ item:WorkItem, _ notes:[WorkItem], sameSessionCount:Int) -> Bool {
        let key=Set(matches("\\b[A-Z][A-Z0-9]{1,9}-[0-9]+\\b|\\b[0-9a-f]{8,40}\\b",item.searchText))
        return notes.contains { note in
            let shared=key.intersection(matches("\\b[A-Z][A-Z0-9]{1,9}-[0-9]+\\b|\\b[0-9a-f]{8,40}\\b",note.searchText))
            if shared.contains(where:{$0.contains("-")}) && item.stage == .deployed { return proposalStage(note.title) == .deployed }
            if !shared.isEmpty { return true }
            if let source=item.source, sameSessionCount==1 && note.body.contains(source) {return true}
            return false
        }
    }
    static func pending(_ items:[WorkItem], notes:[WorkItem], reviews:[String:Review]) -> [WorkItem] {
        let sizes=Dictionary(grouping:items,by:{$0.source ?? ""}).mapValues(\.count)
        return items.filter { c in
            if let r=reviews[c.id], let a=r.item.stage, let b=c.stage, (a>=b || (r.dismissedStage ?? a)>=b) {return false}
            return !covered(c,notes,sameSessionCount:sizes[c.source ?? ""] ?? 0)
        }.sorted { ($0.day,$0.title) > ($1.day,$1.title) }
    }
}
