import SpriteKit
import GameCore

/// Occasional remarks from the men, shown as speech bubbles over their unit (GraphicsOptions.chatter).
/// Decoration only: nothing here reads or changes the game's rules, dice or saves.
/// Every line is original; each army speaks its own language, with the English underneath if wanted.
enum ChatterMoment: String {
    case ordered, reluctant, officerOrder, fire, mgAfter, mortarAfter, losses, lastMan, wonClose, retreat
    case shellfire, wire, seesTank, tankOrdered, tankFire, tankBog, tankFree, idle
}

struct ChatterLine {
    let text: String
    let english: String?      // nil when the line is already English
    init(_ text: String, _ english: String? = nil) {
        self.text = text
        self.english = english
    }
}

enum ChatterLines {
    static func lines(_ nation: Nation, _ moment: ChatterMoment, year: Int) -> [ChatterLine] {
        var out = pool(nation)[moment] ?? []
        if nation == .canadian && moment == .idle {
            out += [ChatterLine("Colder than this back in Winnipeg."), ChatterLine("Any word from Halifax?"), ChatterLine("Long way from the prairies.")]
        }
        if nation.parent == .british && moment == .idle {
            out += year <= 1915 ? [ChatterLine("Home by Christmas, they said.")] : [ChatterLine("Which Christmas, did they say?")]
        }
        if nation == .german && moment == .idle && year >= 1917 { out.append(ChatterLine("Kaffee aus Eicheln.", "Coffee made of acorns.")) }
        if nation == .french && moment == .idle && year >= 1916 { out.append(ChatterLine("On les aura.", "We'll have them yet.")) }
        return out
    }

    static let british: [ChatterMoment: [ChatterLine]] = [
            .ordered: [ChatterLine("Right, lads, over we go."), ChatterLine("On your feet. Steady now."), ChatterLine("Fix bayonets."), ChatterLine("Keep your dressing. Walk, don't run.")],
            .reluctant: [ChatterLine("Why is it always us?"), ChatterLine("Third time this week."), ChatterLine("Someone's volunteered us again.")],
            .officerOrder: [ChatterLine("Follow me, and keep together."), ChatterLine("With me, the lot of you."), ChatterLine("Sergeant, bring them on.")],
            .fire: [ChatterLine("Give them five rounds rapid."), ChatterLine("Pick your man. Fire."), ChatterLine("Aim low, lads.")],
            .mgAfter: [ChatterLine("More belts! Bring up more belts!"), ChatterLine("She's boiling. Water, quick."), ChatterLine("Stoppage. Clear it.")],
            .mortarAfter: [ChatterLine("Short. Up fifty."), ChatterLine("Over. Down a touch."), ChatterLine("That's found them.")],
            .losses: [ChatterLine("Stretcher bearers!"), ChatterLine("Man down. Keep going."), ChatterLine("Close up. Close up.")],
            .lastMan: [ChatterLine("Just me, then."), ChatterLine("Is anyone else there?"), ChatterLine("Where's everyone got to?")],
            .wonClose: [ChatterLine("Trench is ours. Mind the step."), ChatterLine("Is this it? All that for this?"), ChatterLine("Hold what we've got.")],
            .retreat: [ChatterLine("Back! Back to the line!"), ChatterLine("Fall back. Bring the wounded."), ChatterLine("Too hot. Out of it.")],
            .shellfire: [ChatterLine("That one had my name on it."), ChatterLine("Heads down!"), ChatterLine("They've got the range.")],
            .wire: [ChatterLine("Wire's not cut, sir."), ChatterLine("Cutters! Who has the cutters?"), ChatterLine("Caught fast. Give us a hand.")],
            .seesTank: [ChatterLine("What in God's name is that?"), ChatterLine("It's a house, and it's moving."), ChatterLine("Rifles won't trouble that.")],
            .tankOrdered: [ChatterLine("Start her up."), ChatterLine("Driver, advance. Slowly."), ChatterLine("Can't see a thing in here.")],
            .tankFire: [ChatterLine("Gunner, traverse left."), ChatterLine("Six-pounder, fire."), ChatterLine("Hot as an oven in here.")],
            .tankBog: [ChatterLine("She's stuck fast. Everybody out and push."), ChatterLine("Bellied. Fetch the unditching beam."), ChatterLine("Tracks are just spinning.")],
            .tankFree: [ChatterLine("She's moving! Mind your feet."), ChatterLine("Out of it. Good girl."), ChatterLine("Back in the war, then.")],
            .idle: [ChatterLine("Anyone got a dry match?"), ChatterLine("Is that tea, or the trench?"), ChatterLine("My feet haven't been dry since Tuesday."),
                    ChatterLine("Quiet today. I don't like it."), ChatterLine("Letter from home. She's sold the piano."), ChatterLine("Rats the size of terriers."),
                    ChatterLine("Plum and apple again."), ChatterLine("Whose turn is it on the fire step?"), ChatterLine("Rum ration's late."),
                    ChatterLine("I had a clean shirt once."), ChatterLine("Sergeant says it's a quiet sector."), ChatterLine("Keep that brazier low.")],
    ]

