import XCTest

/// 深色的样子，日、周、月都看。模拟器先由 scripts/check-simulator.sh 换成深色：在测试里换没有反应。
final class DarkWalkTests: Walk {
    func test深色() {
        for sample in ["calm", "busy"] {
            app.launchArguments = ["--sample-data", "--sample-week=\(sample)", "--sample-now=2026-12-30T10:20"]
            app.launch()
            XCTAssertTrue(app.buttons["top"].waitForExistence(timeout: 10))
            snap("深色-当天-\(sample)")
            XCTAssertTrue(isScreenDark, "没有换成深色")
            tap("看一周")
            snap("深色-周-\(sample)")
            tap("看整月")
            snap("深色-月-\(sample)")
        }
        tap("看一天")
        tap("top")
        see("改到")
        snap("深色-细节")
        closeSheet()
        tapFree("20:30")
        name("深色里写")
        snap("深色-草稿")
    }
}
