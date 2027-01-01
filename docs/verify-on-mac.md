# 在 Mac 上验证系统日历读写

这一步要用你的真实日历权限，所以由你来做，大约 5 分钟。全程只碰一个新建的日历“刻 测试”：app 启动时点名了它，别的日历读不到也写不了。

## 准备

1. 打开系统“日历”，菜单选“文件 > 新建日历”，名字填 `刻 测试`（中间有一个空格）。如果问放在哪个账号，选“我的 Mac 上”；没有这一项就选 iCloud。
2. 在这个仓库的根目录构建：

   ```sh
   xcodebuild build -quiet -project apple/Ke.xcodeproj -scheme Ke -destination 'platform=macOS' -derivedDataPath apple/DerivedData/mac
   ```

3. 启动，参数里点名这个日历：

   ```sh
   open "apple/DerivedData/mac/Build/Products/Debug/刻 开发版.app" --args "--only-calendar=刻 测试"
   ```

   如果窗口左上角写着“虚构的示例数据”，说明参数没带上，退出后重新运行这一条。

## 验证

1. 点“允许访问日历”，在系统弹出的窗口里选“允许完全访问”。应该看到这一周，而且一件你自己的日程都没有。
2. 按 ⌘K，写“今天晚上 8 点 测试一下”，按回车。在系统“日历”里应该能看到它，在“刻 测试”里。
3. 在“刻”里把它往下拖一小时。系统“日历”里跟着变成 21:00。
4. 点开它，按“删除”。系统“日历”里没有了。
5. 按 ⌘Z。两边都回来了，时间和删除前一样。
6. 在系统“日历”里直接改它的名字。“刻”里几秒内跟着变。

## 收拾干净

1. 退出“刻 开发版”。
2. 在系统“日历”的边栏里，右键点“刻 测试”，选“删除”。里面的测试日程会一起删掉。
3. 收回权限：在终端运行 `tccutil reset Calendar com.yepengfan.ke.dev`。

## 说明

- 这是开发版，标识是 `com.yepengfan.ke.dev`。从 TestFlight 装的“刻”是另一个 app，权限和数据都不受影响。
- 这里用的是临时签名，不需要开发者账号。每次重新构建后，系统可能会再问一次权限，这是正常的。
- 装到真的 iPhone 上用 TestFlight，见 [release.md](release.md)。
