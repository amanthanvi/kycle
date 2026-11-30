#if DEBUG
import Foundation

/// The window set of `--bench-scene=demo`: a working day made to be looked at, for the screenshots and
/// recordings of the press kit (`scripts/press/`). The apps, titles and pictures are fictional and drawn in
/// code (`DemoSceneArt`), so no real app's icon or name and nothing from the Mac it runs on can appear.
/// See `DemoSceneSpecs.md`.
enum DemoScene {
    enum Icon: CaseIterable {
        case browser, editor, chat, ledger, gallery, shell, planner, lists
    }

    /// What a window's picture shows.
    enum Art: CaseIterable {
        case code, readme, wiki, recipe, chat, chatDark, spreadsheet, photo, album, terminal, calendar, notes
    }

    struct App: Equatable {
        let name: String
        let icon: Icon
    }

    struct Window: Equatable {
        let app: Int
        let title: String
        let width: Double
        let height: Double
        let art: Art
    }

    /// Typed in the search clips: several titles share it, so the list visibly narrows.
    static let searchWord = "launch"

    static let apps = [
        App(name: "Editor", icon: .editor),
        App(name: "Chat", icon: .chat),
        App(name: "Browser", icon: .browser),
        App(name: "Ledger", icon: .ledger),
        App(name: "Gallery", icon: .gallery),
        App(name: "Shell", icon: .shell),
        App(name: "Planner", icon: .planner),
        App(name: "Lists", icon: .lists),
    ]

    /// In most-recently-focused-first order.
    static let windows = [
        Window(app: 0, title: "router.swift — harbor", width: 1512, height: 945, art: .code),
        Window(app: 1, title: "#launch — Harbor team", width: 1080, height: 760, art: .chat),
        Window(app: 2, title: "Launch checklist – Team wiki", width: 1440, height: 900, art: .wiki),
        Window(app: 3, title: "Launch budget 2027", width: 1280, height: 800, art: .spreadsheet),
        Window(app: 4, title: "Lakeside at dawn", width: 860, height: 1060, art: .photo),
        Window(app: 5, title: "harbor — zsh — 100×30", width: 900, height: 580, art: .terminal),
        Window(app: 6, title: "June 2027", width: 1200, height: 840, art: .calendar),
        Window(app: 7, title: "Launch day", width: 780, height: 900, art: .notes),
        Window(app: 2, title: "Sourdough basics – Kitchen notes", width: 1280, height: 960, art: .recipe),
        Window(app: 0, title: "README.md — harbor", width: 1100, height: 800, art: .readme),
        Window(app: 1, title: "Book club", width: 700, height: 780, art: .chatDark),
        Window(app: 4, title: "Coastline trip", width: 1400, height: 860, art: .album),
    ]

    static var plan: BenchmarkFixturePlan {
        BenchmarkFixturePlan(appNames: apps.map(\.name), windows: windows.map {
            BenchmarkFixturePlan.Window(appIndex: $0.app, title: $0.title, width: $0.width, height: $0.height)
        })
    }
}
#endif
