# 刻 (Ke)

一款原生 iOS 和 macOS 日历 app。

一刻是 15 分钟，也是刻度。

- 功能参照：Fantastical 2 和 Calendar 366
- 计划：见 [docs/roadmap.md](docs/roadmap.md)
- 架构：见 [docs/architecture.md](docs/architecture.md)
- 发版：见 [docs/release.md](docs/release.md)

## 运行

需要 Xcode 27。用 Xcode 打开 `apple/Ke.xcodeproj`，选 `Ke`，再选一个 iPhone 模拟器或 My Mac。

Mac 开发版叫“刻 开发版”，和从 TestFlight 装的“刻”是两个 app，日历权限各管各的。它默认只用虚构的示例数据，不会请求日历权限。要在 Mac 上试系统日历，照 [docs/verify-on-mac.md](docs/verify-on-mac.md) 做。

| 启动参数 | 作用 |
| --- | --- |
| `--sample-data` | 用虚构的示例数据，iPhone 上也可以 |
| `--sample-week=busy` | 换一份示例数据：`trial`（平常用，各种情况都有）、`calm`、`busy`（定稿的两份）、`crowded`（每周一百件，一个月四百多件）、`sparse`（几乎空）、`empty` |
| `--sample-now=2026-12-30T10:20` | 把示例数据的“现在”固定在这一刻；再加 `--sample-ticks` 就从这一刻往后走 |
| `--sample-access=denied` | 看没有权限时的样子，还可以是 `notDetermined`、`restricted`、`writeOnly` |
| `--only-calendar=名字` | 用系统日历，但只读写叫这个名字的日历 |
| `--without-song` | 开发版：看没有宋体时的样子 |

## 怎么用

每次打开先看到这一周。

| 想做的事 | Mac | iPhone |
| --- | --- | --- |
| 周、月来回切 | 右上角的“月”“周”，或者 ⌘3、⌘2 | 加号左边的“月”“周” |
| 看细节 | 点一下 | 点一下 |
| 改时间 | 在周里拖，15 分钟一格；按 esc 取消 | 按住再拖，月的下半也可以 |
| 改日期 | 拖到另一天；或者点开，按 ⌥⌘ 加方向键 | 按住拖到另一天；或者点开，用“改到” |
| 改名字、重复、日历、全天 | 点开，“编辑” | 点开，“编辑” |
| 一句话新建 | ⌘K 或 N；在月里双击某一天 | 右下角加号 |
| 删除（会先问一次） | 点开，按 ⌫ 或“删除” | 点开，“删除” |
| 撤销、重做 | ⌘Z、⇧⌘Z | 提示条上的按钮，或者摇一摇 |
| 往前翻、往后翻、回到今天 | ⌘←、⌘→、⌘T，或者右上角的箭头 | 左右轻扫；点大字回到今天 |
| 打开某一天 | 在月里点一下选中，双击日期去那一周 | 点日期 |
| 看这一天的全部 | 在月里点“还有几件” | 在月里点那一天，下半全都有 |
| 一件一件看过去 | 在月里按 ⌘↓、⌘↑ | - |

在月里没说日期的一句话，记在选中的那天。

## 检查

```sh
scripts/check.sh             # 日常检查，约一分钟
scripts/check.sh --fast      # 只跑格式、分层、单元测试和脚本的测试，几秒
scripts/check-simulator.sh   # 在新建的模拟器里验证系统日历读写，用完删掉
```
