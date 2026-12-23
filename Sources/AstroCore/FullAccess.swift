import Foundation

/// With full access no question stands between a mistake and its result. Two rules take its place: a request to read something never does more than that,
/// and after a no or a second thought Astro asks, as it does without full access.
enum FullAccess {
    /// Seconds after the last word until a risky step may run. The AI hears that the user is done half a second before
    /// the sentence is really over, and its answer may be there already. "Send it to Sam … no, to Mia" needs that time.
    static let calm = 0.7

    private static func set(_ s: String) -> Set<String> { Set(s.split(whereSeparator: \.isWhitespace).map(String.init)) }

    private static let questions = set("""
        what what's whats what're what'll how how's why where where's who who's who'll whose whom when when's which is are am was were does did has had should
        isn't aren't wasn't didn't doesn't hasn't haven't don't any anything anyone anybody
        """)
    private static let reads = set("""
        read summarize summarise sum explain translate describe compare show find search look check see know hear learn understand list count
        analyze analyse review skim scan define recap proofread inspect view watch preview
        """)
    /// They bring up what is to be read, and do nothing else.
    private static let opens = set("open go scroll switch launch bring")
    private static let openers = set("""
        please hey astro okay ok now just so um uh oh hmm hm well actually and also then can could would will you i i'd want need to quickly kindly maybe first next finally alright ahead
        yes yeah yep sure no thanks thank sorry quick question let's lets
        bitte kannst könntest du mir peux tu me mi puedes por favor puoi per favore pode podes o kun je
        voudrais veux quiero quisiera quero gostaria vorrei voglio möchte wil ich ik
        """)
    /// Polite ways to begin an order. "Is it possible to cancel this" asks nothing.
    private static let polite = [["go", "ahead", "and"], ["go", "ahead"], ["i'd", "like", "to"], ["i", "would", "like", "to"], ["how", "about", "you"], ["why", "don't", "you"], ["is", "it", "possible", "to"], ["would", "you", "mind"], ["i", "have", "a", "question"], ["quick", "question"], ["don't", "forget", "to"]]
    /// How a request to read something begins in German, French, Spanish, Italian, Portuguese and Dutch. "Comment" is left out, it is an English order too.
    private static let otherReads = set("""
        lies lese erkläre erklär zeig zeige suche finde übersetze übersetz beschreibe vergleiche fasse fass wie warum wo wer wann welche welcher welches worum habe hat
        lis lire résume resume résumer explique expliquer montre montrer traduis traduire cherche trouve décris quel quelle quels quelles que qu'est c'est est-ce quoi pourquoi où qui quand combien
        lee léeme leeme lea leer leerme explica explicar explicarme explícame muestra muéstrame traduce busca encuentra qué cómo dónde quién cuándo cuál cuánto compara tengo hay
        leggi leggimi leggere leggermi riassumi spiega spiegami spiegare mostra mostrami traduci cerca trova cosa che perché dove chi quando quale quanto descrivi confronta ho
        enséñame enseñame mira fammi leg debería debo dovrei devo deveria leia lê ler resuma mostre mostrar traduza procure encontre como onde quem qual descreva tenho há lees lezen toon vertaal vat zoek vind wat hoe waarom waar wanneer welke beschrijf vergelijk heb
        """)
    private static let otherSees = set("ver voir savoir saber vedere sapere wissen sehen zien weten")
    /// The verb comes last after "kannst du".
    private static let otherEnds = set("vorlesen erklären zusammenfassen übersetzen beschreiben voorlezen samenvatten uitleggen vertalen")
    private static let otherJoins = set("und dann et puis y luego poi depois dan")
    /// How words for sending, buying, deleting and sharing begin in these languages.
    private static let otherActs = """
        schick sende lösch antwort kauf bestell buche teile entfern überweis bezahl sag schreib bestätig leere envoie envoy supprim répond achèt achet réserv partag paie écris écrire efface
        enví envia compre respónd borra elimina respond compra reserva comparte paga escribe dile cancela invia manda cancella rispond prenot condivid scriv apaga exclu compartilh escrev diga
        stuur verstuur verwijder beantwoord antwoord koop bestel boek betaal schrijf
        """.split(whereSeparator: \.isWhitespace).map(String.init)

