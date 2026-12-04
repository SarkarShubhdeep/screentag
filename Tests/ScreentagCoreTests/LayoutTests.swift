import Foundation
import Testing
@testable import ScreentagCore

private let vscode = "com.microsoft.VSCode"
private let dia = "company.thebrowser.dia"
private let half = RelFrame(x: 0.5, y: 0, w: 0.5, h: 1)

private func rule(_ app: String, _ match: String?, screen: String) -> WindowRule {
    WindowRule(app: app, appName: app, match: match, screen: screen, frame: half, savedTitle: nil)
}

@Test func editorTitlesGiveProjectMatch() {
    #expect(LayoutPlanner.defaultMatch(app: vscode, title: "index.ts — timehuddle") == "timehuddle")
    #expect(LayoutPlanner.defaultMatch(app: vscode, title: "huddle") == "huddle")
    #expect(LayoutPlanner.defaultMatch(app: vscode, title: "a.ts — huddle [Extension Development Host]") == "huddle")
    #expect(LayoutPlanner.defaultMatch(app: "dev.zed.Zed", title: "screentag — main.swift") == "screentag")
    #expect(LayoutPlanner.defaultMatch(app: dia, title: "localhost:3004 — Dia") == nil)
    #expect(LayoutPlanner.defaultMatch(app: vscode, title: "") == nil)
}

@Test func editorsGoToTheirProjectScreens() {
    let rules = [rule(vscode, "timehuddle", screen: "tims"), rule(vscode, "huddle", screen: "huddle")]
    // "huddle" is also inside "timehuddle": the longer match must claim its window first.
    let windows = [
        OpenWindow(app: vscode, title: "app.ts — huddle", screen: "tims"),
        OpenWindow(app: vscode, title: "x.ts — timehuddle", screen: "huddle"),
    ]
    #expect(LayoutPlanner.plan(rules, windows: windows) == [1, 0])
}

@Test func anyWindowRulesPreferWindowsAlreadyOnTheScreen() {
    let rules = [rule(dia, nil, screen: "tims"), rule(dia, nil, screen: "huddle")]
    let windows = [
        OpenWindow(app: dia, title: "Inbox", screen: "huddle"),
        OpenWindow(app: dia, title: "Docs", screen: "tims"),
    ]
    #expect(LayoutPlanner.plan(rules, windows: windows) == [1, 0])
}

@Test func missingWindowsAndOtherAppsAreLeftAlone() {
    let rules = [rule(vscode, "gitweb", screen: "tims"), rule(dia, nil, screen: "tims")]
    let windows = [
        OpenWindow(app: vscode, title: "a — huddle", screen: "tims"),
        OpenWindow(app: "com.apple.Terminal", title: "zsh", screen: "tims"),
    ]
    #expect(LayoutPlanner.plan(rules, windows: windows) == [nil, nil])
}

@Test func eachWindowIsUsedOnce() {
    let rules = [rule(dia, nil, screen: "a"), rule(dia, nil, screen: "b"), rule(dia, nil, screen: "c")]
    let windows = [OpenWindow(app: dia, title: "1", screen: "c"), OpenWindow(app: dia, title: "2", screen: nil)]
    #expect(LayoutPlanner.plan(rules, windows: windows) == [1, nil, 0])
}

@Test func framesDescribeThemselves() {
    #expect(RelFrame(x: 0, y: 0.03, w: 0.5, h: 0.97).description == "left half")
    #expect(RelFrame(x: 0.5, y: 0.03, w: 0.5, h: 0.97).description == "right half")
    #expect(RelFrame(x: 0, y: 0, w: 1, h: 1).description == "full screen")
    #expect(RelFrame(x: 0.1, y: 0.05, w: 0.6, h: 0.8).description == "x 10% y 5%, 60×80%")
}

@Test func profilesWithoutWindowsStayCompact() throws {
    let plain = try JSONEncoder().encode(Profile())
    #expect(!String(decoding: plain, as: UTF8.self).contains("windows"))
    let withWindows = Profile(windows: [rule(dia, nil, screen: "a")])
    let decoded = try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(withWindows))
    #expect(decoded == withWindows)
}
