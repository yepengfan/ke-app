# 发版

“刻”的 iPhone 版和 Mac 版都从 TestFlight 安装，只给自己测试，不提交审核。发版只有一条路：在 main 上推 `vX.Y.Z` 标签，在 GitHub 上批准，其余由 `.github/workflows/release.yml` 做完。

## 发一版

1. 定版本号，从 `0.1.0` 开始，比如 `0.1.0`、`0.1.1`、`0.2.0`。用户同意后才能推标签。
2. 确认 main 上最新的提交检查通过，再推标签。推标签的是 `yepengfan[bot]`：

   ```sh
   git fetch origin
   git tag -a v0.1.0 origin/main -m 'Release 0.1.0'
   git push origin refs/tags/v0.1.0
   ```

3. 用户在 GitHub 打开 **Actions > TestFlight**，点这次运行，点 **Review deployments**，勾上 `testflight`，点 **Approve and deploy**。
4. 等大约半小时。这次运行的页面上会写出每个平台的结果，“Ready to test”（可以测试）就是好了。
5. 在 iPhone 和 Mac 的 TestFlight 里更新。

构建号是 UTC 时间，例如 `202701010930`，两个平台一样，不用管。

### 出错时

| 看到的 | 怎么办 |
| --- | --- |
| `there is no app icon yet`（还没有图标） | 补上 `apple/KeAppHost/AppIcon.icon`，再发 |
| `the tagged commit is not on main`（标签指向的提交不在 main 上） | 删掉标签，合并后用新的版本号 |
| `missing the secret`（缺少密钥） | 照下面“GitHub”第 4 步补上，重新运行 |
| 网络或苹果那边的问题 | 在这次运行里点 **Re-run all jobs**，会用新的构建号 |
| `Processing failed`（处理失败）、`Rejected`（被退回） | 到 App Store Connect 的 TestFlight 里看原因。要改代码就合并后用新的版本号 |

一个平台上传成功、另一个失败时，成功的那个已经能测试了。

### 换图标

图标只在 `apple/KeAppHost/AppIcon.icon` 一处，用 Xcode 自带的 Icon Composer 打开就能改，别处不用动。图画满 1024 的画布，圆角、亮边和各种尺寸由系统处理。

### 试运行

**Actions > TestFlight > Run workflow**，保持“Dry run”（试运行）勾着。它会打包、正式签名、逐项核对，但不上传。也要在 `testflight` 里批准。第一次发版前先跑一次。

不用账号的部分在自己的 Mac 上也能跑：

```sh
scripts/testflight.sh archive iOS
scripts/testflight.sh archive macOS
```

## 只做一次的设置

### 苹果

1. **登记标识。** 打开 <https://developer.apple.com/account/resources/identifiers/list>，点加号，选 App IDs，继续，选 App，继续。
   - Description：`Ke`
   - Bundle ID：选 Explicit，填 `com.yepengfan.ke`
   - Capabilities：都不勾
   - 点 Continue，再点 Register。
2. **新建 app。** 打开 <https://appstoreconnect.apple.com/apps>，点左上角加号，选 New App。
   - Platforms：勾 iOS 和 macOS 两个
   - Name：`刻 - 日历`。这里至少要两个字，所以不能只写“刻”；被占用就填 `刻 Ke 日历`。手机和 Mac 上显示的名字仍是“刻”
   - Primary Language：Simplified Chinese（简体中文）
   - Bundle ID：选 `com.yepengfan.ke`
   - SKU：`ke-calendar`。只有自己看得到，定了不能改
   - User Access：Full Access
   - 如果提示要先同意协议，到 Business 里同意后再来。
3. **把自己加为内部测试者。** 在这个 app 里点 TestFlight，在 Internal Testing 旁边点加号，名字填 `自己`，勾上 Enable automatic distribution，点 Create。再点 Invite Testers，勾自己，点 Add。
4. **建一个给“刻”用的密钥。** App Store Connect 的 **Users and Access > Integrations > App Store Connect API > Team Keys**，点加号。
   - Name：`Ke TestFlight GitHub Actions`
   - Access：Admin。自动签名要这个级别；这种密钥能管团队里所有 app，所以只放进 GitHub 的发布环境
   - 记下 Key ID 和页面上方的 Issuer ID，下载 `.p8` 文件。文件只能下载一次。
5. 在 iPhone 和 Mac 上都装好苹果的 TestFlight app，用同一个 Apple 账号登录。

### GitHub

1. **建仓库，要公开。** 免费账号的私有仓库没有“批准后才发布”这一步，也放不了发布环境的密钥。在终端运行：

   ```sh
   gh repo create yepengfan/ke-app --public --source ~/Developer/ke-app --remote origin --push
   ```

   再确认 GitHub App `yepengfan` 能访问这个仓库。
2. **发布环境。** 仓库 **Settings > Environments > New environment**，名字 `testflight`。
   - Required reviewers：勾上，填 `yepengfan`
   - Prevent self-review：不勾
   - Allow administrators to bypass configured protection rules：取消勾选
   - Deployment branches and tags：选 Selected branches and tags，加两条：Branch 填 `main`，Tag 填 `v*`
3. **标签规则。** **Settings > Rules > Rulesets > New ruleset > New tag ruleset**。
   - 名字 `TestFlight release tags`，Enforcement 选 Active
   - Bypass list：加 Repository admin 和 GitHub App `yepengfan`，都选 Always allow
   - Target tags：加 `v*`
   - 勾 Restrict creations、Restrict updates、Restrict deletions
4. **四个密钥。** 在终端里一条一条运行。前三条会让你粘贴内容，最后一条把路径换成刚下载的文件。

   ```sh
   gh secret set APPLE_TEAM_ID --env testflight --repo yepengfan/ke-app
   gh secret set ASC_KEY_ID --env testflight --repo yepengfan/ke-app
   gh secret set ASC_ISSUER_ID --env testflight --repo yepengfan/ke-app
   gh secret set ASC_PRIVATE_KEY --env testflight --repo yepengfan/ke-app < ~/Downloads/AuthKey_换成你的.p8
   ```

   `APPLE_TEAM_ID` 在 <https://developer.apple.com/account> 的 Membership details 里，叫 Team ID。

## 怎么保证安全

- 标签不是 `vX.Y.Z`、提交不在 main 上、手动运行，都不会上传。`scripts/test_testflight.py` 会检查。
- 密钥只在 `testflight` 环境里，批准之后才拿得到。打包那两步没有密钥；`.p8` 用完就删，出错也删。
- 构建标成“仅限内部测试”，不能发给外部测试者，也不能上架。
- 仓库里没有团队编号，日志里 GitHub 会把它遮住。
- 打包先用临时签名，导出时由 Xcode 换成苹果托管的正式签名，所以不用在 GitHub 上放证书。

## 为什么这样填

| 项 | 填法 | 依据 |
| --- | --- | --- |
| 加密声明 | `ITSAppUsesNonExemptEncryption` 为否 | “刻”自己不加密，也不联网传数据。[苹果的说明](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations) |
| 隐私清单 | 不跟踪，不收集；用到 UserDefaults，原因 CA92.1 | 日程只留在系统日历里。自己只记两样：上次用的视图，和还没存的那件日程。`scripts/check_archive.py` 会查程序实际用到的接口，没写进清单的会报错。[苹果的说明](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api) |
| Mac 权限 | 沙盒、日历 | 读写系统日历只要这一样。[苹果的说明](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.personal-information.calendars) |
| app 的名字 | 至少两个字 | [苹果的说明](https://developer.apple.com/help/app-store-connect/reference/app-information/app-information/) |
