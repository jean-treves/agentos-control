import Foundation
import Testing

/// Widget extension shapes (AgentOSWidgets/WidgetModels.swift is compiled into this bundle).
/// Fixtures copy the live GETs of 2026-11-18 (and the branch specs for quota/announcements/graphs).
struct WidgetModelsTests {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try HostJSON.decode(type, from: Data(json.utf8))
    }

    @Test func hostDateReadsEpochIsoAndFractionalIso() throws {
        let dates = try decode([HostDate].self, #"[1795012934, "2026-11-19T07:30:00+00:00", "2026-11-18T14:58:25.123Z"]"#)
        #expect(dates[0].date == Date(timeIntervalSince1970: 1_795_012_934))
        #expect(dates[1].date == Date(timeIntervalSince1970: 1_795_073_400))
        #expect(abs(dates[2].date.timeIntervalSince1970 - 1_795_013_905.123) < 0.001)
        #expect(throws: DecodingError.self) { try decode([HostDate].self, #"["demain"]"#) }
    }

    @Test func activityRunsAndPendingDecode() throws {
        let health = try decode(MacHealth.self, """
        {"available":true,"age_s":2.8,"cpu_pct":69.5,"mem_pressure_pct":59,"disk_free_gb":43.1,"battery_pct":36,
         "verdict":{"reasons":["mémoire sous pression"],"label":"À surveiller","level":"warn"},"top_cpu":[]}
        """)
        #expect(health.verdict?.label == "À surveiller" && health.memPressurePct == 59)
        let runs = try decode(RunsPage.self, """
        {"runs":[{"run_id":"b50d","prompt":"apprendre","source":"task:t_7","status":"failed","created_at":1795012934,
          "updated_at":1795012934,"command":"apprendre","title":"Apprendre : préparer la séance"}]}
        """)
        #expect(runs.runs[0].title == "Apprendre : préparer la séance")
        #expect(AgentOSSnapshot.frenchStatus(runs.runs[0].status) == "échec")
        #expect(try decode(PendingPage.self, #"{"pending":[{"id":"x","capability":null}]}"#).pending.count == 1)
    }

    @Test func nextSlotIsTheSoonestRunnableTaskInTheFuture() throws {
        let tasks = try decode(TasksPage.self, """
        {"tasks":[
          {"title":"Courrier","status":"queued","next_run_at":"2026-11-19T07:30:00+00:00"},
          {"title":"Recap 19:00","status":"queued","next_run_at":"2026-11-18T18:00:00+00:00"},
          {"title":"Passé","status":"queued","next_run_at":"2026-11-18T08:00:00+00:00"},
          {"title":"En pause","status":"paused","next_run_at":"2026-11-18T16:00:00+00:00"},
          {"title":"Veille","status":"deferred","next_run_at":"2026-12-01T00:00:00+00:00"},
          {"title":"Fait","status":"done","next_run_at":null}]}
        """)
        let now = try #require(HostDate.parse("2026-11-18T15:00:00+00:00"))
        #expect(tasks.nextSlot(after: now)?.title == "Recap 19:00")
    }

    @Test func quotaDecodesTheSpecShape() throws {
        let quota = try decode(Quota.self, """
        {"five_hour":{"used_pct":42.5,"resets_at":"2026-11-18T18:00:00+01:00"},
         "seven_day":{"used_pct":18,"resets_at":1795600000},"tokens":{"input":1200,"output":300},
         "source":"statusline","observed_at":"2026-11-18T15:55:00+01:00","stale":false}
        """)
        #expect(quota.fiveHour?.usedPct == 42.5 && quota.sevenDay?.resetsAt?.date == Date(timeIntervalSince1970: 1_795_600_000))
        #expect(quota.stale == false && quota.source == "statusline")
    }

    @Test func announcementsDecode() throws {
        let page = try decode(Announcements.self, """
        {"items":[{"ts":"2026-11-18T14:58:25.123Z","level":"warn","title":"Safari : miroir des groupes en échec",
                   "detail":"","section":"resultats"},
                  {"ts":"2026-11-18T14:50:00.000Z","level":"info","title":"Nouvelle édition du journal (matin)",
                   "detail":"7 newsletters · Latent Space, Semianalysis","section":"journal"}]}
        """)
        #expect(page.items.map(\.section) == ["resultats", "journal"])
    }

    @Test func graphsPickTheFeaturedOneElseTheFirst() throws {
        let json = """
        {"date":"2026-11-18","featured_id":"soir-1","graphs":[
          {"id":"midi-1","title":"A","source":"S","caption":null,"link":null,"edition":"midi",
           "image_url":"http://127.0.0.1:3107/api/newsletters/graphs/2026-11-18/midi-1.png"},
          {"id":"soir-1","title":"B","source":"S","caption":"c","link":"https://x","edition":"soir",
           "image_url":"http://127.0.0.1:3107/api/newsletters/graphs/2026-11-18/soir-1.png"}]}
        """
        let day = try decode(DayGraphs.self, json)
        #expect(day.featured?.title == "B")
        #expect(day.featured?.imageUrl?.lastPathComponent == "soir-1.png")
        let none = try decode(DayGraphs.self, #"{"date":"2026-11-01","featured_id":null,"graphs":[]}"#)
        #expect(none.featured == nil)
    }

    @Test func learningLinesFollowTheSessionState() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Paris"))
        let empty = try decode(LearningToday.self, """
        {"date":"2026-11-18","weekday":true,"slots":{"main":["11:30","12:00"],"deep":["15:30","16:00"]},
         "main":null,"deep":null,"progress":[{"track":"algo","title":"Algo","total":20,"mastered":0}]}
        """)
        let morning = try #require(HostDate.parse("2026-11-18T09:00:00+01:00"))
        let afternoon = try #require(HostDate.parse("2026-11-18T14:00:00+01:00"))
        #expect(empty.line("main", now: morning, calendar: calendar) == "11:30–12:00 · en préparation")
        #expect(empty.line("main", now: afternoon, calendar: calendar) == "Non préparée")

        let ready = try decode(LearningToday.self, """
        {"date":"2026-11-18","weekday":true,"slots":{"main":["11:30","12:00"],"deep":["15:30","16:00"]},
         "main":{"concept_id":"algo.big-o","title":"Notation grand O","minutes":15,"questions":[],"answered":null},
         "deep":{"concept_id":"quant.kelly","title":"Kelly","minutes":15,"questions":[],
                 "answered":{"kind":"deep","score":3,"correct":[true,true,true,false],"corrections":[]}}}
        """)
        #expect(ready.line("main", now: morning, calendar: calendar) == "11:30–12:00 · Notation grand O")
        #expect(ready.line("deep", now: afternoon, calendar: calendar) == "Faite · 3/4")
    }

    @Test func shortcutListPutsLabelledHotkeysBeforeSystemOnes() throws {
        // Shape of ~/.trinagochi/shortcuts.json served by :8420/api/shortcuts (2026-11-22).
        let list = try decode(ShortcutList.self, """
        {"generated":1795350000,"hammerspoon":[{"label":"Cheatsheets","combo":"⌃⌥⌘C"},{"label":"?","combo":"⌥⌘X"}],
         "system":[{"unsure":false,"combo":"⌘`","label":"Fenêtre suivante de l'app"}]}
        """)
        #expect(list.rows.map(\.combo) == ["⌃⌥⌘C", "⌘`"])
    }
}
