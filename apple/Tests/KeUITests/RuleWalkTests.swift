import XCTest

/// 不能改的说清为什么，改了会牵连别的先问。用虚构的数据，停在 2026 年 12 月 30 日 10:20。
final class RuleWalkTests: Walk {
    private func open(_ sample: String, _ more: [String] = []) {
        app.launchArguments = ["--sample-data", "--sample-week=\(sample)", "--sample-now=2026-12-30T10:20"] + more
        app.launch()
        XCTAssertTrue(app.buttons["strip-12-30"].waitForExistence(timeout: 10))
    }

    /// 提示框是不是开着、写着这句。
    private func seeAlert(_ text: String, line: UInt = #line) {
        let message = app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 5), "没有说“\(text)”", line: line)
    }

    private func answer(_ name: String, line: UInt = #line) {
        XCTAssertTrue(app.alerts.buttons[name].waitForExistence(timeout: 5), "没有问“\(name)”", line: line)
        app.alerts.buttons[name].tap()
        XCTAssertTrue(app.alerts.buttons[name].waitForNonExistence(timeout: 5), line: line)
    }

    private func go(to day: String) {
        tap("strip-\(day)")
        expectPicked("strip-\(day)")
    }

    func test没有可写的日历_点空白说清原因() {
        open("calm", ["--sample-locked"])
        tapFree("12:30")
        see("没有可以写的日历")
        expectNoDraft()
        snap("没有可写的日历")
        drag("准备评审材料", minutes: 30)
        see("这个日历只能看，不能改")
        expect("准备评审材料", "14:00 到 15:30")
        XCTAssertFalse(app.staticTexts["改到"].exists)
        block("准备评审材料").tap()
        XCTAssertTrue(app.staticTexts["工作"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["编辑"].exists)
        XCTAssertFalse(app.buttons["删除"].exists)
    }

    func test只读_邀请_参会人() {
        open("trial")
        go(to: "1-1")
        drag("元旦", to: "12-31")
        see("这个日历只能看，不能改")
        expect("元旦", "1 月 1 日 周五，全天")
        block("元旦").tap()
        see("这个日历只能看，不能改")
        XCTAssertFalse(app.buttons["编辑"].exists)
        snap("只读")
        closeDetail()
        // 有参会人的，删之前提醒，取消就什么都没发生。
        bring(block("跨组同步"))
        block("跨组同步").tap()
        see("由组织者决定")
        snap("邀请")
        tap("删除")
        seeAlert("删除后不能撤销")
        answer("取消")
        XCTAssertTrue(block("跨组同步").exists)
        block("跨组同步").tap()
        tap("删除")
        see("删除后不能撤销")
        answer("删除")
        XCTAssertTrue(block("跨组同步").waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["撤销"].exists)
    }

    /// 细节里没有“改到”时，点上面也能关掉。
    private func closeDetail() {
        at(app.frame.midX, 70).tap()
        XCTAssertTrue(wait { app.buttons["strip-1-1"].isHittable })
    }

    func test重复日程拖动先问() {
        open("trial")
        app.buttons["strip-12-30"].swipeLeft()
        expectPicked("strip-1-6")
        app.buttons["strip-1-6"].swipeLeft()
        expectPicked("strip-1-13")
        go(to: "1-11")
        // 每周一的会，往后半小时。
        expect("启动会", "1 月 11 日 周一，10:00 到 11:00")
        drag("启动会", minutes: 30)
        XCTAssertTrue(app.buttons["只改这一次"].waitForExistence(timeout: 5))
        snap("问改哪些")
        answer("取消")
        expect("启动会", "1 月 11 日 周一，10:00 到 11:00")
        // 改这次及以后：下一周的也到了周二，前一周的不动。
        drag("启动会", to: "1-12")
        answer("改这次及以后")
        go(to: "1-12")
        expect("启动会", "1 月 12 日 周二，10:00 到 11:00")
        app.buttons["strip-1-12"].swipeLeft()
        expect("启动会", "1 月 19 日 周二，10:00 到 11:00")
        app.buttons["strip-1-19"].swipeRight()
        expectPicked("strip-1-12")
        app.buttons["strip-1-12"].swipeRight()
        go(to: "1-4")
        expect("启动会", "1 月 4 日 周一，10:00 到 11:00")
    }

    /// 删除都先问，单独改过的先提醒或者不让改，没答应就什么都不动。
    func test删除先问_单独改过的先提醒或者不让改() {
        open("trial")
        let lunch = "和小林吃午饭"
        bring(block(lunch))
        block(lunch).tap()
        tap("删除")
        seeAlert("可能补不回来")
        snap("删除先问")
        answer("取消")
        XCTAssertTrue(block(lunch).exists)
        block(lunch).tap()
        tap("删除")
        answer("删除")
        see("已删除")
        XCTAssertTrue(block(lunch).waitForNonExistence(timeout: 5))
        tap("撤销")
        XCTAssertTrue(block(lunch).waitForExistence(timeout: 5))

        // 每周一的会，单独挪过一次。
        for day in ["12-30", "1-6", "1-13"] { app.buttons["strip-\(day)"].swipeLeft() }
        expectPicked("strip-1-20")
        go(to: "1-18")
        drag("启动会", to: "1-19")
        answer("只改这一次")
        go(to: "1-19")
        expect("启动会", "1 月 19 日 周二，10:00 到 11:00")
        // 从单独改过的这次开始，不让一起改。
        drag("启动会", to: "1-20")
        answer("改这次及以后")
        seeAlert("一起改会让它变成两件")
        snap("不让一起改")
        answer("好")
        expect("启动会", "1 月 19 日 周二，10:00 到 11:00")
        // 从后面一次开始：先说不能撤销。取消就放回去，之前的还能撤销。
        app.buttons["strip-1-19"].swipeLeft()
        expectPicked("strip-1-26")
        go(to: "1-25")
        drag("启动会", to: "1-26")
        answer("改这次及以后")
        seeAlert("之前的改动也不能再撤销")
        snap("改完不能撤销")
        answer("取消")
        expect("启动会", "1 月 25 日 周一，10:00 到 11:00")
        undoByShaking()
        // 撤销过也算单独改过。这次答应：改了，提示里没有撤销。
        drag("启动会", to: "1-26")
        answer("改这次及以后")
        seeAlert("之前的改动也不能再撤销")
        answer("仍然修改")
        see("改到")
        XCTAssertFalse(app.buttons["撤销"].exists)
        go(to: "1-26")
        expect("启动会", "1 月 26 日 周二，10:00 到 11:00")
    }
}
