//
//  RememberedDisplayTests.swift
//  BetterCaptureTests
//

import CoreGraphics
import Testing
@testable import BetterCapture

@MainActor
struct RememberedDisplayTests {

    private let builtIn = RememberedDisplay.Candidate(id: 1, uuid: "built-in")
    private let external = RememberedDisplay.Candidate(id: 2, uuid: "external")
    private let projector = RememberedDisplay.Candidate(id: 3, uuid: "projector")

    @Test func remembersAPickedDisplay() {
        let displayID = CGMainDisplayID()
        #expect(RememberedDisplay.uuid(forPicked: .display, displayID: displayID) == RememberedDisplay.uuid(of: displayID))
    }

    /// An app is captured on a display, which must not be remembered instead of it
    @Test(arguments: [CaptureFilterStyle.window, .application, .unknown])
    func pickingAnythingElseForgetsTheDisplay(style: CaptureFilterStyle) {
        #expect(RememberedDisplay.uuid(forPicked: style, displayID: CGMainDisplayID()) == nil)
    }

    @Test func findsRememberedDisplayAmongSeveral() {
        let displayID = RememberedDisplay.displayID(rememberedUUID: "external", among: [builtIn, external, projector])
        #expect(displayID == 2)
    }

    @Test func findsRememberedDisplayUnderANewID() {
        let reconnected = RememberedDisplay.Candidate(id: 7, uuid: "external")
        #expect(RememberedDisplay.displayID(rememberedUUID: "external", among: [builtIn, reconnected]) == 7)
    }

    @Test func usesTheOnlyDisplayWhenTheRememberedOneIsGone() {
        #expect(RememberedDisplay.displayID(rememberedUUID: "external", among: [builtIn]) == 1)
    }

    @Test func choosesNothingAmongSeveralOthers() {
        #expect(RememberedDisplay.displayID(rememberedUUID: "external", among: [builtIn, projector]) == nil)
    }

    @Test func choosesNothingWhenNothingIsRemembered() {
        #expect(RememberedDisplay.displayID(rememberedUUID: nil, among: [builtIn]) == nil)
    }

    @Test func choosesNothingWithoutDisplays() {
        #expect(RememberedDisplay.displayID(rememberedUUID: "external", among: []) == nil)
    }
}
