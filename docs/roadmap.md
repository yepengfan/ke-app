# Roadmap (草案, 2026-12-30)

Baseline: Fantastical 2 + Calendar 366 的功能。
- M0 地基: 工程, 共享核心, EventKit 读写, 重复日程/时区/夏令时测试
- M1 能日用: 日/周/月/议程视图, 增删改, 重复, 提醒, 拖动改时间, 搜索, Mac 菜单栏
- M2 快: 自然语言输入(中英), 快捷键, 日历集, 模板
- M3 不打开也能看: 桌面/锁屏小组件, 实时活动, 识别会议链接并一键加入
- M4 补齐: 系统提醒事项, 年视图, 时区, 天气, Shortcuts/URL scheme, 主题
- M5 直连 Google/Microsoft: 邀请参会人, 回复邀请, 创建会议, 查空闲
- 之后再说: Apple Watch, 第三方任务服务
- 不做: 预约链接, 投票选时间, 团队版, Webhooks
约束: EventKit 的 attendees 只读, 所以邀请必须直连账号 API。
待定: 用户是否常在日历里约人(决定 M5 是否提前)。
