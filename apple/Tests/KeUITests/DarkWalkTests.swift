import XCTest

/// 深色的样子，周和月都看。模拟器先由 scripts/check-simulator.sh 换成深色：在测试里换没有反应。
final class DarkWalkTests: Walk {
    func test深色() {
        for sample in ["calm", "busy"] {
            app.launchArguments = ["--sample-data", "--sample-week=\(sample)", "--sample-now=2026-12-30T10:20"]
            app.launch()
            XCTAssertTrue(app.buttons["看整月"].waitForExistence(timeout: 10))
            snap("深色-周-\(sample)")
            XCTAssertTrue(isScreenDark, "没有换成深色")
            tap("看整月")
            XCTAssertTrue(app.buttons["看这一周"].waitForExistence(timeout: 5))
            snap("深色-月-\(sample)")
        }
        tap("next")
        see("改到")
        snap("深色-细节")
    }
}
