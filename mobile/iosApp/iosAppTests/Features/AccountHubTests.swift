import XCTest
@testable import iosApp

final class AccountHubTests: XCTestCase {
    func testHubSectionsRunIdentityAppearanceLibraryHelp() {
        XCTAssertEqual(APAccountHub.sectionOrder, [.identity, .appearance, .library, .help])
    }

    func testMarketingVersionIs1_2() {
        let version = Bundle.main
            .infoDictionary?["CFBundleShortVersionString"] as? String
        XCTAssertEqual(version, "1.2")
    }
}
