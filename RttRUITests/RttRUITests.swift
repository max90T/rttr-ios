//
//  RttRUITests.swift
//  RttRUITests
//
//  Temporary Dynamic Island verification for the addon window. Not part of the port.
//

import XCTest

final class RttRUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func attach(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testAddonRotation() throws {
        let app = XCUIApplication()
        app.launch()
        sleep(6)

        let size = app.frame.size
        print("SCREEN: \(size.width)x\(size.height)")
        let w = size.width
        let h = size.height

        let originX = (w < h ? 20.0 : 115.0) * w / 800.0
        let originY = 180.0 * h / 600.0
        let optionsX = originX + 165.0
        let optionsY = originY + 80.0 * 42.0 / 22.0 + 21.0
        app.coordinate(withNormalizedOffset: CGVector(dx: optionsX / w, dy: optionsY / h)).tap()
        sleep(3)

        let addonsX = (80.0 + 440.0 + 100.0) * w / 800.0
        let addonsY = (532.0 + 32.0 + 11.0) * h / 600.0
        app.coordinate(withNormalizedOffset: CGVector(dx: addonsX / w, dy: addonsY / h)).tap()
        sleep(3)
        attach("addons-portrait")
    }
}
