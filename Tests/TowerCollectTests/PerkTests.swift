// Perks: a name matched to the catalog, the bar at the top of the battle screen, the list, and
// the lines they are written as. None of it needs the game.

import CoreGraphics
import Foundation
import Testing
@testable import towercollect

/// Words, each given by its text and where its middle is (across, and UP from the bottom, as the
/// recogniser gives them).
private func words(_ given: [(String, Double, Double)], width: Double = 0.3) -> [Word] {
    given.map { Word(text: $0.0, box: CGRect(x: $0.1 - width / 2, y: $0.2 - 0.008, width: width, height: 0.016)) }
}

/// A part of the SDK's catalog (PERK_IMPORT_CATALOG of @beardedunicorn/thetowersdk 3.9.0), as perks.ts writes it.
private let catalogJSON = #"""
{"source":"@beardedunicorn/thetowersdk 3.9.0","perks":[
{"index":0,"pool":"standard","name":"x1.20 Max Health","maxLevel":5},
{"index":1,"pool":"standard","name":"x1.15 Damage","maxLevel":5},
{"index":2,"pool":"standard","name":"x1.75 Health Regen","maxLevel":5},
{"index":3,"pool":"standard","name":"x1.15 All Coin Bonuses","maxLevel":5},
{"index":7,"pool":"standard","name":"Orbs +1","maxLevel":2},
{"index":9,"pool":"standard","name":"Defense Percent +4.00%","maxLevel":5},
{"index":10,"pool":"standard","name":"Perk Wave Requirement -20.00%","maxLevel":3},
{"index":12,"pool":"standard","name":"Increase Max Game Speed by +1.00","maxLevel":1},
{"index":13,"pool":"standard","name":"x1.15 Cash Bonus","maxLevel":5},
{"index":14,"pool":"standard","name":"x1.15 Defense Absolute","maxLevel":5},
{"index":24,"pool":"ultimate_weapon","name":"Golden Tower Bonus x1.5","maxLevel":1},
{"index":40,"pool":"trade_off","name":"x1.50 Tower Damage, but Bosses Have 8x Health","maxLevel":1},
{"index":41,"pool":"trade_off","name":"x1.80 Coins, but Tower Max Health -70%","maxLevel":1},
{"index":44,"pool":"trade_off","name":"Ranged Enemies Attack Distance Reduced, but Tower Ranged Enemies Damage x3","maxLevel":1},
{"index":47,"pool":"trade_off","name":"Tower Health Regen x8.00, but Tower Max Health -60%","maxLevel":1}
],"unlocks":[
{"text":"Chain Lightning unlocked","perkIndex":11,"ultimateWeaponIndex":0},
{"text":"Death Wave unlocked","perkIndex":11,"ultimateWeaponIndex":2},
{"text":"Chrono Field unlocked","perkIndex":11,"ultimateWeaponIndex":3}
]}
"""#
private let catalog = try! parsePerkCatalog(Data(catalogJSON.utf8))

@Suite struct PerkNameTests {
    @Test func theCatalogIsReadAsPerksTsWritesIt() throws {
        #expect(catalog.perks.count == 15 && catalog.source == "@beardedunicorn/thetowersdk 3.9.0")
        #expect(catalog.perks[12] == Perk(index: 41, pool: "trade_off", name: "x1.80 Coins, but Tower Max Health -70%", maxLevel: 1))
        #expect(throws: PerkError.self) { try parsePerkCatalog(Data(#"{"upgrades":[]}"#.utf8)) }
        #expect(catalog.unlocks.count == 3 && catalog.unlocks[2] == PerkUnlock(text: "Chrono Field unlocked", perkIndex: 11, ultimateWeaponIndex: 3))
        // One written before TheTowerSDK 3.9.0 has no unlock lines.
        #expect(try parsePerkCatalog(Data(#"{"perks":[]}"#.utf8)).unlocks.isEmpty)
        #expect(throws: PerkError.self) { try parsePerkCatalog(Data(#"{"perks":[],"unlocks":[{"text":"Spotlight unlocked"}]}"#.utf8)) }
    }

    @Test func anExactNameIsItsPerk() {
        let match = catalog.match("x1.80 Coins, but Tower Max Health -70%")
        #expect(match.perk?.index == 41 && match.distance == 0)
        #expect(match.object["perk"] as? String == "x1.80 Coins, but Tower Max Health -70%")
        #expect(match.object["index"] as? Int == 41 && match.object["pool"] as? String == "trade_off")
        // The name as the catalog has it says nothing more than the name.
        #expect(match.object["raw"] == nil)
        #expect(catalog.match("  Perk Wave Requirement -20.00%  ").perk?.index == 10)
    }

    @Test func aMisreadIsStillItsPerk() {
        // A letter dropped, two swapped, and the recogniser's Cyrillic for the game's letters.
        #expect(catalog.match("x1.80 Coins, but Twer Max Health -70%").perk?.index == 41)
        #expect(catalog.match("Perk Wave Reqiurement -20.00%").perk?.index == 10)
        #expect(catalog.match("х1.20 Мах Health").perk?.index == 0)
        #expect(catalog.match("Golden Tovver Bonus x1.5").perk?.index == 24)
        // A 1 read as a letter after its sign is the digit; a letter in a word is not.
        #expect(catalog.match("Orbs +I").perk?.index == 7 && catalog.match("Orbs + l").perk?.index == 7)
        #expect(catalog.match("x1.15 Damage").perk?.index == 1 && catalog.match("Orbs +Island").perk == nil)
        // What was read is kept beside the catalog's name.
        let match = catalog.match("x1.75 Halth Regen")
        #expect(match.perk?.index == 2 && match.distance == 1 && match.object["raw"] as? String == "x1.75 Halth Regen")
    }

    /// A lab changes a perk's value: the game writes its own number, and it is the same perk.
    @Test func anotherValueIsTheSamePerkAndIsKept() {
        let match = catalog.match("x2.07 Coins, but Tower Max Health -70%")
        #expect(match.perk?.index == 41)
        #expect(match.object["raw"] as? String == "x2.07 Coins, but Tower Max Health -70%")
        #expect(catalog.match("Perk Wave Requirement -25.00%").perk?.index == 10)
    }

    @Test func whatIsNoPerkIsKeptAsItWasRead() {
        let none = catalog.match("Research Complete:")
        #expect(none.perk == nil && none.raw == "Research Complete:")
        #expect(none.object["perk"] as? String == "Research Complete:" && none.object["unmatched"] as? Bool == true && none.object["index"] == nil)
        // A short name is not guessed at: one letter of four is another word.
        #expect(catalog.match("Orks +1").perk == nil)
        #expect(catalog.match("").perk == nil)
    }

    /// The battle screen writes things that read like perks and are not: a card of the upgrade
    /// panel, and the notice of a free upgrade (peek of 2026-12-02 21:28:53: "+1 Defense Absolute").
    @Test func whatIsOnlyWrittenLikeAPerkIsNotOne() {
        #expect(catalog.match("Damage").perk == nil)
        #expect(catalog.match("Health Regen").perk == nil)
        #expect(catalog.match("+1 Defense Absolute").perk == nil)
        #expect(catalog.match("x1.15 Defense Absolute").perk?.index == 14)
        #expect(catalog.match("Defense Absolute").perk == nil)
    }

    @Test func aTextIsItsLettersAndTheSignsOfItsNumbers() {
        #expect(PerkText("x1.80 Coins, but Tower Max Health -70%") == PerkText("X 1.80 coins but tower max health - 70 %"))
        #expect(PerkText("x1.50 Tower Damage, but Bosses Have 8x Health").signs == ["x", "x"])
        #expect(PerkText("x1.50 Tower Damage, but Bosses Have 8x Health").letters == "towerdamagebutbosseshavehealth")
        #expect(PerkText("Free Upgrade Chance for All +5.0%").signs == ["+"])
        // The x of a word is a letter: "Max" keeps its own.
        #expect(PerkText("x1.20 Max Health").letters == "maxhealth")
        #expect(PerkText("Increase Max Game Speed by +1.00").letters == "increasemaxgamespeedby")
    }
}

@Suite struct PerkBarTests {
    /// The bar as the recogniser gave it on kept pictures (out/, 2026-12-02 and 12-03): whole,
    /// behind the modal, over GAME STATS with its stroke read as a 7, and as two words.
    @Test func theBarIsReadAsTheRecogniserGaveIt() {
        #expect(perkBar(text: "806 / 858") == PerkBar(wave: 806, next: 858))
        #expect(perkBar(text: "1/ 192") == PerkBar(wave: 1, next: 192))
        #expect(perkBar(text: "23977 2453") == PerkBar(wave: 2397, next: 2453))
        #expect(perkBar(text: "1859 1901") == PerkBar(wave: 1859, next: 1901))
        #expect(perkBar(text: "Boss Stats") == nil)
        #expect(perkBar(text: "$ 17.10M") == nil)
        #expect(perkBar(text: "858 / 806") == nil)
    }

    @Test func theBarIsFoundAtTheTopOfALook() {
        // unknown-2026-12-03T04-47-16-176.png: the modal on STATS, a "Research Complete" notice over its title.
        let behindModal = words([("806 / 858", 0.509, 0.935), ("$ 17.10M", 0.096, 0.933), ("Research Complete:", 0.501, 0.881), ("WAVE INFO", 0.318, 0.781)])
        #expect(perkBar(in: behindModal) == PerkBar(wave: 806, next: 858))
        // peek-2026-12-02T21-28-53-651.png: the two numbers as two words.
        let split = words([("$ 1.17M", 0.08, 0.93), ("1859", 0.47, 0.94), ("1901", 0.55, 0.94), ("Wave 1859", 0.61, 0.43)], width: 0.06)
        #expect(perkBar(in: split) == PerkBar(wave: 1859, next: 1901))
        // battle-ended-2026-12-02T22-30-44-408.png, as the tool's own recogniser read it.
        let ended = words([("23977 2453", 0.506, 0.935), ("$2.42M", 0.092, 0.932), ("GAME STATS", 0.5, 0.735), ("Wave 2397", 0.501, 0.685)])
        #expect(perkBar(in: ended) == PerkBar(wave: 2397, next: 2453))
        // The same figures lower down are not the bar.
        #expect(perkBar(in: words([("806 / 858", 0.5, 0.6)])) == nil)
        #expect(perkBar(in: words([("109.38B / 6.67B", 0.30, 0.42)])) == nil)
    }

    /// Each read given as two looks would give it.
    private func feed(_ watch: inout PerkBarWatch, _ wave: Int, _ next: Int) -> PerkBarChange? {
        let first = watch.saw(PerkBar(wave: wave, next: next), wave: wave)
        return first ?? watch.saw(PerkBar(wave: wave, next: next), wave: wave)
    }

    /// The battle of 2026-12-02 05:42 (out/2026-12-02T01-27-38), by the bar its pictures showed.
    @Test func aPerkIsTakenWhenTheNextWaveMoves() {
        var watch = PerkBarWatch()
        #expect(feed(&watch, 10, 192) == nil)
        #expect(watch.next == 192 && watch.fromStart)
        #expect(feed(&watch, 191, 192) == nil)
        #expect(feed(&watch, 192, 300) == PerkBarChange(wave: 192, before: 192, next: 300, taken: 1, fromStart: true))
        #expect(feed(&watch, 203, 300) == nil)
        // A wave the Wave Skip card jumped over: the perk is seen at the first wave after.
        #expect(feed(&watch, 303, 450) == PerkBarChange(wave: 303, before: 300, next: 450, taken: 2, fromStart: true))
        #expect(feed(&watch, 486, 600)?.taken == 3)
        #expect(feed(&watch, 689, 726)?.taken == 4)
        #expect(feed(&watch, 786, 792)?.taken == 5)
        #expect(feed(&watch, 791, 792) == nil)
        let change = feed(&watch, 794, 858)
        #expect(change?.taken == 6 && change?.before == 792 && change?.next == 858)
        #expect(change?.text == "Perk 6 taken, due at wave 792: seen at wave 794, the next comes at 858")
    }

    @Test func aNewNumberIsBelievedWhenItHasBeenReadTwice() {
        var watch = PerkBarWatch()
        _ = feed(&watch, 1, 192)
        #expect(watch.saw(PerkBar(wave: 192, next: 300), wave: 192) == nil)
        #expect(watch.wantsAnotherRead)
        // The wave turned before the second read: the perk is put at the wave it was first seen.
        #expect(watch.saw(PerkBar(wave: 193, next: 300), wave: 193)?.wave == 192)
        #expect(!watch.wantsAnotherRead)
        // One read of another number, and then the old one again, is a misread.
        #expect(watch.saw(PerkBar(wave: 300, next: 950), wave: 300) == nil)
        #expect(watch.saw(PerkBar(wave: 300, next: 450), wave: 300) == nil)
        #expect(watch.saw(PerkBar(wave: 300, next: 450), wave: 300)?.next == 450)
    }

    @Test func aReadThatIsNotOfTheWaveShowingIsLeft() {
        var watch = PerkBarWatch()
        _ = feed(&watch, 1, 192)
        // The title says wave 192; a bar read as wave 792 is a misread.
        #expect(watch.saw(PerkBar(wave: 792, next: 858), wave: 192) == nil)
        #expect(watch.saw(PerkBar(wave: 792, next: 858), wave: 192) == nil)
        #expect(watch.next == 192 && watch.taken == 0)
        // A number that moves before its wave has come is not a perk either.
        #expect(feed(&watch, 100, 300) == nil)
        #expect(watch.taken == 0)
    }

    @Test func aNumberReadWrongIsPutRightWithoutAPerk() {
        var watch = PerkBarWatch()
        _ = feed(&watch, 1, 192)
        #expect(feed(&watch, 192, 380)?.taken == 1)
        // The bar says 300 on the waves after: at one wave it is not yet believed, at two it is.
        #expect(feed(&watch, 193, 300) == nil)
        let right = feed(&watch, 194, 300)
        #expect(right?.corrects == 380 && right?.next == 300 && right?.taken == 1)
        #expect(right?.fields["corrects"] as? Int == 380)
        #expect(feed(&watch, 300, 450)?.taken == 2)
    }

    /// The run of 2026-12-03 20:44: the title said wave 2988 while the bar said 2990 / 3059.
    @Test func theBarMayRunAheadOfTheTitle() {
        var watch = PerkBarWatch()
        #expect(watch.saw(PerkBar(wave: 2990, next: 3059), wave: 2988) == nil)
        #expect(watch.saw(PerkBar(wave: 2990, next: 3059), wave: 2988) == nil)
        #expect(watch.next == 3059 && !watch.fromStart)
        #expect(watch.saw(PerkBar(wave: 3060, next: 3129), wave: 3058) == nil)
        // The perk is put at the wave the bar gave, not the title's.
        #expect(watch.saw(PerkBar(wave: 3061, next: 3129), wave: 3060)?.wave == 3060)
    }

    @Test func aBattleMetPartWayCountsWhatItSees() {
        var watch = PerkBarWatch()
        #expect(feed(&watch, 1290, 1320) == nil)
        #expect(!watch.fromStart)
        let change = feed(&watch, 1320, 1403)
        #expect(change?.taken == 1 && change?.fromStart == false)
        #expect(change?.text.hasPrefix("Perk (1 seen) taken") == true)
        // A read a wave low (2996 read as 2995) is a misread, not a new battle.
        #expect(feed(&watch, 1319, 1403) == nil)
        #expect(watch.taken == 1 && !watch.fromStart && watch.lastWave == 1320)
        // A lower wave is a new battle: the count starts again.
        #expect(feed(&watch, 1, 192) == nil)
        #expect(watch.taken == 0 && watch.next == 192 && watch.fromStart)
    }
}

/// The list as the probe of 2026-12-03 read it (perks-2026-12-03T19-50-22-746.png, wave 2417):
/// each word with its place across and DOWN the window, as the probe printed them.
private let probed: [(String, Double, Double)] = [
    ("Perks", 0.499, 0.113), ("Auto Pick Perks", 0.529, 0.169), ("Selected Perks", 0.501, 0.223),
    ("x1.25 Defense Absolute", 0.474, 0.297), ("Extra set of inner mines", 0.481, 0.387), ("Orbs +2", 0.366, 0.476),
    ("x2.18 max health", 0.430, 0.568), ("Interest x1.64", 0.408, 0.658), ("x1.74 all coins bonuses", 0.472, 0.747),
    ("x1.82 coins, but tower max health", 0.549, 0.825), ("-70.0%", 0.362, 0.850), ("............1", 0.569, 0.923)]
private func probedWords(_ given: [(String, Double, Double)] = probed) -> [Word] {
    // A word is about as wide as its text: 0.012 of the window a letter in this panel.
    given.map { Word(text: $0.0, box: CGRect(x: $0.1 - Double($0.0.count) * 0.006, y: 1 - $0.2 - 0.009, width: Double($0.0.count) * 0.012, height: 0.018)) }
}
private let fullCatalog: PerkCatalog? = try? loadPerkCatalog()

@Suite struct PerkListTests {
    /// With the SDK's whole catalog (perks.json, which ./capture and `pnpm perks` write).
    @Test(.enabled(if: fullCatalog != nil)) func theProbedListIsNamed() throws {
        let listed = perksListed(in: probedWords(), catalog: try #require(fullCatalog))
        #expect(listed.map { $0.match.perk?.index } == [14, 23, 7, 0, 5, 3, 41])
        #expect(listed.allSatisfy { $0.match.unlock == nil })
        #expect(listed.map { $0.match.raw } == ["x1.25 Defense Absolute", "Extra set of inner mines", "Orbs +2", "x2.18 max health", "Interest x1.64",
                                                "x1.74 all coins bonuses", "x1.82 coins, but tower max health -70.0%"])
        // The value a row shows is what the perk has come to.
        #expect(listed[3].values == ["2.18"] && listed[6].values == ["1.82", "70.0"])
    }

    /// The probed list as frames of a film: the rows moved up by a scroll between frames, each
    /// frame showing what falls inside the list (0.29 to 0.93 down). Placed, matched by name across
    /// frames, and put together top first, from a film down or a film up.
    @Test(.enabled(if: fullCatalog != nil)) func aFilmedListIsPutTogetherInItsOrder() throws {
        let full = try #require(fullCatalog)
        let rows = probed.filter { $0.2 >= 0.29 }
        // The rows `offset` higher, with what has gone above the list's top left out.
        func frame(_ offset: Double) -> [Word] {
            probedWords(rows.compactMap { row in
                let y = row.2 - offset
                return y >= 0.29 && y <= 0.93 ? (row.0, row.1, y) : nil
            })
        }
        let frames = [0.0, 0.3, 0.34].map(frame)
        let placed = frames.map { perksPlaced(in: $0, catalog: full) }
        // Where each perk stands: the middle of its lines.
        let first = try #require(placed.first?.first)
        #expect(first.perk.match.raw == "x1.25 Defense Absolute" && abs(first.y - 0.297) < 0.002)
        let anchors = placed.map { Dictionary($0.map { ($0.perk.match.name, $0.y) }, uniquingKeysWith: { a, _ in a }) }
        #expect(FilmCover.gap(anchors, minShared: 2, endSeen: true) == nil)
        let down = FilmCover.stitch(placed.map { (rows: $0.map(\.perk), moving: false) }, key: { $0.match.name })
        #expect(down.map { $0.match.perk?.index } == [14, 23, 7, 0, 5, 3, 41])
        // Filmed up from the end: the frames come in the other order, and are put back top first.
        let takenGoingUp = Array(placed.reversed())
        let up = FilmCover.stitch(takenGoingUp.reversed().map { (rows: $0.map(\.perk), moving: false) }, key: { $0.match.name })
        #expect(up.map { $0.match.perk?.index } == down.map { $0.match.perk?.index })
    }

    /// Each weapon's line is perk 11 and that weapon, and none is near enough another perk to be it.
    @Test(.enabled(if: fullCatalog != nil)) func everyUnlockLineOfTheSDKsIsItsWeapon() throws {
        let full = try #require(fullCatalog)
        // (Ten since game v30, with The Dome: TheTowerSDK 4.3.0.)
        #expect(full.unlocks.count == 10 && full.match("The Dome unlocked").unlock?.ultimateWeaponIndex == 9)
        for unlock in full.unlocks {
            let match = full.match(unlock.text)
            #expect(match.perk?.index == 11 && match.unlock == unlock, "\(unlock.text)")
        }
        #expect(full.match("No Perks Unlocked").perk == nil)
    }

    /// The Dome's own perk came with game v30 and into the SDK's catalog with 4.6.0. No list with it has been
    /// seen: the name is the game's files', and what is held is that no other perk is taken for it, nor it for one.
    @Test(.enabled(if: fullCatalog != nil)) func theDomesPerkIsItsOwnAndNoOthers() throws {
        let full = try #require(fullCatalog)
        let match = full.match("The Dome Cooldown -20%")
        #expect(match.perk?.index == 29 && match.perk?.pool == "ultimate_weapon" && match.distance == 0 && match.unlock == nil)
        for perk in full.perks { #expect(full.match(perk.name).perk?.index == perk.index, "\(perk.name)") }
    }

    @Test func thePerksOfAListAreNamedOnceEachInOrder() {
        let listed = perksListed(in: probedWords(), catalog: catalog)
        // (The test's part of the catalog has no Inner Mines or Interest.)
        #expect(listed.map { $0.match.perk?.index } == [14, 7, 0, 3, 41])
        // The two lines of the trade-off are one perk, kept as they were read.
        #expect(listed[4].match.raw == "x1.82 coins, but tower max health -70.0%")
        let twice = probedWords([("x1.20 Max Health", 0.43, 0.3), ("x1.15 Damage", 0.4, 0.39), ("x1.20 Max Health", 0.43, 0.48)])
        #expect(perksListed(in: twice, catalog: catalog).map { $0.match.perk?.index } == [0, 1])
    }

    /// A row cut off by the panel's edge gives its first line alone: it is still its perk.
    @Test func aTradeOffCutToItsFirstLineIsStillNamed() {
        let cut = probedWords([("x1.82 coins, but tower max health", 0.549, 0.9)])
        #expect(perksListed(in: cut, catalog: catalog).first?.match.perk?.index == 41)
    }

    // 2026-12-06, wave 1818: a frame of the filmed list began with the second and third lines of
    // the Ranged trade-off, and "damage x3" alone has the letters and the sign of "x1.15 Damage".
    // The Ranged perk was not named, and Damage was recorded as taken again.
    @Test func theWrappedEndOfATradeOffIsNoPerkOfItsOwn() {
        #expect(!PerkText("damage x3").opensWithNumber && PerkText("x1.15 Damage").opensWithNumber)
        #expect(catalog.match("damage x3").perk == nil)
        #expect(catalog.match("x1.25 Damage").perk?.index == 1)
        // A row's icon read as a letter before its number: still its perk.
        #expect(PerkText("c x1.82 coins, but tower max health").opensWithNumber)
        #expect(catalog.match("c x1.82 coins, but tower max health -70.0%").perk?.index == 41)
        let cut = probedWords([("reduced, but ranged enemies", 0.509, 0.304), ("damage x3", 0.385, 0.329), ("x1.74 max health", 0.432, 0.392)])
        #expect(perksListed(in: cut, catalog: catalog).map { $0.match.perk?.index } == [0])
        let whole = probedWords([("Ranged enemies attack distance", 0.529, 0.280)]) + cut
        #expect(perksListed(in: whole, catalog: catalog).map { $0.match.perk?.index } == [44, 0])
    }

    // 2026-12-15 14:12, wave 2554: the Boss health perk's icon and its second line came back as one
    // word, its box reaching from under the line to over the first one's head.
    @Test func aSecondLineInABoxAsTallAsItsIconIsStillItsPerks() throws {
        func word(_ text: String, _ across: ClosedRange<Double>, _ up: ClosedRange<Double>) -> Word {
            Word(text: text, box: CGRect(x: across.lowerBound, y: up.lowerBound, width: across.upperBound - across.lowerBound, height: up.upperBound - up.lowerBound))
        }
        let above = [word("Golden tower bonus x1.5", 0.31...0.66, 0.302...0.324), word("+1 wave on death wave", 0.31...0.64, 0.392...0.414)]
        let first = word("Boss health - 72.4%, but boss", 0.31...0.73, 0.130...0.156), second = word("Speed +50%", 0.18...0.48, 0.084...0.170)
        let boss = Perk(index: 48, pool: "trade_off", name: "Boss Health -70%, but Boss Speed +50%", maxLevel: 1)
        let own = PerkCatalog(perks: catalog.perks + [boss])
        let listed = perksListed(in: above + [first, second], catalog: own)
        #expect(listed.last?.match.perk == boss && listed.last?.match.raw == "Boss health - 72.4%, but boss Speed +50%", "\(listed.map(\.match.raw))")
        #expect(bossHealthKept(in: listed.map(\.match.raw)).map { abs($0 - 0.276) < 1e-9 } == true)
        // Its first line alone is no perk's name, and the row under it (0.09 down) is not its second line.
        #expect(perksListed(in: [first], catalog: own).isEmpty)
        let next = word("speed +50%", 0.31...0.46, 0.042...0.062)
        #expect(perksListed(in: [first, next], catalog: own).isEmpty)
    }

    /// The list is filmed for its rows' text alone: an icon in the picture is read into the line beside it.
    @Test func theFilmLeavesTheRowsIconsOut() {
        // The icons end at 0.295 across, the text begins at 0.312 and ends at 0.811.
        #expect(perkFilmKind.region.minX > 0.295 && perkFilmKind.region.minX < 0.31 && perkFilmKind.region.maxX > 0.815)
    }

    /// A battle never loses a perk: one read before and not now went unread, whatever was gained.
    @Test func aPerkGainedDoesNotHideOneMissed() {
        func list(_ rows: [(String, Double)]) -> [PerkListed] { perksListed(in: probedWords(rows.map { ($0.0, 0.45, $0.1) }), catalog: catalog) }
        let before = list([("x1.25 Defense Absolute", 0.30), ("Orbs +1", 0.39), ("x1.74 all coins bonuses", 0.48)])
        let now = list([("x1.20 Max Health", 0.30), ("x1.25 Defense Absolute", 0.39), ("Orbs +2", 0.48)])
        #expect(before.count == 3 && now.count == 3)
        #expect(perksMissing(from: now, known: before).map { $0.match.perk?.index } == [3])
        #expect(perksMissing(from: before, known: before).isEmpty && perksMissing(from: now, known: []).isEmpty)
        // Kept from before it is on the list, not new, and the event says it was not seen.
        let kept = perksMissing(from: now, known: before), read = PerkListRead(now + kept, after: before)
        #expect(read.new.map { $0.perk.match.perk?.index } == [0, 7])
        let fields = perksFields(read, wave: 1837, where: "battle", files: [], closedBy: "the panel's X", carried: kept)
        #expect(fields["distinct"] as? Int == 4 && fields["carried"] as? [String] == [kept[0].match.name])
        #expect(perksFields(read, wave: 1837, where: "battle", files: [], closedBy: "the panel's X")["carried"] == nil)
    }

    // The film reads the list up to just under its "Selected Perks" heading (0.767 up): a row of
    // three lines at the top of the list has its first line at 0.72 up.
    @Test func theFilmReadsTheTopRowWhole() {
        #expect(perkFilmKind.region.maxY > 0.73 && perkFilmKind.region.maxY < 0.767)
    }

    @Test func whatTheScreenAlreadySaidIsNotTheLists() {
        let listed = perksListed(in: probedWords(), catalog: catalog, ignoring: ["Orbs +2"])
        #expect(listed.map { $0.match.perk?.index } == [14, 0, 3, 41])
        #expect(perksListed(in: probedWords([("Wave 794", 0.61, 0.57), ("x5.0", 0.7, 0.5), ("+1 Defense Absolute", 0.71, 0.46)]), catalog: catalog).isEmpty)
        // With no catalog nothing is named.
        #expect(perksListed(in: probedWords(), catalog: PerkCatalog(perks: [])).isEmpty)
    }

    @Test func aReadSaysWhatIsNewSinceTheLast() {
        let before = perksListed(in: probedWords([("x1.25 Defense Absolute", 0.474, 0.297), ("Orbs +1", 0.366, 0.476), ("x1.74 all coins bonuses", 0.472, 0.747)]), catalog: catalog)
        let read = PerkListRead(perksListed(in: probedWords(), catalog: catalog), after: before)
        // Max Health and the trade-off were not there; Orbs was, with another value: taken again.
        #expect(read.new.map { $0.perk.match.perk?.index } == [7, 0, 41])
        #expect(read.new.map { $0.was } == ["Orbs +1", nil, nil])
        #expect(PerkListRead(before, after: before).new.isEmpty)
        // The same value read with a letter wrong is not new.
        let again = perksListed(in: probedWords([("x1.25 Defence Absolute", 0.474, 0.297)]), catalog: catalog)
        #expect(PerkListRead(again, after: before).new.isEmpty)
    }

    /// The panel is a pop-up the driver knows, told by its heading, with its X where the probe's picture has it.
    @Test func theListIsAKnownPopUpAndItsCloseIsWhereItWas() {
        let window = GameWindow(id: 1, bounds: CGRect(x: 100, y: 50, width: 600, height: 900), pid: 1)
        let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let seen = Look(window: window, image: context.makeImage()!, words: probedWords())
        #expect(seen.screen == .battle(modal: .none, popUp: "Perks"))
        let close = try! #require(seen.popUpClose)
        #expect(abs(close.x - (100 + 0.794 * 600)) < 1 && abs(close.y - (50 + 0.113 * 900)) < 1)
        // The GAME STATS box, with its PERKS button, is not the pop-up.
        let ended = probedWords([("GAME STATS", 0.5, 0.265), ("Wave 2397", 0.5, 0.315), ("MORE STATS", 0.37, 0.56), ("PERKS", 0.63, 0.56), ("RETRY", 0.33, 0.75), ("HOME", 0.67, 0.75)])
        #expect(classify(ended) == .battleEnded)
    }
}

@Suite struct PerkEventTests {
    /// 2026-12-15 12:27: a list read without its Boss health row took the perk's figure away, and
    /// every wave until the next good reading was marked incomplete.
    @Test func aListReadWithoutTheBossPerkDoesNotTakeItFromTheBattle() {
        let kept = bossHealthKept(in: ["Boss health - 72.4%, but boss speed +50%", "x1.60 Damage"], before: nil)
        #expect(kept.map { abs($0 - 0.276) < 1e-9 } == true)
        #expect(bossHealthKept(in: ["x1.60 Damage", "Bounce Shot +2"], before: kept) == kept)
        #expect(bossHealthKept(in: ["Boss health -73.0%, but boss speed +50%"], before: kept).map { abs($0 - 0.27) < 1e-9 } == true)
    }

    @Test func aPerkTakenIsOneLine() {
        let change = PerkBarChange(wave: 794, before: 792, next: 858, taken: 7, fromStart: true)
        var fields = change.fields
        fields["file"] = "perk-bar-2026-12-02T07-11-20-026.png"
        #expect(eventLine("perkBar", fields, at: "2026-12-02T07-11-20-026", title: "Tier7-Wave794")
            == #"{"at":"2026-12-02T07-11-20-026","before":792,"file":"perk-bar-2026-12-02T07-11-20-026.png","fromStart":true,"kind":"perkBar","next":858,"taken":7,"title":"Tier7-Wave794","wave":794}"#)
    }

    @Test func aReadOfTheListIsOneLine() throws {
        let before = perksListed(in: probedWords([("Orbs +1", 0.366, 0.476)]), catalog: catalog)
        let listed = perksListed(in: probedWords([("Orbs +2", 0.366, 0.476), ("x1.74 all coins bonuses", 0.472, 0.747)]), catalog: catalog)
        let read = PerkListRead(listed, after: before)
        let line = eventLine("perks", perksFields(read, wave: 303, where: "battle", files: ["perks-2026-12-02T06-15-53-631.png", "perks-2026-12-02T06-15-53-631-2.png"], pages: 2, closedBy: "the panel's X"),
                             at: "2026-12-02T06-15-53-631", title: "Tier7-Wave303")
        let object = try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
        #expect(object["kind"] as? String == "perks" && object["at"] as? String == "2026-12-02T06-15-53-631" && object["title"] as? String == "Tier7-Wave303")
        #expect(object["wave"] as? Int == 303 && object["distinct"] as? Int == 2 && object["where"] as? String == "battle" && object["pages"] as? Int == 2)
        #expect(object["file"] as? String == "perks-2026-12-02T06-15-53-631.png" && (object["files"] as? [String])?.count == 2)
        #expect(object["closedBy"] as? String == "the panel's X")
        let active = try #require(object["active"] as? [[String: Any]])
        #expect(active.count == 2)
        #expect(active[0]["perk"] as? String == "Orbs +1" && active[0]["index"] as? Int == 7 && active[0]["pool"] as? String == "standard")
        // The value the game showed is kept where it is not the catalog's.
        #expect(active[0]["raw"] as? String == "Orbs +2")
        #expect(active[1]["index"] as? Int == 3 && active[1]["raw"] as? String == "x1.74 all coins bonuses")
        let new = try #require(object["new"] as? [[String: Any]])
        #expect(new.count == 2 && new[0]["index"] as? Int == 7 && new[0]["was"] as? String == "Orbs +1" && new[1]["was"] == nil)
        // One screen has one file; a list that would not close says so.
        let one = perksFields(read, wave: nil, where: "GAME STATS", files: [], closedBy: nil)
        #expect(one["closed"] as? Bool == false && one["files"] == nil && one["file"] == nil)
    }

    /// With Auto Pick Perks off a perk that is earned waits: the bar says "New Perk" where its two
    /// numbers were (2026-12-04, wave 197 of a battle whose perk was due at 192).
    @Test func theBarSaysWhenAPerkWaitsToBePicked() {
        func bar(_ text: String, down: Double = 0.065) -> [Word] { [Word(text: text, box: CGRect(x: 0.42, y: 1 - down - 0.01, width: 0.16, height: 0.02))] }
        #expect(perkWaiting(in: bar("New Perk")) && perkWaiting(in: bar("NEW PERK")) && perkWaiting(in: bar("New Perk!")))
        #expect(!perkWaiting(in: bar("197 / 300")) && perkBar(in: bar("197 / 300")) == PerkBar(wave: 197, next: 300))
        #expect(perkBar(in: bar("New Perk")) == nil)
        // The same words elsewhere on the screen are not the bar.
        #expect(!perkWaiting(in: bar("New Perk", down: 0.5)))
        // What the dashboard says of it.
        #expect(gameEvent("perkWaiting", ["wave": 197])?.text == "✦ A perk waits to be picked: the bar says New Perk")
        #expect(gameEvent("perkChoice", ["wave": 197, "picked": 1, "waited": 42.3])?.text == "✦ 1 perk picked by the player after 42 s")
        #expect(gameEvent("perkChoice", ["wave": 197, "picked": 0, "waited": 300.0])?.kind == .warning)
    }

    /// The Perks panel with a perk to choose (2026-12-04): the perks on offer stand between the
    /// Auto Pick box and "Selected Perks", which they push down the panel. The tool took two
    /// perks that day: the X was placed from that heading and landed on a perk, and the perks on
    /// offer were read as perks already selected.
    @Test func withPerksOnOfferNothingButTheXIsClickedAndNoneIsRead() throws {
        func word(_ text: String, _ across: Double, _ down: Double) -> Word {
            let width = Double(text.count) * 0.011
            return Word(text: text, box: CGRect(x: across - width / 2, y: 1 - down - 0.009, width: width, height: 0.018))
        }
        let choice = [word("New Perk", 0.51, 0.065), word("Perks", 0.5, 0.111), word("Auto Pick Perks", 0.53, 0.168), word("Choose a New Perk", 0.5, 0.218),
                      word("Perk wave requirement -21.80%", 0.56, 0.285), word("Unlock Poison Swamp", 0.56, 0.482),
                      word("Free upgrade chance for all", 0.56, 0.568), word("+5.45%", 0.56, 0.594),
                      word("Selected Perks", 0.5, 0.652), word("No Perks Unlocked", 0.5, 0.716)]
        let window = GameWindow(id: 1, bounds: CGRect(x: 100, y: 50, width: 600, height: 900), pid: 1)
        let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let seen = Look(window: window, image: context.makeImage()!, words: choice)
        #expect(seen.popUp?.popUp.name == "Perks" && seen.perkChoiceOpen)
        // The X: on the title's line, 0.794 across. Not a tenth of the window above the heading, where a perk is.
        let close = try #require(seen.popUpClose)
        #expect(abs(close.x - (100 + 0.794 * 600)) < 1 && abs(close.y - (50 + 0.111 * 900)) < 1)
        // With no title to place it from there is no X at all.
        #expect(Look(window: window, image: context.makeImage()!, words: choice.filter { $0.text != "Perks" }).popUpClose == nil)
        // The perks on offer are not the battle's perks.
        let catalog = PerkCatalog(perks: [Perk(index: 10, pool: "standard", name: "Perk Wave Requirement -20.00%", maxLevel: 3), Perk(index: 30, pool: "ultimate_weapon", name: "Unlock Poison Swamp", maxLevel: 1)])
        #expect(perksListed(in: choice, catalog: catalog).isEmpty)
        // One picked: it stands under the heading, and is the only one read.
        let after = choice.filter { $0.text != "No Perks Unlocked" } + [word("Unlock Poison Swamp", 0.5, 0.716)]
        #expect(perksListed(in: after, catalog: catalog).map { $0.match.perk?.index } == [30])
        // The list as it is without a choice reads as before.
        let list = [word("Perks", 0.5, 0.111), word("Auto Pick Perks", 0.53, 0.168), word("Selected Perks", 0.5, 0.223), word("Unlock Poison Swamp", 0.5, 0.29)]
        #expect(perksListed(in: list, catalog: catalog).count == 1)
        let listed = Look(window: window, image: context.makeImage()!, words: list)
        #expect(!listed.perkChoiceOpen && abs((listed.popUpClose?.y ?? 0) - (50 + 0.111 * 900)) < 1)
    }

    /// The Auto Pick Perks box, left of its words: a green tick says the game takes the perks.
    @Test func whoTookAPerkIsReadFromTheAutoPickBox() throws {
        func panel(ticked: Bool) -> CGImage {
            let context = CGContext(data: nil, width: 400, height: 600, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.setFillColor(CGColor(red: 0.07, green: 0.07, blue: 0.2, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 400, height: 600))
            // The box's frame is white; the tick, when there is one, is green.
            context.setStrokeColor(CGColor(red: 0.9, green: 0.95, blue: 1, alpha: 1))
            context.stroke(CGRect(x: 120, y: 490, width: 20, height: 20))
            if ticked {
                context.setFillColor(CGColor(red: 0.45, green: 0.86, blue: 0.35, alpha: 1))
                context.fill(CGRect(x: 123, y: 493, width: 14, height: 14))
            }
            return context.makeImage()!
        }
        let words = [Word(text: "Perks", box: CGRect(x: 0.43, y: 0.88, width: 0.14, height: 0.03)), Word(text: "Auto Pick Perks", box: CGRect(x: 0.42, y: 0.822, width: 0.22, height: 0.02))]
        #expect(autoPickPerks(in: words, image: panel(ticked: true)) == true)
        #expect(autoPickPerks(in: words, image: panel(ticked: false)) == false)
        #expect(autoPickPerks(in: [words[0]], image: panel(ticked: true)) == nil)
        // And it is written with the list: on the event, and on each perk that is new.
        let catalog = PerkCatalog(perks: [Perk(index: 10, pool: "standard", name: "Perk Wave Requirement -20.00%", maxLevel: 3)])
        let listed = perksListed(in: [Word(text: "Perk wave requirement -21.80%", box: CGRect(x: 0.3, y: 0.7, width: 0.4, height: 0.02))], catalog: catalog)
        let read = PerkListRead(listed, after: [])
        let player = perksFields(read, wave: 193, where: "battle", files: [], closedBy: "the panel's X", autoPick: false)
        #expect(player["autoPick"] as? Bool == false && (player["new"] as? [[String: Any]])?.first?["by"] as? String == "player")
        let game = perksFields(read, wave: 193, where: "battle", files: [], closedBy: "the panel's X", autoPick: true)
        #expect((game["new"] as? [[String: Any]])?.first?["by"] as? String == "auto")
        #expect(gameEvent("perks", game)?.text == "✦ Perks: 1 kind listed; new: Perk wave requirement -21.80%, taken by the game")
        // A perk the tool watched the player pick is the player's, though the box is ticked by the time of the read.
        let watched = perksFields(read, wave: 193, where: "battle", files: [], closedBy: "the panel's X", autoPick: true, pickedByPlayer: true)
        #expect(watched["autoPick"] as? Bool == true && (watched["new"] as? [[String: Any]])?.first?["by"] as? String == "player")
        let unknown = perksFields(read, wave: 193, where: "battle", files: [], closedBy: "the panel's X")
        #expect(unknown["autoPick"] == nil && (unknown["new"] as? [[String: Any]])?.first?["by"] == nil)
    }

    @Test func theDashboardSaysAPerkAndItsCount() {
        let taken = gameEvent("perkBar", ["wave": 794, "before": 792, "next": 858, "taken": 7, "fromStart": true, "title": "Tier7-Wave794"])
        #expect(taken?.text == "✦ Perk 7 taken: the next comes at wave 858" && taken?.wave == 794)
        #expect(gameEvent("perkBar", ["wave": 1320, "next": 1403, "taken": 1, "fromStart": false])?.text == "✦ Perk (1 seen) taken: the next comes at wave 1403")
        // A battle met part way says where its bar stood, and counts no perk for it.
        #expect(gameEvent("perkBar", ["wave": 2417, "next": 2453, "taken": 0, "fromStart": false, "start": true])?.text == "✦ The battle was met part way: the next perk comes at wave 2453")
        let read = gameEvent("perks", ["wave": 303, "distinct": 3, "new": [["perk": "x1.15 All Coin Bonuses", "index": 3, "raw": "x1.74 all coins bonuses"]], "active": []])
        #expect(read?.text == "✦ Perks: 3 kinds listed; new: x1.74 all coins bonuses")
        #expect(gameEvent("perks", ["distinct": 0, "active": [], "new": []]) == nil)
    }

    @Test func thePerkOptionsAreTaken() throws {
        #expect(try parseOptions(["--perk-list"]).perkList)
        #expect(try !parseOptions(["--no-perk-list"]).perkList)
        #expect(try parseOptions(["--perks-probe"]).perksProbe)
        #expect(try parseOptions(["--perks-read", "a.png"]).perksRead == "a.png")
        #expect(throws: OptionError("--perk-list does not go with --no-stats")) { try parseOptions(["--no-stats", "--perk-list"]) }
    }
}

/// Against kept pictures, when TOWER_FIXTURES_ROOT names the folder of runs that has them (they
/// are a player's own game and are not in the repository).
@Suite struct SavedPerkBarTests {
    private static let root = ProcessInfo.processInfo.environment["TOWER_FIXTURES_ROOT"]
    /// The bar a kept picture shows; nil when the picture is not there (a folder of runs need not
    /// have every one: as the other suites of kept pictures, the test passes over it).
    private func bar(_ file: String) -> PerkBar?? {
        guard let root = Self.root, let image = loadImage("\(root)/\(file)") else { return nil }
        return .some(perkBar(in: image))
    }

    @Test(.enabled(if: root != nil)) func theBarIsReadFromKeptPictures() {
        let kept: [(file: String, bar: PerkBar)] = [
            // The bare battle screen; the modal on STATS with a notice over its title; the two numbers as two words.
            ("2026-12-02T17-50-39/peek-2026-12-02T21-42-26-684.png", PerkBar(wave: 1981, next: 1984)),
            ("2026-12-03T03-13-47/unknown-2026-12-03T04-47-16-176.png", PerkBar(wave: 806, next: 858)),
            ("2026-12-02T01-27-38/unknown-2026-12-02T02-13-26-879.png", PerkBar(wave: 406, next: 450)),
            ("2026-12-02T17-50-39/peek-2026-12-02T21-28-53-651.png", PerkBar(wave: 1859, next: 1901)),
            // A boss wave's "Boss Stats" bar under it, which a wider read was thrown by.
            ("2026-12-03T03-13-47/peek-2026-12-03T03-51-25-375.png", PerkBar(wave: 320, next: 450)),
            ("2026-12-02T01-27-38/peek-2026-12-02T05-20-24-441.png", PerkBar(wave: 2061, next: 2160)),
        ]
        for picture in kept {
            guard let read = bar(picture.file) else { continue }
            #expect(read == picture.bar, "\(picture.file)")
        }
    }

    /// The list of perks as --perks-probe kept it on 2026-12-03, read as the driver reads it.
    @Test(.enabled(if: root != nil && fullCatalog != nil)) func theListIsReadFromTheProbesPicture() throws {
        guard let root = Self.root, let image = loadImage("\(root)/_kept-from-worktrees/perk-capture-387494/perks-2026-12-03T19-50-22-746.png") else { return }
        let words = recognise(image)
        #expect(classify(words) == .battle(modal: .none, popUp: "Perks"))
        #expect(perksListed(in: words, catalog: try #require(fullCatalog)).map { $0.match.perk?.index } == [14, 23, 7, 0, 5, 3, 41])
    }
}

/// The catalog with "Unlock a Random Ultimate Weapon" and the perks the run of 2026-12-04 took.
private let catalogWithUnlock = PerkCatalog(perks: catalog.perks + [
    Perk(index: 6, pool: "standard", name: "Land Mine Damage x3.50", maxLevel: 5),
    Perk(index: 11, pool: "standard", name: "Unlock a Random Ultimate Weapon", maxLevel: 1),
    Perk(index: 26, pool: "ultimate_weapon", name: "Chrono Field Duration +5s", maxLevel: 1),
], unlocks: catalog.unlocks)

@Suite struct PerkUnlockTests {
    // The run of 2026-12-04: the list showed "Chrono Field unlocked" among eleven rows, and ten
    // were read (perks-2026-12-04T19-09-23-615-2.png). It is perk 11, written as what it unlocked:
    // a line of the SDK's (listPerkUnlockTexts), which perks.ts writes into the catalog.
    @Test func aWeaponUnlockedIsPerk11() {
        let match = catalogWithUnlock.match("Chrono Field unlocked")
        #expect(match.perk?.index == 11 && match.distance == 0)
        #expect(match.object["raw"] as? String == "Chrono Field unlocked")
        #expect(match.object["unlock"] as? String == "Chrono Field unlocked" && match.object["ultimateWeapon"] as? Int == 3)
        // Matched by its letters, as a perk's name is.
        let misread = catalogWithUnlock.match("Death Wave unIocked")
        #expect(misread.perk?.index == 11 && misread.unlock?.ultimateWeaponIndex == 2 && misread.distance == 1)
        // A weapon the catalog has no line for is not guessed at.
        #expect(catalogWithUnlock.match("Spotlight unlocked").perk == nil)
        // A perk's name is not an unlock.
        #expect(catalogWithUnlock.match("x1.15 Damage").unlock == nil)
        // Not the UW perk of the same weapon, and not a word alone.
        #expect(catalogWithUnlock.match("Chrono Field Duration +5s").perk?.index == 26)
        #expect(catalogWithUnlock.match("unlocked").perk == nil)
        // What the list says when it is empty.
        #expect(catalogWithUnlock.match("No Perks Unlocked").perk == nil)
        #expect(catalogWithUnlock.match("No Perk Unlocked").perk == nil)
        // Without perk 11 in the catalog it is nothing.
        #expect(catalog.match("Chrono Field unlocked").perk == nil)
    }

    @Test func theListReadsTheUnlockRow() {
        let listed = perksListed(in: words([("Selected Perks", 0.5, 0.78), ("Land Mine Damage x3.82", 0.5, 0.55),
                                            ("Chrono Field unlocked", 0.5, 0.40), ("x1.25 Cash Bonus", 0.5, 0.25)]),
                                 catalog: catalogWithUnlock)
        #expect(listed.map { $0.match.perk?.index } == [6, 11, 13])
    }
}

@Suite struct PerkReconcileTests {
    /// The picks the export of 2026-12-04 19:00 listed, at wave 1438: twelve at wave 1350.
    private let picks: [PerkPick] = [(193, 10), (300, 41), (450, 13), (600, 12), (750, 0), (900, 3), (1050, 9), (1200, 9),
                                     (1350, 10), (1350, 11), (1350, 6), (1350, 10), (1350, 0), (1350, 0), (1350, 3), (1350, 3),
                                     (1350, 3), (1350, 26), (1350, 3), (1350, 9), (1404, 24)].map { PerkPick(wave: $0.0, perk: $0.1) }

    // The bar counted 10 by then: one for each time its second number moved.
    @Test func theExportSaysWhatTheBarMissed() throws {
        let found = try #require(reconcilePerks(barTaken: 10, fromStart: true, picks: picks))
        #expect(found.barTaken == 10 && found.exportTaken == 21)
        #expect(found.crowded.map(\.wave) == [1350])
        #expect(found.crowded.first?.perks.count == 12)
        let text = found.text(catalogWithUnlock)
        #expect(text.hasPrefix("The game's export lists 21 perks taken; the bar counted 10. 12 at wave 1350 (Perk Wave Requirement -20.00% ×2, Unlock a Random Ultimate Weapon,"))
        #expect(text.contains("x1.15 All Coin Bonuses ×4"))
        let fields = found.fields(catalogWithUnlock)
        #expect(fields["export"] as? Int == 21 && fields["taken"] as? Int == 10)
        #expect((fields["crowded"] as? [[String: Any]])?.first?["wave"] as? Int == 1350)
    }

    @Test func nothingIsSaidWhenTheBarIsNotBehind() {
        // The bar has counted them all, or more (the export is older than its last read).
        #expect(reconcilePerks(barTaken: 21, fromStart: true, picks: picks) == nil)
        #expect(reconcilePerks(barTaken: 22, fromStart: true, picks: picks) == nil)
        // A battle met part way: the bar's count was never all of them.
        #expect(reconcilePerks(barTaken: 1, fromStart: false, picks: picks) == nil)
    }

    // The export is read before the bar has shown its new number twice: the perk is the bar's to count.
    @Test func aPerkTheBarIsAboutToCountIsNotCountedForIt() throws {
        let taken = [PerkPick(wave: 193, perk: 10), PerkPick(wave: 300, perk: 41)]
        #expect(reconcilePerks(barTaken: 1, fromStart: true, picks: taken, next: 300) == nil)
        // Once the bar has gone on, one it missed is said.
        #expect(reconcilePerks(barTaken: 1, fromStart: true, picks: taken, next: 450)?.exportTaken == 2)
        // The twelve at wave 1350 are, with the one after them counted.
        #expect(try #require(reconcilePerks(barTaken: 10, fromStart: true, picks: picks, next: 1458)).exportTaken == 21)
    }

    @Test func aChoiceLeftInPartIsOpenedAgainInTenMinutes() {
        let now = Date(timeIntervalSince1970: 0)
        #expect(perkChoiceAgain(picked: 0, waiting: true, at: now) == now.addingTimeInterval(600))
        #expect(perkChoiceAgain(picked: 1, waiting: true, at: now) == now.addingTimeInterval(600))
        #expect(perkChoiceAgain(picked: 2, waiting: false, at: now) == nil)
    }
}

// It reads through the recogniser in use, which other tests replace: it runs with them, one at a time.
extension SharedStateTests {
/// The list as the run of 2026-12-04 19:08 kept it at wave 1652, when TOWER_FIXTURES_ROOT names the runs.
@Suite struct SavedPerkListTests {
    private static let root = ProcessInfo.processInfo.environment["TOWER_FIXTURES_ROOT"]

    /// Its top row, "Orbs +1", the perk just taken, was read "Orbs +I" and named nothing: the perk
    /// was booked at the next read, 83 waves on.
    @Test(.enabled(if: root != nil)) func theTopOfTheListAt1652NamesTheOrb() throws {
        guard let root = Self.root, let image = loadImage("\(root)/2026-12-04T19-08-59/perks-2026-12-04T19-34-37-248.png") else { return }
        let listed = perksListed(in: recognise(image), catalog: catalog)
        #expect(listed.first?.match.perk?.index == 7)
        #expect(listed.contains { $0.match.perk?.index == 0 } && listed.contains { $0.match.perk?.index == 10 })
    }
}
}