    static let german: [ChatterMoment: [ChatterLine]] = [
            .ordered: [ChatterLine("Vorwärts!", "Forward!"), ChatterLine("Auf, marsch!", "Up, march!"), ChatterLine("Seitengewehr pflanzt auf!", "Fix bayonets!"), ChatterLine("Zusammenbleiben.", "Keep together.")],
            .reluctant: [ChatterLine("Schon wieder wir.", "Us again."), ChatterLine("Immer die Dritte.", "Always Third Company."), ChatterLine("Wer hat uns gemeldet?", "Who put our names down?")],
            .officerOrder: [ChatterLine("Mir nach!", "Follow me!"), ChatterLine("Alles hört auf mein Kommando.", "All on my command."), ChatterLine("Feldwebel, nachrücken.", "Sergeant, bring them up.")],
            .fire: [ChatterLine("Feuer frei!", "Fire at will!"), ChatterLine("Ruhig zielen.", "Aim steady."), ChatterLine("Tief halten.", "Aim low.")],
            .mgAfter: [ChatterLine("Munition!", "Ammunition!"), ChatterLine("Kühlwasser, schnell.", "Cooling water, quick."), ChatterLine("Hemmung!", "Stoppage!")],
            .mortarAfter: [ChatterLine("Zu kurz. Fünfzig mehr.", "Short. Fifty more."), ChatterLine("Zu weit. Etwas zurück.", "Over. Back a little."), ChatterLine("Sitzt.", "On target.")],
            .losses: [ChatterLine("Sanitäter!", "Medic!"), ChatterLine("Mann getroffen. Weiter.", "Man hit. Carry on."), ChatterLine("Aufschließen.", "Close up.")],
            .lastMan: [ChatterLine("Ich bin der Letzte.", "I'm the last."), ChatterLine("Ist noch jemand da?", "Is anyone still there?"), ChatterLine("Wo sind die anderen?", "Where are the others?")],
            .wonClose: [ChatterLine("Graben genommen.", "Trench taken."), ChatterLine("Stellung halten.", "Hold the position."), ChatterLine("Dafür das alles?", "All that for this?")],
            .retreat: [ChatterLine("Zurück!", "Back!"), ChatterLine("Verwundete mitnehmen.", "Bring the wounded."), ChatterLine("Hier ist nichts zu halten.", "Nothing to hold here.")],
            .shellfire: [ChatterLine("Volle Deckung!", "Take cover!"), ChatterLine("Die haben sich eingeschossen.", "They have the range."), ChatterLine("Der war knapp.", "That was close.")],
            .wire: [ChatterLine("Der Draht hält.", "The wire holds."), ChatterLine("Drahtschere her!", "Wire cutters here!"), ChatterLine("Ich hänge fest.", "I'm caught.")],
            .seesTank: [ChatterLine("Panzer! Panzer!", "Tanks! Tanks!"), ChatterLine("Was ist das für ein Ungetüm?", "What monster is that?"), ChatterLine("Gewehre helfen da nicht.", "Rifles are no use on that.")],
            .tankOrdered: [ChatterLine("Motor an.", "Start the engine."), ChatterLine("Fahrer, langsam vor.", "Driver, slow ahead."), ChatterLine("Achtzehn Mann und keine Luft.", "Eighteen men and no air.")],
            .tankFire: [ChatterLine("Geschütz, Feuer!", "Gun, fire!"), ChatterLine("Ziel links.", "Target left."), ChatterLine("Heiß wie im Backofen.", "Hot as an oven.")],
            .tankBog: [ChatterLine("Wir sitzen fest.", "We're stuck."), ChatterLine("Alle raus und schieben.", "Everyone out and push."), ChatterLine("Die Ketten drehen durch.", "The tracks are spinning.")],
            .tankFree: [ChatterLine("Er läuft wieder.", "She runs again."), ChatterLine("Wir sind frei.", "We're free."), ChatterLine("Weiter geht's.", "On we go.")],
            .idle: [ChatterLine("Hat jemand Feuer?", "Got a light?"), ChatterLine("Wieder Steckrüben.", "Turnips again."), ChatterLine("Dieser Schlamm.", "This mud."),
                    ChatterLine("Zu ruhig heute.", "Too quiet today."), ChatterLine("Post von zu Hause.", "Post from home."), ChatterLine("Ratten, groß wie Katzen.", "Rats as big as cats."),
                    ChatterLine("Meine Stiefel sind durch.", "My boots are worn through."), ChatterLine("Wer hat Wache?", "Who has the watch?"), ChatterLine("Der Kaffee ist kalt.", "The coffee is cold."),
                    ChatterLine("Seit Montag nicht geschlafen.", "No sleep since Monday."), ChatterLine("Ruhiger Abschnitt, sagen sie.", "A quiet sector, they say."), ChatterLine("Feuer klein halten.", "Keep the fire low.")],
    ]

