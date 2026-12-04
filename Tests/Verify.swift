import Foundation

@main struct Verify {
    static func msg(_ role:String,_ text:String,_ ts:String,_ phase:String?=nil) -> String {
        var p:[String:Any]=["type":"message","role":role,"content":[["text":text]]]
        if let phase {p["phase"]=phase}
        return json(["type":"response_item","timestamp":ts,"payload":p])
    }
    static func json(_ o:[String:Any]) -> String { String(decoding:try! JSONSerialization.data(withJSONObject:o),as:UTF8.self) }
    static func main() throws {
        let note=WorkLog.parseNote("### 첫 작업\n오류 ORA-01795\n```sh\n## not a heading\n```\n### 둘째 작업\n검증 완료",day:"2026-11-30",source:"file:///test")
        precondition(note.count==2 && note[0].body.contains("not a heading") && note[0].searchText.contains("ORA-01795"))
        precondition(WorkLog.date("2026-02-30")==nil && WorkLog.date("2026-11-30") != nil)
        precondition(WorkLog.day(WorkLog.iso("2026-11-29T15:05:00Z")!)=="2026-11-30")
        precondition(WorkLog.proposalStage("운영 반영 완료를 확인했습니다.") == .deployed)
        precondition(WorkLog.proposalStage("이미지 빌드가 실패했습니다. 다음 승인 대기.") == nil)
        precondition(WorkLog.proposalStage("쿼리 작성했습니다. 실행하지 않았습니다.") == nil)
        let today = WorkLog.iso("2026-11-30T14:59:59Z")!
        let midnight = WorkLog.iso("2026-11-30T15:00:00Z")!
        let snapshot = WidgetSnapshot.make(from: note, for: today)
        precondition(snapshot.day == "2026-11-30" && snapshot.count(for: today) == 2)
        precondition(snapshot.count(for: midnight) == nil)
        precondition(WidgetSnapshot.linkedDay(WidgetSnapshot.link(for: snapshot.day)) == snapshot.day)
        precondition(WidgetSnapshot.linkedDay(URL(string: "worklog://calendar/2026-02-30")!) == nil)
        precondition(WidgetSnapshot.linkedDay(URL(string: "https://calendar/2026-11-30")!) == nil)
        precondition(WidgetSnapshot.linkedDay(URL(string: "worklog://calendar/2026-11-30?unexpected=1")!) == nil)

        let legacyJSON = Data(#"{"day":"2026-11-30","count":2}"#.utf8)
        let legacySnapshot = try JSONDecoder().decode(WidgetSnapshot.self, from: legacyJSON)
        precondition(legacySnapshot.count(for: today) == 2 && legacySnapshot.monthCounts == nil)
        precondition(legacySnapshot.monthlyCount(for: "2026-11-30") == 2)
        precondition(legacySnapshot.monthlyCount(for: "2026-11-29") == nil)
        var repeated = note[0]
        repeated.affectedDays = ["2026-11-30", "2026-11-30", "2026-12-01", "2027-01-01"]
        let months = WidgetSnapshot.make(from: [repeated, note[1]], for: today)
        precondition(months.monthlyCount(for: "2026-11-30") == 2)
        precondition(months.monthlyCount(for: "2026-12-01") == 1)
        precondition(months.monthlyCount(for: "2026-12-02") == 0)
        precondition(months.monthlyCount(for: "2027-01-01") == nil)
        precondition(months.monthlyCount(for: "2026-11-31") == nil)
        let december = WidgetSnapshot.make(from: [repeated], for: midnight)
        precondition(december.monthlyCount(for: "2027-01-01") == 1)
        let sixWeeks = WidgetSnapshot.monthCells(for: WorkLog.date("2026-08-15")!)
        precondition(sixWeeks.count == 42 && sixWeeks[6] == "2026-08-01" && sixWeeks[36] == "2026-08-31")
        let leap = WidgetSnapshot.monthCells(for: WorkLog.date("2028-02-01")!)
        precondition(leap.compactMap { $0 }.count == 29 && leap.contains("2028-02-29"))
        precondition(leap.compactMap { $0 }.allSatisfy { WidgetSnapshot.linkedDay(WidgetSnapshot.link(for: $0)) == $0 })

        var long = note[0]
        long.title = "  private   title \n " + String(repeating: "x", count: 90)
        long.body = "BODY MUST NOT REACH WIDGET"
        let summary = WidgetSnapshot.make(from: [long, note[1], repeated], for: today)
        let encodedSummary = try JSONEncoder().encode(summary)
        precondition(!String(decoding: encodedSummary, as: UTF8.self).contains(long.body))
        precondition(!String(decoding: encodedSummary, as: UTF8.self).contains("file:///test"))
        precondition(summary.titles(for: "2026-11-30").count == 2)
        precondition(summary.titles(for: "2026-11-30")[0].hasPrefix("private title "))
        precondition(summary.titles(for: "2026-11-30")[0].count == 64)
        precondition(summary.monthlyCount(for: "2025-11-01") == 0)
        precondition(summary.monthlyCount(for: "2025-10-31") == nil)
        precondition(WidgetSnapshot.selectable("2025-11-01", relativeTo: today))
        precondition(!WidgetSnapshot.selectable("2026-12-01", relativeTo: today))
        precondition(WidgetCalendarSelection.resolve(.init(day: "2025-10-31"), relativeTo: today) == "2026-11-30")
        precondition(WidgetCalendarSelection.resolve(.init(day: "2026-10-09"), relativeTo: today) == "2026-10-09")

        let session="deadbeef-1234-1234-1234-0123456789ab"
        let start=json(["type":"session_meta","payload":["id":session,"cwd":"/Users/test/project"]])
        let time="2026-11-30T07:40:00Z"
        let u1=msg("user","ODR 집단분쟁 AI 사건 등록을 조사해줘",time)
        let failure=msg("assistant","DB 반영이 실패했습니다. 승인 대기입니다.",time,"final_answer")
        let check=msg("assistant","개발계 목록을 확인했습니다.\n샘플을 대조했어.",time,"final_answer")
        let advanced=msg("assistant","개발계 배포를 완료했습니다.\n다음 날 새 파드를 확인.", "2026-12-01T03:00:00Z","final_answer")
        let u2=msg("user","두 번째 작업으로 포털 접근 정책을 확인해줘",time)
        let check2=msg("assistant","포털 정책을 확인했습니다.\n코드는 공개하지 않습니다.\n```secret\nnot copied\n```",time,"final_answer")
        let commentary=msg("assistant","운영 배포를 완료했습니다.",time,"commentary")
        func input(_ parts:[String])->[WorkItem] {WorkLog.transcript(([start]+parts).joined(separator:"\n"),fallbackID:"missing",since:"2026-11-30")}
        precondition(input([u1,failure]).isEmpty && input([u1,commentary]).isEmpty)
        let base=input([u1,failure,check,u2,check2])
        precondition(base.count==2 && base.allSatisfy{$0.source=="codex://threads/"+session})
        precondition(base.allSatisfy{!$0.body.contains("not copied")})
        let selected=base.first{$0.title.contains("개발계")}!
        let approved=[selected.id:Review(item:selected,skipped:false)]
        precondition(WorkLog.pending(base,notes:[],reviews:approved).count==1)
        precondition(WorkLog.pending(base,notes:[],reviews:[selected.id:Review(item:selected,skipped:true)]).count==1)
        let update=input([u1,check,advanced])
        precondition(update.count==1 && update[0].id==selected.id && update[0].days.count==2)
        precondition(WorkLog.pending(update,notes:[],reviews:approved).count==1)
        let known=WorkLog.parseNote("### 완료 기록\n[세션](codex://threads/"+session+")",day:"2026-11-30",source:"file:///this")
        precondition(WorkLog.pending([selected],notes:known,reviews:[:]).isEmpty)
        precondition(WorkLog.pending(base,notes:known,reviews:[:]).count==2)
        let unrelated=WorkLog.transcript([json(["type":"session_meta","payload":["id":session,"cwd":"/Users/test/.orca/bot"]]),u1,check].joined(separator:"\n"),fallbackID:"",since:"2026-11-30")
        precondition(unrelated.isEmpty)
        print("PASS: widget month grid, snapshot compatibility, date links, note parsing, KST, failure and commentary exclusion, work identity, skip/confirm dedup, stage update, source coverage")
        if CommandLine.arguments.contains("--probe-local") {
            let home=FileManager.default.homeDirectoryForCurrentUser
            let notes=try WorkLog.notes(home.appendingPathComponent("Documents/Obsidian Vault/Work Logs"))
            let proposals=try WorkLog.recent(home.appendingPathComponent(".codex/sessions"))
            let review=WorkLog.pending(proposals,notes:notes,reviews:[:])
            print("Read-only import: \(Set(notes.map(\.day)).count) dates, \(notes.count) entries, \(proposals.count) extracted candidates, \(review.count) eligible for human review")
            precondition(!notes.isEmpty)
        }
    }
}
