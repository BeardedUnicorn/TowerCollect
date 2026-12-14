// Every screen out of a battle that the survey of 2026-12-14 visited (Tests/Fixtures/screens): what
// it is told to be from the words the recogniser read on it, the step from it towards a tab, and
// where an open box's X is found in its picture. None of it needs the game.

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

private let screens = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/screens")

/// A screen's words as `--look` printed them: "0.501,0.115  w0.181  Dissonant Run" (the middle,
/// up from the bottom as the recogniser gives it, and the width).
private func words(_ name: String) throws -> [Word] {
    let text = try String(contentsOf: screens.appendingPathComponent("\(name).words.txt"), encoding: .utf8)
    return text.split(separator: "\n").compactMap { line in
        guard let m = firstMatch(#"^(\d\.\d+),(\d\.\d+)  w(\d\.\d+)  (.+)$"#, in: String(line)),
              let x = Double(m[1]), let y = Double(m[2]), let w = Double(m[3]) else { return nil }
        return Word(text: m[4], box: CGRect(x: x - w / 2, y: y - 0.008, width: w, height: 0.016))
    }
}

private func screen(_ name: String) throws -> Screen { classify(try words(name)) }

@Suite struct HomeScreensTests {
    @Test func theSixTabsAreToldByTheirHeadings() throws {
        #expect(try screen("main-menu") == .mainMenu)
        #expect(try screen("workshop") == .home(.tab(.workshop)))
        #expect(try screen("workshop-ultimate") == .home(.tab(.workshop)))
        #expect(try screen("cards") == .home(.tab(.cards)))
        for name in ["modules", "modules-merge", "modules-shatter"] { #expect(try screen(name) == .home(.tab(.modules)), "\(name)") }
        #expect(try screen("labs") == .home(.tab(.labs)))
        #expect(try screen("shop") == .home(.tab(.shop)))
    }

    @Test func screensOnceTakenForABattleAreNotOne() throws {
        // The Workshop's "×82" badge, the event's "×2" boost, Battle History's "Wave 605", the
        // Perks box's "Selected Perks" and Dissonant Boosts' multipliers.
        for name in ["workshop", "event-missions", "event-bots", "battle-history", "perks-ban", "dissonant-boosts"] {
            let seen = try screen(name)
            if case .battle = seen { Issue.record("\(name) was taken for a battle") }
        }
    }

    @Test func pagesWithAWayBackAreToldByTheirStrip() throws {
        let pages = ["tournament": "TOURNAMENT", "event-missions": "EVENT", "event-shop": "EVENT", "event-bots": "EVENT",
                     "guild-guardian": "GUILD", "guild-store": "GUILD", "daily-missions": "DAILY MISSIONS", "themes-profile": "THEMES",
                     "themes-themes": "THEMES", "themes-relics": "THEMES", "inbox-mail": "INBOX", "inbox-news": "INBOX",
                     "inbox-news-article": "INBOX", "battle-history": "BATTLE HISTORY", "milestones": "MILESTONES"]
        for (name, heading) in pages {
            let seen = try screen(name)
            guard case .home(.page(let read)) = seen else { Issue.record("\(name): \(seen.name)"); continue }
            #expect(read.hasPrefix(heading), "\(name): \(read)")
        }
    }

    @Test func boxesAreToldByTheirTitles() throws {
        let boxes = ["settings": "Settings", "settings-stats": "Stats", "currency-spend-log": "Currency Spend Log", "settings-toggles": "Toggles",
                     "settings-notifications": "Notifications", "encyclopedia": "Encyclopedia", "settings-language": "Language",
                     "update-notes": "Update Notes", "perks-auto-pick": "Perks", "perks-ban": "Perks", "menu-battle-heat": "Battle Heat",
                     "currencies": "Currencies", "stones-packs": "Power Stones Packs", "dissonant-boosts": "Dissonant Boosts",
                     "card-chances": "Card Chances", "tournament-info": "Tournaments Info", "tournament-history": "Tournament History",
                     "modules-history": "Modules History", "modules-info": "Modules Information", "event-info": "Event Information",
                     "guild-info": "Guild Info", "labs-info": "Labs", "battle-report": "Battle Report", "battle-history-info": "Battle History Info"]
        for (name, title) in boxes {
            let seen = try screen(name)
            #expect(seen == .home(.box(title)), "\(name): \(seen.name)")
        }
    }

    @Test func theHeatBoxesStayTheBattlesPopUpAndAreClosedAsOne() throws {
        // The Tournament page's and the Difficulty panel's heat boxes say only what the battle's
        // does: they are its pop-up, which the way home closes by its X as it always has.
        #expect(try screen("tournament-heat") == .battle(modal: .none, popUp: tournamentHeatPopUp))
        #expect(try screen("menu-overheat") == .battle(modal: .none, popUp: tournamentHeatPopUp))
    }

    @Test func roundStatsStaysTheBattlesPopUpThoughItsFirstHeadingIsBattleReport() {
        // The top of ROUND STATS (the user's picture of 2026-12-03): its "Battle Report" heading is
        // where the home Battle Report box has its title.
        let given: [(String, Double, Double)] = [("$ 18.59M", 0.03, 0.066), ("46.11B", 0.07, 0.105), ("ROUND STATS", 0.37, 0.166),
                                                 ("Battle Report", 0.40, 0.234), ("Game Time", 0.235, 0.272), ("21h 43m 16s", 0.625, 0.272),
                                                 ("Tier", 0.235, 0.328), ("6", 0.755, 0.328), ("Wave", 0.235, 0.356), ("3049", 0.71, 0.356)]
        let seen = given.map { Word(text: $0.0, box: CGRect(x: $0.1, y: 1 - $0.2 - 0.009, width: Double($0.0.count) * 0.011, height: 0.018)) }
        #expect(classify(seen) == .battle(modal: .none, popUp: "Round Stats"))
    }

    @Test func theStepTowardsCardsFromEachKindOfScreen() throws {
        func step(_ name: String, mark: CGPoint? = nil, to tab: HomeTab = .cards) throws -> HomeStep {
            let seen = try words(name)
            return homeStep(to: tab, screen: classify(seen), words: seen, closeMark: mark)
        }
        #expect(try step("cards") == .arrived)
        #expect(try step("main-menu", to: .battle) == .arrived)
        // Another tab: the Cards icon on the bottom bar.
        for name in ["main-menu", "workshop", "labs", "shop", "modules"] {
            guard case .tap(let across, let down, _) = try step(name) else { Issue.record("\(name): no tap"); continue }
            #expect(abs(across - HomeTab.cards.across) < 0.001 && abs(down - HomeTab.barDown) < 0.001, "\(name)")
        }
        // A page: its strip along the bottom.
        guard case .tap(_, let down, let why) = try step("tournament") else { Issue.record("tournament: no tap"); return }
        #expect(down > 0.9 && why.contains("Tap To Return"))
        // A box: its X, wherever it was found; the update notes, their OK.
        #expect(try step("settings", mark: CGPoint(x: 0.77, y: 0.17)) == .tap(across: 0.77, down: 0.17, why: "the X of the Settings box"))
        guard case .tap(_, let okDown, let okWhy) = try step("update-notes") else { Issue.record("update notes: no tap"); return }
        #expect(okDown > 0.85 && okWhy.hasPrefix("OK"))
        // A box with no X found: looked at again, nothing tapped.
        #expect(try step("settings") == .wait)
    }

    @Test func aBattleIsNeverStepped() {
        let battle = [Word(text: "$30.30M", box: CGRect(x: 0.08, y: 0.926, width: 0.06, height: 0.016)),
                      Word(text: "x5.0", box: CGRect(x: 0.67, y: 0.487, width: 0.06, height: 0.016)),
                      Word(text: "Tier 1", box: CGRect(x: 0.55, y: 0.443, width: 0.06, height: 0.016)),
                      Word(text: "Wave 64", box: CGRect(x: 0.55, y: 0.424, width: 0.06, height: 0.016)),
                      Word(text: "29.09B / 29.09B", box: CGRect(x: 0.25, y: 0.41, width: 0.1, height: 0.016))]
        #expect(classify(battle) == .battle(modal: .none, popUp: nil))
        #expect(homeStep(to: .cards, screen: classify(battle), words: battle, closeMark: CGPoint(x: 0.8, y: 0.1)) == .refuse("a battle is showing"))
    }

    @Test func aBoxsXIsFoundByItsLookAndNothingElseIsTakenForOne() throws {
        // Where the survey tapped each X (points of a 642 × 951 window), as fractions.
        let boxes: [String: (Double, Double)] = ["settings": (496.0 / 642, 160.0 / 951), "stones-packs": (526.0 / 642, 72.0 / 951),
                                                  "card-chances": (570.0 / 642, 188.0 / 951), "battle-history-info": (496.0 / 642, 314.0 / 951),
                                                  "tournament-heat": (530.0 / 642, 118.0 / 951), "perks-ban": (510.0 / 642, 104.0 / 951),
                                                  "currencies": (486.0 / 642, 174.0 / 951)]
        for (name, tapped) in boxes {
            let image = try #require(loadImage(screens.appendingPathComponent("\(name).png").path))
            let mark = try #require(boxCloseMark(image), "\(name): no X found")
            #expect(abs(Double(mark.x) - tapped.0) < 0.02 && abs(Double(mark.y) - tapped.1) < 0.02, "\(name): \(mark)")
        }
        for name in ["update-notes", "main-menu", "cards", "workshop", "tournament", "labs", "event-missions", "modules", "daily-missions"] {
            let image = try #require(loadImage(screens.appendingPathComponent("\(name).png").path))
            #expect(boxCloseMark(image) == nil, "\(name): an X was found")
        }
    }
}
