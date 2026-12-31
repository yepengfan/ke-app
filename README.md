# 刻 (Ke)

一款原生 iOS 和 macOS 日历 app。

一刻是 15 分钟，也是刻度。

- 功能参照：Fantastical 2 和 Calendar 366
- 计划：见 [docs/roadmap.md](docs/roadmap.md)
- 架构：见 [docs/architecture.md](docs/architecture.md)

## 运行

需要 Xcode 27。用 Xcode 打开 `apple/Ke.xcodeproj`，选 `Ke`，再选一个 iPhone 模拟器或 My Mac。

Mac 开发版默认只用虚构的示例数据，不会请求日历权限。要在 Mac 上试系统日历，照 [docs/verify-on-mac.md](docs/verify-on-mac.md) 做。

| 启动参数 | 作用 |
| --- | --- |
| `--sample-data` | 用虚构的示例数据，iPhone 上也可以 |
| `--sample-access=denied` | 看没有权限时的样子，还可以是 `notDetermined`、`restricted`、`writeOnly` |
| `--only-calendar=名字` | 用系统日历，但只读写叫这个名字的日历 |

## 检查

```sh
scripts/check.sh             # 日常检查，约一分钟
scripts/check.sh --fast      # 只跑格式、分层和单元测试，几秒
scripts/check-simulator.sh   # 在新建的模拟器里验证系统日历读写，用完删掉
```