    static let french: [ChatterMoment: [ChatterLine]] = [
            .ordered: [ChatterLine("En avant!", "Forward!"), ChatterLine("Debout, les gars.", "On your feet, lads."), ChatterLine("Baïonnette au canon!", "Fix bayonets!"), ChatterLine("Restez groupés.", "Keep together.")],
            .reluctant: [ChatterLine("Encore nous.", "Us again."), ChatterLine("Toujours la troisième.", "Always Third Company."), ChatterLine("Qui nous a désignés?", "Who picked us?")],
            .officerOrder: [ChatterLine("Suivez-moi!", "Follow me!"), ChatterLine("À mon commandement.", "On my command."), ChatterLine("Sergent, faites suivre.", "Sergeant, bring them on.")],
            .fire: [ChatterLine("Feu à volonté!", "Fire at will!"), ChatterLine("Visez bas.", "Aim low."), ChatterLine("Chacun son homme.", "Each pick your man.")],
            .mgAfter: [ChatterLine("Des bandes, vite!", "Belts, quick!"), ChatterLine("Elle chauffe. De l'eau!", "She's overheating. Water!"), ChatterLine("Enrayée!", "Jammed!")],
            .mortarAfter: [ChatterLine("Trop court. Cinquante de plus.", "Too short. Fifty more."), ChatterLine("Trop long. Un peu moins.", "Over. A little less."), ChatterLine("En plein dedans.", "Right on them.")],
            .losses: [ChatterLine("Brancardiers!", "Stretcher bearers!"), ChatterLine("Un homme à terre. On continue.", "Man down. Carry on."), ChatterLine("Serrez les rangs.", "Close ranks.")],
            .lastMan: [ChatterLine("Il ne reste que moi.", "Only I am left."), ChatterLine("Y a quelqu'un?", "Anyone there?"), ChatterLine("Où sont les autres?", "Where are the others?")],
            .wonClose: [ChatterLine("La tranchée est à nous.", "The trench is ours."), ChatterLine("On tient. On ne lâche rien.", "We hold. Give up nothing."), ChatterLine("Tout ça pour ça?", "All that for this?")],
            .retreat: [ChatterLine("Repliez-vous!", "Fall back!"), ChatterLine("Ramenez les blessés.", "Bring the wounded."), ChatterLine("Ça chauffe trop ici.", "Too hot here.")],
            .shellfire: [ChatterLine("À couvert!", "Take cover!"), ChatterLine("Ils ont réglé leur tir.", "They have the range."), ChatterLine("Celui-là était pour moi.", "That one was meant for me.")],
            .wire: [ChatterLine("Les barbelés tiennent.", "The wire holds."), ChatterLine("Les cisailles, vite!", "The cutters, quick!"), ChatterLine("Je suis accroché.", "I'm caught.")],
            .seesTank: [ChatterLine("Des chars!", "Tanks!"), ChatterLine("C'est quoi, cette bête?", "What is that beast?"), ChatterLine("Les fusils n'y feront rien.", "Rifles will do nothing to that.")],
            .tankOrdered: [ChatterLine("Moteur en route.", "Engine on."), ChatterLine("Chauffeur, en avant, doucement.", "Driver, forward, gently."), ChatterLine("On n'y voit rien là-dedans.", "Can't see a thing in here.")],
            .tankFire: [ChatterLine("Pièce, feu!", "Gun, fire!"), ChatterLine("Objectif à gauche.", "Target left."), ChatterLine("Un vrai four.", "A proper oven.")],
            .tankBog: [ChatterLine("On est embourbés.", "We're bogged."), ChatterLine("Tout le monde dehors, on pousse.", "Everyone out, we push."), ChatterLine("Les chenilles patinent.", "The tracks are slipping.")],
            .tankFree: [ChatterLine("Ça repart!", "She's off again!"), ChatterLine("On est sortis.", "We're out."), ChatterLine("En route.", "On our way.")],
            .idle: [ChatterLine("Quelqu'un a du feu?", "Got a light?"), ChatterLine("Encore du singe.", "Tinned beef again."), ChatterLine("Cette boue.", "This mud."),
                    ChatterLine("Trop calme, ça.", "Too quiet, this."), ChatterLine("Une lettre de la maison.", "A letter from home."), ChatterLine("Des rats gros comme des chats.", "Rats as big as cats."),
                    ChatterLine("Le pinard est en retard.", "The wine ration is late."), ChatterLine("Qui est de garde?", "Who's on watch?"), ChatterLine("Mes godillots prennent l'eau.", "My boots let in water."),
                    ChatterLine("Pas dormi depuis lundi.", "No sleep since Monday."), ChatterLine("Secteur calme, qu'ils disent.", "A quiet sector, they say."), ChatterLine("Le jus est froid.", "The coffee is cold.")],
    ]

