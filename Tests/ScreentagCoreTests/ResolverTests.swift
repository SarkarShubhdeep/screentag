import Foundation
import Testing
@testable import ScreentagCore

private func profile(_ labels: [String: String?]) -> Profile {
    Profile(displays: labels.mapValues { DisplayEntry(name: "Screen", label: $0) })
}

private func config(_ profiles: [String: Profile], pinned: String? = nil) -> Config {
    var c = Config()
    c.profiles = profiles
    c.pinnedProfile = pinned
    return c
}

@Test func exactMatchBeatsOverlap() {
    let c = config([
        "office": profile(["laptop": "home", "dell1": "work 1", "dell2": "work 2"]),
        "laptop": profile(["laptop": "base"]),
    ])
    #expect(Resolver.resolve(c, connected: ["laptop"]) == ActiveProfile(name: "laptop", reason: .exactMatch))
    #expect(Resolver.resolve(c, connected: ["laptop", "dell1", "dell2"])?.name == "office")
}

@Test func bestOverlapWhenNoExactMatch() {
    let c = config([
        "office": profile(["laptop": "home", "dell1": "work 1", "dell2": "work 2"]),
        "laptop": profile(["laptop": "base"]),
    ])
    // One office monitor unplugged.
    #expect(Resolver.resolve(c, connected: ["laptop", "dell1"]) == ActiveProfile(name: "office", reason: .bestOverlap))
}

@Test func pinnedWinsAndMissingPinIsIgnored() {
    var c = config(["office": profile(["dell1": "w1"]), "laptop": profile(["laptop": "base"])], pinned: "office")
    #expect(Resolver.resolve(c, connected: ["laptop"]) == ActiveProfile(name: "office", reason: .pinned))
    c.pinnedProfile = "gone"
    #expect(Resolver.resolve(c, connected: ["laptop"])?.name == "laptop")
}

@Test func noProfileForUnknownScreens() {
    let c = config(["laptop": profile(["laptop": "base"])])
    #expect(Resolver.resolve(c, connected: ["tv"]) == nil)
    #expect(Resolver.label(for: "tv", in: c, connected: ["tv"]) == nil)
}

@Test func blankLabelsAreNotFlashed() {
    let c = config(["laptop": profile(["laptop": "  "])])
    #expect(Resolver.label(for: "laptop", in: c, connected: ["laptop"]) == nil)
}

@Test func desktopLabelsFallBackToScreenLabel() {
    var c = config(["home": profile(["dell": "home"])])
    c.profiles["home"]!.displays["dell"]!.desktops = ["2": "email", "3": " "]
    #expect(Resolver.label(for: "dell", desktop: 2, in: c, connected: ["dell"]) == "email")
    #expect(Resolver.label(for: "dell", desktop: 1, in: c, connected: ["dell"]) == "home")
    #expect(Resolver.label(for: "dell", desktop: 3, in: c, connected: ["dell"]) == "home")
    #expect(Resolver.label(for: "dell", desktop: nil, in: c, connected: ["dell"]) == "home")

    c.profiles["home"]!.displays["dell"]!.label = nil
    #expect(Resolver.label(for: "dell", desktop: 1, in: c, connected: ["dell"]) == nil)
    #expect(Resolver.label(for: "dell", desktop: 2, in: c, connected: ["dell"]) == "email")
}

@Test func desktopLabelsRoundTripAndEmptyIsOmitted() throws {
    let entry = DisplayEntry(name: "Dell", label: "home", desktops: ["1": "code"])
    let data = try JSONEncoder().encode(entry)
    #expect(try JSONDecoder().decode(DisplayEntry.self, from: data) == entry)
    let plain = try JSONEncoder().encode(DisplayEntry(name: "Dell"))
    #expect(!String(decoding: plain, as: UTF8.self).contains("desktops"))
}

@Test func configToleratesMissingKeysAndRoundTrips() throws {
    let json = #"{"profiles":{"home":{"displays":{"abc":{"name":"Built-in","label":"base"}}}},"style":{"size":60}}"#
    let c = try JSONDecoder().decode(Config.self, from: Data(json.utf8))
    #expect(c.enabled)
    #expect(c.style.size == 60)
    #expect(c.style.duration == Style().duration)
    #expect(c.profiles["home"]?.displays["abc"]?.label == "base")

    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString).appendingPathComponent("config.json")
    try ConfigStore.save(c, to: url)
    #expect(try ConfigStore.load(from: url) == c)
}