    /// Verbs that send, buy, delete, share or press something. Next to them, `Safety` knows more.
    private static let acts = set("""
        execute empty clean clear like follow unfollow call apply upgrade quit kill close commit push merge deploy add save move text message email e-mail mail respond remind invite forward archive mark
        reserve cancel join ask press click tap hit rename drag enter upload download print schedule ring block mute leave register log tick grab comment react hide ping wish decline reject rsvp unsend wire
        star pin flag snooze throw wipe drop resume renew shoot return restart reboot shut venmo paypal zelle fire answer edit nuke bin chuck ditch sell tip refund thank congratulate apologize kick hang notify dm slack
        """).union(Safety.riskyWords)
    /// They act too, but "say it slowly" and "write me a summary" only want an answer.
    private static let mild = set("say fill change update complete finish write type select paste fix correct handle vote")
    /// They say almost nothing alone: "take a look", "make it quick", "turn this into bullet points". They need one of `deals`.
    private static let empty = set("hand take have give make get put do keep use go set run play start stop turn create choose pick copy report rate")
    private static let deals = set("""
        reservation booking order appointment ticket tickets call access uber lyft ride taxi cab calendar alarm timer reminder list cart basket payment bid offer trash bin checkout seat table room flight
        pack event meeting thumbs permission post private public taxes laundry rid care like off script command spam homework song music stars update
        """)
    /// "I want this gone", "get this sent"
    private static let finished = set("sent paid deleted removed booked ordered cancelled canceled submitted posted gone done signed shared")
    private static let amounts = set("a an some one two three four five six another more")
    /// With these around, a verb asks for an answer.
    private static let soft = set("""
        look read reread listen glance skim peek summary summaries recap rundown gist overview speed short shorter brief quick simple simpler sense idea clear clearer slower slowly louder loud aloud over top beginning
        there back going reading english plain words bullet bullets points easy easier version details highlights takeaways news latest deadline note notes question questions
        """)
    /// "And text messages", "and order number", "mail from Sam" are things.
    private static let things = set("message messages number numbers history status confirmation id details date page code price button summary time from about by of count office release recommendations address value")
    private static let names = set("text message email mail answer order post comment reply drop tip")
    private static let verbs = set("send delete remove erase unsubscribe unfollow buy forward transfer discard publish submit")
    /// "Show me the mail delete it": speech often comes without "and". "That" is left out: "the email that Sam sent".
    private static let objects = set("it this them him her everything all these those")
    /// In front of a verb these say who does it, or that it is only talked about.
    private static let subjects = set("to i we they you he she it i'll we'll he'll she'll they'll people who that which did does do should would will can could may might if when how a an the my your his her our their this last latest")
    private static let answers = set("highlights summary gist overview details info information answer version")
    /// Nobody ends a sentence with one of these.
    private static let dangling = subjects.union(questions).union(set("whether from with for in on of at about and or not be been being me says")).subtracting(set("it this that last latest do why how"))

    /// "What did Sam" goes on.
    private static let helpers = set("did does do is are was were has have should would will can could don't didn't doesn't what's")
    private static let starts = set("now please okay ok then actually yes yeah no just thanks alright go")

    /// `more` goes on with the last request: "what about Mia".
    private enum Sense { case order, reads, unclear, more }

    /// Whether the user gave no order. Then a page may be behind a step that sends, buys or deletes, and it is not done.
    /// `said` are their final words, never a half heard sentence, with "…" where they paused. `before` is the last request, for words that only go on with it: "what about Mia".
    /// What is not clearly an order counts as none. The step is refused then, and the AI tells the user to say it.
    static func onlyLooks(_ said: [String], before: String = "") -> Bool {
        var all: [Sense] = []
        // "Send it to Sam", "no, don't", "thanks": the order is gone until there is a new one.
        for words in said { all = takesBack(words) ? [.reads] : all + senses(words) }
        if all.contains(.order) { return false }
        return !all.contains(.more) || all.contains(.reads) || before.isEmpty || onlyLooks([before])
    }