    static func pool(_ nation: Nation) -> [ChatterMoment: [ChatterLine]] {
        switch nation {
        case .british, .canadian: return british
        case .german: return german
        case .french: return french
        }
    }
}

/// Decides when someone speaks, and never lets them say the same thing twice in a battle.
final class ChatterDirector {
    private var used: Set<String> = []
    private var lastShown: TimeInterval = 0
    private var tankSeenBy: Set<Side> = []

    /// English under foreign lines (gear menu → Graphics).
    static var translate: Bool {
        get { UserDefaults.standard.object(forKey: "chatter.translate") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "chatter.translate") }
    }

    func reset() {
        used = []
        lastShown = 0
        tankSeenBy = []
    }

    /// Seconds since anything was said.
    var quietFor: TimeInterval { CACurrentMediaTime() - lastShown }

    /// A line for this moment that has not been used yet (nil when the pool is spent or the gap is too short).
    /// `urgent` remarks (a tank bogging, the last man standing) need a shorter gap than routine ones.
    func line(for moment: ChatterMoment, nation: Nation, urgent: Bool) -> ChatterLine? {
        guard GraphicsOptions.chatter else { return nil }
        guard quietFor > (urgent ? 5 : 13) else { return nil }
        let pool = ChatterLines.lines(nation, moment, year: Palette.groundYear).filter { !used.contains(nation.rawValue + $0.text) }
        guard let pick = pool.randomElement() else { return nil }
        used.insert(nation.rawValue + pick.text)
        lastShown = CACurrentMediaTime()
        return pick
    }

    func firstSightOfTank(by side: Side) -> Bool {
        tankSeenBy.insert(side).inserted
    }
}

enum ChatterArt {
    /// A parchment speech bubble with its tail at the origin, pointing down at the speaker.
    static func bubble(_ line: ChatterLine) -> SKNode {
        let n = SKNode()
        let main = SKLabelNode(fontNamed: "Georgia-Bold")
        main.text = line.text
        main.fontSize = 12
        main.fontColor = SKColor(red: 0.12, green: 0.10, blue: 0.07, alpha: 1)
        main.verticalAlignmentMode = .center
        main.horizontalAlignmentMode = .center
        var sub: SKLabelNode?
        if let e = line.english, ChatterDirector.translate {
            let s = SKLabelNode(fontNamed: "Georgia-Italic")
            s.text = e
            s.fontSize = 9.5
            s.fontColor = SKColor(red: 0.30, green: 0.26, blue: 0.20, alpha: 1)
            s.verticalAlignmentMode = .center
            s.horizontalAlignmentMode = .center
            sub = s
        }
        let width = max(main.frame.width, sub?.frame.width ?? 0) + 20
        let height: CGFloat = sub == nil ? 24 : 38
        let tail: CGFloat = 9
        let body = CGRect(x: -width / 2, y: tail, width: width, height: height)
        let path = CGMutablePath()
        path.addRoundedRect(in: body, cornerWidth: 8, cornerHeight: 8)
        path.move(to: CGPoint(x: -6, y: tail + 0.5))
        path.addLine(to: CGPoint(x: 0, y: 0))
        path.addLine(to: CGPoint(x: 6, y: tail + 0.5))
        path.closeSubpath()
        let shade = SKShapeNode(path: path)
        shade.fillColor = SKColor(white: 0, alpha: 0.35)
        shade.strokeColor = .clear
        shade.position = CGPoint(x: 2, y: -2)
        n.addChild(shade)
        let plate = SKShapeNode(path: path)
        plate.fillColor = SKColor(red: 0.96, green: 0.92, blue: 0.79, alpha: 0.97)
        plate.strokeColor = SKColor(red: 0.20, green: 0.16, blue: 0.10, alpha: 0.9)
        plate.lineWidth = 1.2
        plate.lineJoin = .round
        n.addChild(plate)
        main.position = CGPoint(x: 0, y: tail + (sub == nil ? height / 2 : height - 13))
        main.zPosition = 1
        n.addChild(main)
        if let s = sub {
            s.position = CGPoint(x: 0, y: tail + 11)
            s.zPosition = 1
            n.addChild(s)
        }
        return n
    }
}
