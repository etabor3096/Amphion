import XCTest

extension XCUIApplication {
    /// The app already signed in with a stand-in account, for tests of screens behind sign-in. Debug builds only.
    static func signedIn() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-uitest-signed-in"]
        return app
    }
}
