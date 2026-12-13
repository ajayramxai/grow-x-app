import SwiftUI

// The author's weekly plan (Dec 2026); edit this file for your own: a different day for
// Mon/Tue, Wed, Thu/Fri, Sat and Sun. Times are minutes after midnight (360 = 6:00 AM).
// Kinds follow the PDF legend: outreach, client, brand, pages, fitness, learn, plus rest for
// meals, breaks and time off.

struct RoutineBlock {
    let id: String
    let s: Int
    let e: Int
    let t: String
    let d: String
    let k: String
    /// Notification title; nil = "Time for <t>".
    var ping: String? = nil
    var pingTitle: String { ping ?? "Time for \(t)" }
}

/// The blocks of a plan day, by its weekday (the day runs 4 AM to 4 AM, so after midnight is still that day).
func dayBlocks(_ dayKey: String) -> [RoutineBlock] {
    switch Dates.weekday(dayKey) {
    case 0: return WeekPlan.sunday
    case 3: return WeekPlan.wednesday
    case 6: return WeekPlan.saturday
    case 4: return WeekPlan.thursday
    default: return WeekPlan.workday          // Mon, Tue, Fri
    }
}

/// Day start (first block) and end (lights out) of a plan day, before any shift.
func dayBounds(_ dayKey: String) -> (start: Int, end: Int) {
    let b = dayBlocks(dayKey)
    return (b.first?.s ?? 360, b.last?.e ?? 1380)
}

enum WeekPlan {
    // Pieces shared by several days
    static let freshUp = RoutineBlock(id: "fresh", s: 360, e: 420, t: "Fresh up",
                                      d: "Stretch, first meal at 6:30: milk, banana, dates, nuts", k: "rest")
    static let walk = RoutineBlock(id: "walk", s: 360, e: 420, t: "Walk",
                                   d: "Then first meal at 6:30: milk, banana, dates, nuts", k: "fitness")
    static let outreach = RoutineBlock(id: "outreach", s: 420, e: 540, t: "Client outreach",
                                       d: "Reach 30–50 people. DMs first, then follow-ups. Write emails now, schedule them for 7:30 PM (9 AM New York).",
                                       k: "outreach")
    static let breakfast = RoutineBlock(id: "bfast", s: 540, e: 570, t: "Breakfast",
                                        d: "Oats, milk, peanut butter, whey · 700 kcal, 40 g protein", k: "rest")
    static let client1 = RoutineBlock(id: "client1", s: 570, e: 840, t: "Client work 1",
                                      d: "Hardest edit first. Phone in another room.", k: "client")
    static let lunch = RoutineBlock(id: "lunch", s: 840, e: 900, t: "Lunch and rest",
                                    d: "Rice, dal, soya chunks, curd · 700 kcal, 32 g protein", k: "rest")
    static let client2 = RoutineBlock(id: "client2", s: 900, e: 1020, t: "Client work 2",
                                      d: "Light day? Make prospect samples and send follow-ups.", k: "client")
    static let gym = RoutineBlock(id: "gym", s: 1020, e: 1140, t: "Gym and free time",
                                  d: "5:00 snack (banana, peanut butter toast), 5:30 strength training, then free until 7:00",
                                  k: "fitness", ping: "Time for the gym")
    static let learn = RoutineBlock(id: "learn", s: 1140, e: 1200, t: "Learn", d: "AI or marketing skill", k: "learn")
    static let creative = RoutineBlock(id: "create", s: 1200, e: 1260, t: "Creative hour", d: "Build or try anything", k: "learn")
    static let dinner = RoutineBlock(id: "dinner", s: 1260, e: 1320, t: "Dinner and screen time",
                                     d: "Paneer, roti, sabzi. 1 episode, then 30 minutes of social media. Phone down at 10:00.",
                                     k: "rest", ping: "Dinner and screen time")
    static let replies = RoutineBlock(id: "replies", s: 1320, e: 1350, t: "Client and lead replies",
                                      d: "Answer clients and leads, then phone down", k: "client")
    static let windDown = RoutineBlock(id: "wind", s: 1320, e: 1350, t: "Wind down", d: "Get ready for bed", k: "rest")
    static let read = RoutineBlock(id: "read", s: 1350, e: 1380, t: "Read 10 pages", d: "Then sleep at 11:00", k: "rest",
                                   ping: "Read 10 pages, then sleep at 11")