    private static func takesBack(_ words: String) -> Bool {
        let w = words.lowercased().replacingOccurrences(of: "’", with: "'")
        func says(_ pattern: String) -> Bool { w.range(of: pattern, options: .regularExpression) != nil }
        let lead = #"((oh|wait|um|please|actually|sorry|no)\W+)*"#
        // At the end of what they said
        return says(#"(^|[.,;!?…]\s*|\bno\W+)"# + lead + #"(no|wait|hold on|never ?mind|forget (it|that|this)|(stop|don't|dont|do not)(\W+(do|send|delete|buy|post|share|pay|order|book|click|press|touch))?(\W+(it|that|this|them|any|anything))?)(\W+(yet|please|sorry|now))?\W*$"#)
            // "Actually just read it", but not "just tell me when it's done"
            || says("^" + lead + #"just (read|tell me what|show me|look|sum)\b"#)
    }

    // MARK: Second thoughts

    /// Next to these an order may be taken back. No list knows every way to say it, so the words only bring a question.
    private static let doubts = set("actually pause myself wrong mistake oops whoops damn scrap belay whoa stopp hmm hm nichts nada niente rien vergiss olvídalo déjalo dejalo laisse lascia deixa lass esquece arrête annule")
    private static let doubtful = ["hold off", "hold that", "hold it", "keep it", "quit it", "strike that", "disregard", "false alarm", "kidding", "joking", "take that back", "take it back", "changed my mind", "second thought", "let me", "let it be", "drop it", "kill it", "scratch that", "ignore that", "one sec", "give me a", "hold up", "forget about", "forget that", "forget this", "maybe later", "do it later", "laat maar"]
    /// "No rush" and "I can't wait" are none.
    private static let sure = #"\b(no (rush|hurry|worries|problem)|(don't|do not|dont) (forget|worry)|(can't|cannot|can not) wait|(i'm|we're|you're|he's|she's|it's|they're|is|are|am|was|were) not(?! sure)|(to|for) myself)\b"#
    /// "Cancel my subscription" is an order.
    private static let callsOff = set("cancel stop skip undo abort cancela cancella annule")
    private static let cheers = set("thanks thank you very much great cool good nice perfect fine awesome that's all it right sounds danke merci gracias grazie obrigado obrigada bedankt").union(starts)

    /// Behind an order, only what is understood goes without a question: a new plain order, another name, thanks, or the rest of a sentence.
    /// Lists of ways to say no always miss some, so these lists hold what is harmless. A word that is missing here costs a click, not a message.
    private static let kinds = set("""
        email emails mail mails message messages text texts post posts file files photo photos picture pictures image images video videos document documents doc docs page pages tweet thread conversation chat comment order orders item items
        app tab window event meeting invite invitation reminder note notes folder link letter form article draft report appointment account one ones list invoice bill ticket tickets request reservation flight room table card package song playlist
        contact number address screenshot pdf attachment spreadsheet slides presentation recording subscription trash bin button money cart thing things stuff downloads calendar notification notifications update reply channel group job site website link
        dollar dollars buck bucks euro euros pound pounds
        """)
    private static let pointers = set("it this that them these those all everything him her me us both")
    private static let articles = set("the my a an your his their our two three four five six seven eight nine ten twenty thirty forty fifty hundred some more another every last latest next first second")
    private static let links = set("to for with from at on in into about by of via through under using as")
    private static let whens = set("please now today tomorrow tonight again asap immediately too quickly right away morning afternoon evening noon thanks thank you okay ok")
    private static let smalls = set("off out up down back over")
    /// "In a bit", "for later": not now.
    private static let delays = set("bit sec second seconds moment minute minutes while later once")
    /// What follows is said to someone, so it can be anything.
    private static let tells = set("tell text say message type write comment email mail ask remind let wish congratulate thank dm ping note apologize notify whatsapp")
    private static let opensText = set("that which who saying says if whether where called named titled till older newer")
    /// "Send it" after an order is one more order. "Kill it" and "save it for later" may mean the order.
    private static let again = verbs.union(set("pay order book post share reply do confirm accept purchase approve answer email text message repost print"))

    /// Whether something is left over behind a complete order: "send this to Sam bad idea".
    /// It only knows English orders that begin with the verb. Dictated text has no end that can be told.
    private static func hasRest(_ part: [String]) -> Bool {
        let wish = part.count > 3 ? part.prefix(4).map { $0.lowercased() } : []
        let isWish = wish.starts(with: ["i'd", "like"])
        let p = Array(part.dropFirst(isWish ? 2 : 0).drop { openers.contains($0.lowercased()) }), low = p.map { $0.lowercased() }
        guard let verb = low.first, acts.contains(verb), !tells.contains(verb) else { return false }
        func at(_ i: Int) -> String { i < low.count ? low[i] : "" }
        /// Names are written with a capital letter.
        func isName(_ i: Int) -> Bool { i < p.count && (p[i].first!.isUppercase || p[i].first!.isNumber) && at(i) != "i" && !at(i).hasPrefix("i'") }
        func isCount(_ i: Int) -> Bool { articles.contains(at(i)) || at(i).hasSuffix("'s") || at(i).first?.isNumber == true }
        /// The end of the thing or person that begins there.
        func thing(_ start: Int) -> Int {
            var i = start
            while ["all", "both"].contains(at(i)), pointers.union(articles).contains(at(i + 1)) || at(i + 1) == "of" { i += at(i + 1) == "of" ? 2 : 1 }
            if pointers.contains(at(i)) { i += 1; while kinds.contains(at(i)) || isName(i) { i += 1 }; return i }
            if isCount(i) {
                while isCount(i) { i += 1 }
                if let known = (i..<min(i + 4, max(i + 4, low.count))).first(where: { kinds.contains(at($0)) }) { i = known + 1 } else { i = min(i + 2, low.count) }
            } else if i < low.count { i += 1 }
            while kinds.contains(at(i)) || isName(i) { i += 1 }
            return i
        }
        var i = 1
        if ["reply", "respond", "answer"].contains(verb), !links.contains(at(1)), at(1) == "that" || !pointers.union(articles).contains(at(1)) {
            guard ["yes", "no", "okay", "ok", "sure"].contains(at(1)) else { return false }
            i = 2
        } else {
            if smalls.contains(at(i)) { i += 1 }
            if !links.contains(at(i)) {
                let isPerson = !isCount(i) && !pointers.contains(at(i)) || ["him", "her", "me", "us", "them"].contains(at(i))
                i = thing(i)
                // "Send Sam the plan"
                if isPerson, isCount(i) || pointers.contains(at(i)) || kinds.contains(at(i)) { i = thing(i) }
            }
            if smalls.contains(at(i)) { i += 1 }
        }
        while i < low.count {
            // "The mail that came today", but not "that was for Mia"
            if low[i] == "that", ["was", "wasn't", "is", "isn't"].contains(at(i + 1)) { return true }
            if opensText.contains(low[i]) { return false }
            if links.contains(low[i]) {
                let end = thing(i + 1)
                if low[i..<min(end, low.count)].contains(where: delays.contains) { return true }
                i = max(end, i + 1)
            } else if whens.contains(low[i]) { i += 1 } else { return true }
        }
        return false
    }

    /// Whether the user may have taken an order back, or said something after it that no rule understands. "Text Mom … I'm late" is one too: nobody can tell it from "send it … I'll do it myself".
    /// It stays until there is a new, plain order.
    static func hasDoubt(_ said: [String]) -> Bool {
        var isOrdered = false, isDoubted = false, isOpen = false, needsMore = false
        for text in said.flatMap({ $0.replacingOccurrences(of: "’", with: "'").components(separatedBy: "…") }) {
            let all = Speech.words(text)
            guard !all.isEmpty else { continue }
            var words = all
            if !isOrdered, let i = words.firstIndex(where: { !openers.contains($0) }), callsOff.contains(words[i]), i + 1 < words.count, !objects.union(["that"]).contains(words[i + 1]) { words.remove(at: i) }
            let rest = words.joined(separator: " ").replacingOccurrences(of: sure, with: "", options: .regularExpression)
            // "Para" and "nu" also mean "for" and "now".
            let nos = ["para", "nu"].contains(all.last) ? rest : rest.split(separator: " ").filter { !["para", "nu"].contains($0) }.joined(separator: " ")
            let plain = Array(all.drop(while: starts.contains))
            if all.first == "no", isSwap(plain), !Speech.saysNo(plain.joined(separator: " ")), !plain.contains("wrong") { continue }
            let isNo = Speech.saysNo(nos) || !doubts.isDisjoint(with: Speech.words(rest)) || doubtful.contains(where: rest.contains) || ["um", "uh", "shoot"].contains(words.last)
            var isStrange = false, isNew = false
            // A comma ends a part as a pause does, only that names may follow: "to Sam, Mia and Ben".
            for (n, piece) in text.components(separatedBy: CharacterSet(charactersIn: ",.;:!?\n")).enumerated() {
                let raw = piece.split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init), own = raw.map { $0.lowercased() }
                guard !own.isEmpty else { continue }
                let found = senses(piece), first = own.first { !starts.contains($0) } ?? "", isAct = acts.contains(first) || isOtherAct(first)
                // "I wish I hadn't" is no order.
                let isTalk = isOrdered && first == "i" && set("want need would").isDisjoint(with: own)
                if found.contains(.order), !isTalk {
                    let takesOver = isOrdered && isAct && !again.contains(first) && !isOtherAct(first) && own.drop(while: { $0 != first }).dropFirst().first.map(pointers.contains) == true
                    if takesOver || raw.split(whereSeparator: { ["and", "then", "but", "plus"].contains($0.lowercased()) }).contains(where: { hasRest(Array($0)) }) { isStrange = true } else if isAct { isNew = true; isStrange = false }
                    isOrdered = true
                } else if isOrdered, !needsMore, !isHarmless(raw, found, isListed: n > 0) { isStrange = true }
                // "Send it to … my brother", "delete … this one": the first half needed more.
                let last = own.last!
                needsMore = dangling.contains(last) || last == "saying" || (own.count < 4 && !names.contains(last) && (acts.contains(last) || isOtherAct(last)))
            }
            // "Don't … send it" may be one sentence.
            if isNo || isStrange { isDoubted = true } else if isNew, !(isOpen && plain.count == all.count) { isDoubted = false }
            isOpen = ["don't", "dont", "not", "never", "nicht", "niet", "no", "non", "não", "pas"].contains(all.last)
        }
        return isDoubted
    }

    /// "To Mia", "the other one" say plainly what they want instead.
    private static func isSwap(_ plain: [String]) -> Bool {
        plain.count == 2 && plain[0] == "to" && !acts.union(objects).union(subjects).contains(plain[1]) || plain.count > 1 && plain.count < 5 && plain[0] == "the" && ["one", "ones"].contains(plain.last)
    }

    /// Words behind an order that take nothing back.
    private static func isHarmless(_ raw: [String], _ found: [Sense], isListed: Bool) -> Bool {
        let own = raw.map { $0.lowercased() }, text = own.joined(separator: " ").replacingOccurrences(of: sure, with: "", options: .regularExpression)
        let left = Speech.words(text), plain = Array(left.drop(while: starts.contains))
        if cheers.isSuperset(of: left) || isSwap(plain) || found == [.more] && plain.first.map({ !whens.contains($0) }) ?? true { return true }
        // "And Mia too"
        if left.count < 4, left.first == "and", left.count == 2 || left.last == "too" { return true }
        if isListed, zip(raw, own).allSatisfy({ $0.first!.isUppercase && !$1.hasPrefix("i'") && $1 != "i" || ["and", "too", "to"].contains($1) }) { return true }
        // "What time is it", but not "what am I doing"
        return found == [.reads] && ["what", "what's", "when", "when's", "who", "who's", "where", "where's"].contains(left.first) && set("i you we i'm you're this that have the").isDisjoint(with: left)
    }

    /// A pause may be in the middle of a sentence: "does this email ask me to … send money", "tell … me a joke". So the words are read without it.
    /// What comes after it only counts alone when it can hardly be the rest: "what did Sam say … delete it".
    private static func senses(_ text: String) -> [Sense] {
        let pieces = text.components(separatedBy: "…")
        let own = zip(pieces, pieces.dropFirst()).contains { before, piece in
            guard let last = parts(before).last, let end = last.last, let next = parts(piece).first, sense(next) == .order else { return false }
            if dangling.contains(end) || (last.count < 4 && !helpers.isDisjoint(with: last)) { return false }
            // "Read my email … send the plan to Sam", but not "find out how people … send the plan"
            if acts.contains(next[0]), next.count > 2, set("the my this that a an all").contains(next[1]), !["last", "latest"].contains(end), let first = last.first(where: { !openers.contains($0) }), reads.contains(first), questions.union(["if", "whether", "that"]).isDisjoint(with: last) { return true }
            return starts.contains(next[0]) || (acts.contains(next[0]) && objects.union(["yes", "no", "back", "saying"]).contains(next.dropFirst().first ?? ""))
        }
        return parts(pieces.joined(separator: " ")).map(sense) + (own ? [.order] : [])
    }

    /// Each request may have several parts: "read this and send it to Sam".
    private static func parts(_ text: String) -> [[String]] {
        var out: [[String]] = [], now: [String] = []
        var words: [String] = [], word = ""
        for c in text.lowercased().replacingOccurrences(of: "’", with: "'") {
            if c.isLetter || c.isNumber || (!word.isEmpty && (c == "'" || c == "-")) { word.append(c); continue }
            if !word.isEmpty { words.append(word); word = "" }
            if ".,;:!?…\n".contains(c) { words.append(".") }
        }
        words.append(word)
        let isOther = words.first.map { otherReads.contains(stem($0)) } ?? false
        for w in words where !w.isEmpty {
            if [".", "and", "then", "but", "plus"].contains(w) || otherJoins.contains(w) || (isOther && ["e", "en"].contains(w)) { out.append(now); now = [] } else { now.append(w) }
        }
        return (out + [now]).filter { !$0.isEmpty }
    }
    /// "Lis-moi", "peux-tu".
    private static func stem(_ w: String) -> String { String(w.prefix { $0 != "-" }) }

    private static func sense(_ part: [String]) -> Sense {
        var p = part[...], isYes = false, wants = false
        // "Should I delete this" in German, Dutch and French
        if [["soll", "ich"], ["sollte", "ich"], ["moet", "ik"], ["zal", "ik"], ["dois-je"], ["je", "dois"]].contains(where: { part.starts(with: $0) }) { return .reads }
        let agrees = !part.isEmpty && part.allSatisfy { ["yes", "yeah", "yep", "sure", "ok", "okay", "please", "astro"].contains($0) }
        func at(_ i: Int) -> String { p.dropFirst(i).first ?? "" }
        // "What about Mia", "how about the one from Mia"
        if ["what", "how"].contains(at(0)), at(1) == "about", at(2) != "you" { return .more }
        // "Can it", "will Sam": a question about something, not a wish to Astro.
        if ["can", "could", "will", "would"].contains(at(0)), !["you", "we", "astro", "please", "just"].contains(at(1)) { return .reads }
        while let w = p.first {
            if let phrase = polite.first(where: { p.starts(with: $0) }) {
                if phrase.starts(with: ["go", "ahead"]) { isYes = true }
                p.removeFirst(phrase.count)
            } else if openers.contains(w) || (w.contains("-") && openers.contains(stem(w))) {
                if ["want", "need"].contains(w) { wants = true }
                p.removeFirst()
            } else { break }
        }
        // "Go ahead" alone is a yes.
        guard let w = p.first else { return isYes ? .order : agrees ? .more : .unclear }
        if goesOn(Array(p)) || goesOn(part) { return .more }
        let isForMe = ["me", "us"].contains(at(1)), hasInline = inline(Array(p))
        func reading() -> Sense { hasInline ? .order : .reads }
        if wants, p.count < 6, !reads.contains(w), !finished.isDisjoint(with: p) { return .order }
        switch w {
        case let w where questions.contains(w): return .reads
        case "tell", "help": return isForMe ? reading() : .order
        // "Let me have a look": they do it themselves, or want to see it.
        case "let": return isForMe ? .reads : .order
        case "do", "have":
            if set("i we you they these those any").contains(at(1)) { return .reads }
            if w == "do", ["it", "this", "that"].contains(at(1)), p.count == 2 { return .order }
        case "check":
            if at(1) == "off" || (p.last == "off" && set("day days time week hours").isDisjoint(with: p) && questions.union(["if", "whether"]).isDisjoint(with: p)) || ["in", "out"].contains(at(2)) && (isForMe || p.count == 3 && !questions.contains(at(1))) { return .order }
            return at(1) == "out" && !["this", "that", "the", "these", "what", "how"].contains(at(2)) ? .order : reading()
        case "hit", "answer", "call": if isForMe || (w == "call" && at(1) == "out") { return w == "call" && amounts.contains(at(2)) ? .order : .unclear }
        case "resume" where ["", "my", "the", "it", "this"].contains(at(1)): return .order
        case "list" where ["it", "this"].contains(at(1)): return .order
        case "see" where at(1) == "to": return .order
        case "place" where p.contains("order") || p.contains("bid"): return .order
        case "run", "walk", "talk", "take": if isForMe, ["through", "over"].contains(at(2)) { return .reads }
        case "remind": if isForMe, ["what", "who", "where", "when", "how", "why", "which", "about", "if"].contains(at(2)) { return .reads }
        case "get": if isForMe, !answers.isDisjoint(with: p) { return .reads }
        case "go" where at(1) == "for" && at(2) == "it": return .order
        case "move": if ["on", "to", "back"].contains(at(1)) { return .unclear }
        case "mark" where p.contains("words"): return .unclear
        case "add" where at(1) == "up": return .unclear
        case "leave" where ["it", "that", "this", "them"].contains(at(1)) && ["", "unread", "as", "alone", "open", "be", "there", "where", "like", "unsent", "in"].contains(at(2)): return .unclear
        // French for "how"
        case "comment" where isOtherAct(at(1)) || ["ça", "je", "on", "tu", "fait", "faire", "est", "est-ce", "puis-je", "vais", "dois", "peut", "peut-on", "s'appelle"].contains(at(1)) || ["mon", "ma", "mes", "le", "la", "les", "un", "une", "ce", "cette"].contains(at(2)): return .reads
        case "text" where at(1) == "on", "comment" where at(1) == "on": return .unclear
        case "pay" where at(1) == "attention": return .unclear
        case "share" where at(1) == "your": return .unclear
        case "save" where isForMe: return .unclear
        case "hand" where at(1) == "in": return .order
        case "switch" where ["on", "off"].contains(at(1)): return .order
        // "Tell me" in German, French, Spanish and Italian
        case "sag", "sage", "dis", "dis-moi", "dime", "dimmi": if w.count > 4 || ["mir", "moi"].contains(at(1)) || w.hasPrefix("dim") { return .reads }
        case "sagen" where part.contains("mir"): return .reads
        case "get" where at(1) == "back" && at(2) == "to": return .order
        case "write": if at(1) == "back" { return .order }
        case "say": if p.last == "again" || ["it", "that", "this"].contains(at(1)) && p.count < 4 { return .unclear }
        default: break
        }
        if reads.contains(w) { return reading() }
        if opens.contains(w) {
            let risky = zip(p, p.dropFirst()).contains { Safety.riskyWords.contains($1) && ($0 == "to" || !subjects.contains($0)) }
            return risky ? .order : reading()
        }
        // "Je voudrais voir", "quiero ver", "fammi vedere"
        if !acts.contains(w), !isOtherAct(w), p.prefix(5).contains(where: otherSees.contains) { return .reads }
        if otherReads.contains(w) || otherReads.contains(stem(w)) || otherEnds.contains(p.last!) { return .reads }
        // "Confirm what time it starts", "say who it's from", "report back what you see"
        let wonders = questions.union(["if", "whether"])
        if acts.contains(w) || mild.contains(w) || empty.contains(w), wonders.contains(at(1)) || (["back", "out", "sure", "me", "us"].contains(at(1)) && wonders.contains(at(2))) { return .reads }
        // "Mail from Sam" is a thing, "unsubscribe from this" is not.
        let isNamed = things.contains(at(1)) && !(verbs.contains(w) && !["button", "date", "number", "price"].contains(at(1))) || (p.count == 1 && names.contains(w))
        let isShared = p.suffix(2).elementsEqual(["with", "me"]) || p.suffix(2).elementsEqual(["to", "me"]) && !soft.isDisjoint(with: p)
        if !isNamed, !isShared {
            if acts.contains(w) { return .order }
            if w.hasSuffix("ing"), [String(w.dropLast(3)), w.dropLast(3) + "e"].contains(where: acts.contains) { return .order }
            if w.hasSuffix("ly"), acts.contains(at(1)) { return .order }
        }
        if mild.contains(w), !empty.contains(w), !isForMe, w == "say" || soft.isDisjoint(with: p) { return .order }
        if empty.contains(w), soft.isDisjoint(with: p), wonders.isDisjoint(with: p) {
            if !deals.subtracting(w == "make" || w == "create" ? ["list"] : []).isDisjoint(with: p) || finished.contains(p.last!) { return .order }
            if w == "turn", ["in", "on"].contains(at(1)) { return .order }
            if w == "play", p.count == 2 || at(1) == "something" { return .order }
            if w == "report", ["it", "this", "them"].contains(at(1)), p.count == 2 { return .order }
            if w == "take", p.contains("out") || p.contains("down") { return .order }
            if w == "get", amounts.contains(isForMe ? at(2) : at(1)) { return .order }
        }
        if isOtherAct(w) || (!acts.contains(p.last!) && isOtherAct(p.last!)) { return .order }
        return hasInline ? .order : .unclear
    }

    /// "Go on", "the other one", "to Mia", "Mia too". Anything else is a request of its own: "take a look at this" says nothing about the last one.
    private static func goesOn(_ p: [String]) -> Bool {
        if ["go", "go on", "carry on", "continue", "keep going", "try again", "again", "do it again", "once more", "one more", "one more time", "same again", "the same", "do the same"].contains(p.joined(separator: " ")) { return true }
        if ["the same", "do the same", "same"].contains(where: { p.joined(separator: " ").hasPrefix($0 + " for ") || p.joined(separator: " ").hasPrefix($0 + " to ") }) { return true }
        return (p.count < 5 && ["the", "that", "this"].contains(p[0]) && ["one", "ones"].contains(p.last!)) || (p.count > 1 && p[0] == "the" && ["one", "ones"].contains(p[1]))
            || (p.count < 4 && p.count > 1 && ["to", "for", "with"].contains(p[0]) && !reads.contains(p[1]) && !opens.contains(p[1])) || (p.count == 2 && ["too", "instead"].contains(p[1]))
    }

    /// "Sender" and "reservation" only look like these verbs.
    private static func isOtherAct(_ w: String) -> Bool {
        !["sender", "senders", "exclusive"].contains(w) && !w.hasSuffix("tion") && !w.hasSuffix("tions") && !isPast(w) && otherActs.contains { w.hasPrefix($0) }
    }
    /// "Enviados", "supprimé", "eliminati", "respondió": what was done, not an order to do it.
    private static func isPast(_ w: String) -> Bool {
        w.count > 5 && ["ado", "ada", "ados", "adas", "ido", "ida", "idos", "idas", "ato", "ata", "ati", "uto", "uti", "ió", "eu", "ou", "é", "ée", "és", "ées", "llt", "hlt", "rnt", "erd", "urd"].contains(where: w.hasSuffix)
    }
    private static func inline(_ p: [String]) -> Bool {
        p.indices.dropFirst().contains { i in
            // "The one that says delete this"
            guard i + 1 < p.count, !subjects.contains(p[i - 1]), !["say", "says", "said", "saying", "called", "named", "titled", "labeled", "or"].contains(p[i - 1]) else { return false }
            return acts.contains(p[i]) && objects.contains(p[i + 1]) || p[i] == "tell" && !["me", "us"].contains(p[i + 1])
        }
    }
}
