# 余格

macOS 存储清理工具，面向开发者和国内用户。核心目标：**找到真正占空间的东西，并且安全地删掉**。

方案和路线图见 [docs/PLAN.md](docs/PLAN.md)。

## 功能（v0.1）

| 分类 | 内容 |
|---|---|
| 异常残留 | Chrome 签名副本残留（自动跳过正在使用的副本）、VS Code / Cursor / Trae 等编辑器扩展旧版本 |
| 系统垃圾 | 应用缓存、日志、崩溃报告、临时文件、安装包、废纸篓、邮件附件、iOS 备份 |
| 浏览器 | Chrome / Edge / Arc / Safari / Firefox 缓存，Chrome 网站离线数据 |
| 开发工具 | 项目构建产物（node_modules、build、target、.next、.venv…）、npm / Gradle / Maven / Go / Cargo / pip 缓存、Xcode、模拟器、JetBrains 旧版本、nvm 旧版 Node、Docker（只展示） |
| AI 工具 | Claude / ChatGPT / Codex / Cursor / Trae 等缓存、Codex 归档会话、本地模型（只展示） |
| 聊天软件 | 微信、企业微信、QQ、飞书缓存；微信 / 企业微信的视频、图片、文件按月份列出，可以按 1 个月 / 3 个月 / 半年 / 1 年前批量勾选 |

### 磁盘空间分析

从「空间概览」的磁盘占用条上方或侧边栏进入。首次打开自动只读分析，切换页面后继续运行，可以停止或重新分析。

- 显示启动盘的数据卷、系统及其他卷、交换空间和可用容量。数据卷按目录实际分配空间排行，点击进入下一级，支持直达个人资料库、搜索和访达定位。
- 大文件按磁盘占用筛选，提供 100 MB、500 MB、1 GB、5 GB 四档。应用占用合并本体和按标识符、名称或已知路径匹配的用户设置、缓存、容器及支持文件，展开可核对路径。匹配不完整的应用可能低估，结果仅供分析。
- 不跟随符号链接、不跨卷。小于 1 MB 的项目合并计入父目录。硬链接只计一次，APFS 克隆共享块可能重复计算。无权限读取的文件、快照、元数据等可能造成目录合计和卷用量不同。各视图展示同一批数据，不应相加，也不代表可清理空间。

### 应用卸载

在侧边栏打开“应用卸载”，按占用大小或名称排序，也可搜索名称或应用标识符。勾选多个应用后点“卸载所选…”即可批量确认。“全选当前”只作用于搜索结果中未运行的应用，切换搜索会保留已有选择。每个应用在移除前都会重新校验，失败时继续处理其余应用并汇总失败原因。

单个和批量卸载都默认选择“仅应用”。“设置和缓存”匹配偏好文件和缓存。“深度卸载”还会查找应用支持数据、日志、已保存状态及已知插件目录，可逐项取消勾选。深度卸载可能移除工作区历史、账号和本地数据库。只将确认的路径移到废纸篓，保留独立文档目录和共享容器。

从“应用卸载 → 检测卸载残留”或侧边栏“卸载残留”进入。除应用规则和余格卸载记录外，还会检查用户资源库中的偏好、应用支持、缓存、日志、HTTPStorages、WebKit 和窗口保存状态。发现窗口保存状态或至少两处关联数据，且未找到应用时，按标识符列为“待核实”，可在访达中核对后手动勾选清理，确认时会单独标记。可用 `Cleaner --scan-residues` 只读列出结果。

所有残留按应用分组，默认不勾选，支持逐项选择、整组选择、全选及批量确认。全选包含待核实项，搜索时仅切换当前结果，其他已选项仍会出现在确认清单中。JetBrains 仅匹配具体产品的版本目录，保留厂商共享目录。扫描和清理时检查应用是否仍安装或运行、保护清单、路径及文件身份。无法识别所有自定义路径或未登记的应用副本，请先核对清单。

仅列出 `/Applications` 和 `~/Applications` 直属的第三方应用，排除余格自身、符号链接和受保护的应用。正在运行的应用需先退出。卸载独立于常规清理，操作同样写入清理记录。

### 设备状态

