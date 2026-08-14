import XCTest
import AppKit

final class ImportUITests: XCTestCase {
    func testImportUbuntu() throws {
        continueAfterFailure = false
        let app = XCUIApplication(url: URL(fileURLWithPath: "/Users/terry/Library/Developer/Xcode/DerivedData/PXEStudio-dsqejpgwxmzmjzeijtxyyzybvhlw/Build/Products/Debug/PXE Studio.app"))
        app.launchEnvironment["PXE_STUDIO_DEMO_MODE"] = "0"
        app.launchEnvironment["PXE_STUDIO_SERVICE_MODE"] = "daemon"
        app.launchArguments = ["-PXEStudio.hasCompletedOnboarding", "YES"]
        app.launch()
        
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 15))
        
        // Go to images section if not already
        let imagesTab = app.buttons["sidebar.images"]
        if imagesTab.exists { imagesTab.click() }
        
        // Click import
        let importButton = app.buttons["Add Image"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 5))
        importButton.click()
        
        // Handle open panel
        let openPanel = app.dialogs.firstMatch
        XCTAssertTrue(openPanel.waitForExistence(timeout: 5))
        
        // Press Cmd+Shift+G to enter path
        openPanel.typeKey("g", modifierFlags: [.command, .shift])
        let pathField = openPanel.textFields.firstMatch
        XCTAssertTrue(pathField.waitForExistence(timeout: 5))
        
        pathField.typeText("/Users/terry/Documents/ISOS/ubuntu-24.04.4-desktop-amd64.iso\r")
        
        // Wait for selection and click Open
        let openButton = openPanel.buttons["Open"]
        XCTAssertTrue(openButton.waitForExistence(timeout: 5))
        openButton.click()
        
        // Wait for import to complete (could take some time)
        XCTAssertTrue(app.staticTexts["Ubuntu 24.04.4 LTS Desktop"].waitForExistence(timeout: 120))
        
        // Keep app open so we can inspect the UUID via applescript or similar,
        // or just let it finish.
        print("IMPORT_COMPLETE")
    }
}