    /// Monday, Tuesday, Friday.
    static let workday: [RoutineBlock] = [
        freshUp, outreach, breakfast, client1, lunch, client2, gym, learn, creative, dinner, replies, read,
    ]

    /// Thursday: same as a workday; 8 PM is also the backup slot for unfinished scripts.
    static let thursday: [RoutineBlock] = workday.map { b in
        b.id == "create"
            ? RoutineBlock(id: b.id, s: b.s, e: b.e, t: b.t, d: "Build or try anything. Scripts not done? Finish them now (backup slot).", k: b.k)
            : b
    }

    static let wednesday: [RoutineBlock] = [
        walk, outreach, breakfast, client1, lunch,
        RoutineBlock(id: "research", s: 900, e: 1020, t: "Research", d: "4 topics and hooks for personal brand", k: "brand"),
        RoutineBlock(id: "free", s: 1020, e: 1140, t: "Free time", d: "Snack at 5:00: banana, peanut butter toast", k: "rest",
                     ping: "Free time. Snack at 5:00"),
        RoutineBlock(id: "scripts", s: 1140, e: 1260, t: "Write scripts", d: "For 4 brand videos", k: "brand"),
        dinner, replies, read,
    ]

    static let saturday: [RoutineBlock] = [
        freshUp, outreach, breakfast,
        RoutineBlock(id: "record", s: 570, e: 660, t: "Record", d: "4 talking-head videos", k: "brand"),
        RoutineBlock(id: "edit", s: 660, e: 840, t: "Edit", d: "Cut all 4 videos", k: "brand"),
        lunch,
        RoutineBlock(id: "finish", s: 900, e: 1020, t: "Finish", d: "Final edits, captions, schedule posts", k: "brand"),
        gym,
        RoutineBlock(id: "eveoff", s: 1140, e: 1260, t: "Evening off", d: "No work tonight", k: "rest",
                     ping: "Evening off. No work tonight"),
        dinner, windDown, read,
    ]

    static let sunday: [RoutineBlock] = [
        walk,
        RoutineBlock(id: "pages1", s: 420, e: 540, t: "Make page videos", d: "Different Century, 10x Achievers", k: "pages"),
        breakfast,
        RoutineBlock(id: "pages2", s: 570, e: 690, t: "Make page videos", d: "AI page, client page", k: "pages"),
        RoutineBlock(id: "sched", s: 690, e: 840, t: "Schedule pages", d: "Review the full week", k: "pages"),
        lunch,
        RoutineBlock(id: "off", s: 900, e: 1230, t: "Off", d: "No work. Meal prep, family, rest.", k: "rest",
                     ping: "Work's done. Off until 8:30"),
        RoutineBlock(id: "review", s: 1230, e: 1260, t: "Weekly review", d: "Look back at the week, set up the next one", k: "learn",
                     ping: "Time for your weekly review"),
        dinner, windDown, read,
    ]
}

/// Legend names and colours (the PDF's colours, adjusted for the dark app).
let BLOCK_KINDS: [(k: String, name: String)] = [
    ("outreach", "Outreach"), ("client", "Client work"), ("brand", "Personal brand"), ("pages", "Pages"),
    ("fitness", "Fitness"), ("learn", "Learn and create"), ("rest", "Meals and rest"),
]

func blockColor(_ k: String) -> Color {
    switch k {
    case "outreach": return T.accent
    case "client": return Color(hex: 0xCFCBBE)
    case "brand": return T.brand
    case "pages": return Color(hex: 0xB59CFF)
    case "fitness": return T.good
    case "learn": return T.grow
    default: return T.dim
    }
}

/// The focus category (FLOW_FCAT id) a block's "Start focus" should use; nil for meals, rest and fitness.
func focusCategory(for block: RoutineBlock) -> String? {
    switch block.k {
    case "client", "outreach": return "work"
    case "brand", "pages": return "brand"
    case "learn": return block.id == "create" ? "build" : "skill"
    default: return nil
    }
}