- 机型、芯片、核心数、内存、系统版本、已运行时长、温度状态
- CPU 占用（用户 / 系统、负载、2 分钟曲线）
- 内存占用（App / 联动 / 压缩，和活动监视器口径一致）、内存压力、交换空间
- 网速（只统计 en* 物理网卡）和 2 分钟下载曲线
- 电池电量、充电状态、健康度、循环次数、温度
- “占用排行”：按 App 汇总内存和 CPU（Chrome 的几十个辅助进程会算到 Chrome 名下）
- 内存压力高时点名占用最多的 App；交换文件占磁盘较多时提示重启可释放

每 2 秒采样一次，只在设备状态页显示时运行。

### 安全机制

- **扫描只读**，清理前弹出完整清单逐项确认。
- **三级风险**：安全（默认勾选）/ 谨慎（默认不勾）/ 手动（个人数据，只能逐项选择，一律移到废纸篓）。
- 可重新生成的缓存直接删除，其余移到废纸篓；设置里可以改成全部移到废纸篓。
- 常规清理前逐个路径校验：只允许删用户目录和用户临时目录下的内容、拒绝系统目录和顶层目录、防止符号链接逃逸、跳过保护清单。
- 正在运行的 App 的缓存默认不勾选；Chrome 副本通过 `lsof` 检测占用。
- 被 Git 跟踪的构建目录会跳过；近 30 天有改动的项目、Python 虚拟环境默认不勾选。
- 受系统完整性保护（SIP）或带不可删除标志的路径不会出现在列表里；包含其他用户（如 `sudo` 创建）文件的项默认不勾选，清理时整项跳过，避免只删一半。
- 每一步删除记录在 `~/Library/Logs/Cleaner/operations.log`，每次清理的汇总在“清理记录”里。

### 大小统计

- **占用**：`st_blocks × 512`，和 `du`、访达一致；稀疏文件（如 Docker.raw）按实际占用计算。
- **预计释放**：同一份 APFS 克隆数据只算一次（`ATTR_CMNEXT_CLONEID`）。例如 35 份 Chrome 副本占用 78 GB，但它们共用同一份数据，预计释放只有约 2 GB。
- 清理完成后，用磁盘可用空间的前后差值报告实际释放了多少。

## 下载

在 [余格发布列表](https://github.com/Honva-y/app-updates/releases?q=yuge) 下载安装包，打开后把应用拖到“应用程序”文件夹。安装包是通用版本，Apple 芯片和 Intel 的 Mac 都可以用。

安装包没有经过 Apple 公证，第一次打开会提示“无法验证开发者”：先打开一次，再到 **系统设置 → 隐私与安全性** 页面下方点 **仍要打开**。

## 构建与运行

只需要 Command Line Tools（不需要 Xcode），macOS 14+。

```bash
scripts/build-app.sh --open
```

生成的 App 在 `build/余格.app`。启动台只显示“应用程序”文件夹里的 App，加 `--install` 会在构建后安装到 `/Applications`：

```bash
scripts/build-app.sh --install --open
```

从 Cleaner 升级时，安装脚本会先退出旧应用，将旧包和数据备份到 `~/Library/Application Support/Cleaner-reinstall-backups/`。余格继续读取原来的设置、清理记录和自定义规则。

首次使用请先在 **系统设置 → 隐私与安全性 → 完全磁盘访问** 中添加余格，然后重新打开。否则扫描到微信等 App 的数据时系统会弹窗询问，扫描会暂停等待；废纸篓、Safari、邮件也无法扫描。

默认构建和正式发布使用同一张自签名证书 `Honva Developer ID`，指纹固定在 `scripts/signing.sh`。证书或私钥不可用时，默认构建会停止。其他开发者可显式指定 `CODESIGN_IDENTITY="证书名"`，或用 `CODESIGN_IDENTITY=- scripts/build-app.sh` 临时签名。请勿用临时签名包覆盖已授权的应用。

从临时签名版本切换到固定签名版本时，macOS 可能要求重新授权。如果完全磁盘访问开关已打开但应用仍提示缺少权限，请退出余格，从权限列表移除旧条目，再添加“应用程序”里的余格并重启应用。

### 其他命令

```bash
# 不打开界面，只扫描并打印结果（不会删除任何文件）；加 --all 打印每条规则的全部项目
swift run -c release Cleaner --scan

# 打印一次设备状态
swift run -c release Cleaner --metrics

# 运行单元测试
scripts/test.sh

# 打包成 build/余格-<版本>.dmg 和 .zip（通用版本，同时支持 Apple 芯片和 Intel）
scripts/package.sh

# 开发用：自动扫描并把每个页面截图保存到目录，然后退出（不会执行清理）
.build/release/Cleaner --snapshot /tmp/cleaner-shots
```

## 自定义规则

在 `~/Library/Application Support/Cleaner/rules/` 下放 JSON 文件，每个文件是一个规则数组，下次扫描时生效：

```json
[
  {
    "id": "my.app-cache",
    "name": "某 App 缓存",
    "category": "system",
    "risk": "safe",
    "action": "delete",
    "summary": "说明文字",
    "paths": ["~/Library/Application Support/SomeApp/Cache"],
    "appBundleIDs": ["com.example.someapp"]
  }
]
```

| 字段 | 说明 |
|---|---|
| `category` | `anomaly` / `system` / `browser` / `developer` / `ai` / `chat` |
| `risk` | `safe` / `caution` / `manual` |
| `action` | `delete` / `trash` / `reveal`（只展示） |
| `paths` | glob，支持 `~`、`$TMPDIR`、`{a,b}` |
| `matcher` | 默认 `glob`；另有 `monthFolders`（按 YYYY-MM 子目录聚合）、`oldVersions`（只保留最新版本）、`editorExtensions` |
| 可选 | `exclude`、`minAgeDays`、`appBundleIDs`、`aggregate`、`hint` |

## 发布新版本

1. 递增 `Resources/Info.plist` 里的 `CFBundleShortVersionString` 和 `CFBundleVersion`并提交；
2. 打同名标签并推送：`git tag v0.2.1 && git push origin v0.2.1`。

GitHub Actions（`.github/workflows/release.yml`）会运行测试、打包，把 DMG 和 ZIP 保存为构建产物。构建成功后按下方「在线更新」步骤发布到 app-updates。标签和 Info.plist 的版本不一致时会直接失败。也可以在 Actions 页面手动运行，只打包不发布。

## 工程结构

```
Sources/
├─ CleanCore/          核心库，不依赖 UI
│  ├─ Model/           规则、扫描结果
│  ├─ Rules/           内置规则 + 自定义规则加载
│  ├─ Scanner/         路径展开、匹配器、大小统计（fts + APFS 克隆识别）
│  ├─ Safety/          删除前校验、运行中 App 检测、权限检测
│  ├─ System/          设备状态采样（CPU、内存、网络、电池、进程）
│  ├─ Executor/        删除 / 移到废纸篓
│  └─ Journal/         操作日志、清理记录
└─ Cleaner/            SwiftUI 界面
Tests/CleanCoreTests/  单元测试（全部在临时目录里运行）
scripts/               打包、测试、图标生成
```

## 在线更新

从 0.2.1 起，使用本项目打包脚本构建的应用支持 Sparkle 更新。在「余格」应用菜单中选择「检查更新…」或切换「自动检查更新」。默认每天检查一次，安装前会提示确认。首次接入需手动安装。

GitHub Actions 负责测试和编译，生成的临时签名包只用于构建验证。正式发布时，在持有两份私钥的 Mac 上运行以下命令。私钥始终留在本机。

```bash
bash Updates/release.sh "更新说明" --verify-ci   # 用当前标签的 GitHub 产物演练，不上传
bash Updates/release.sh "更新说明" --publish     # 公开发布到 Honva-y/app-updates
```

两个命令都要求当前提交与版本标签一致。脚本从该标签成功的 GitHub Actions 任务下载 ZIP，检查应用标识、版本、架构和原签名，再用固定证书重签主应用。验证证书指纹后，从同一份应用生成 DMG 和 ZIP。Sparkle 使用钥匙串中的 `Honva-y.Yuge` 密钥签署 ZIP 和更新清单。

演练结果放在 `build/previews/<版本>/`。不带参数选项时仅在本地构建验证。正式发布需要 GitHub CLI 对更新仓库的写入权限。脚本确认三个附件都能下载且内容一致后，才会切换 `Honva-y/app-updates` 的 `Yuge/appcast.xml`。客户端从该仓库的 `yuge-v<版本>` Release 下载 ZIP。
