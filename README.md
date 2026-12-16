# 流量消耗器 · iOS 版（TrafficLab for iOS）

与安卓版功能对齐的原生 SwiftUI 版本，面向 **iPhone 14 Pro / iOS 26.3** 构建（最低部署目标 iOS 17.0）。

- 应用名：流量消耗器
- Bundle ID：`com.trafficlab.ios`
- 版本：1.0.2（Build 102）
- 技术栈：Swift 5 + SwiftUI + Combine + URLSession + Network / CoreTelephony / AVFoundation，无任何第三方依赖

---

## 一、用 GitHub Actions 云端出 IPA（推荐，无需 Mac）

仓库已带工作流 [`.github/workflows/build-ipa.yml`](.github/workflows/build-ipa.yml)，每次推送到 `main` 或手动触发都会自动：

1. 在 `macos-15-intel`（Intel 标准池，Xcode 16.x）上选最新 Xcode；
2. `xcodebuild` 编译 Release（关闭签名，产出未签名 `.app`），构建时通过 `TL_SHARE_CODE="${{ secrets.TL_SHARE_CODE }}"` 把仓库 Secret 注入 Info.plist 的 `TLShareCode`；
3. 打包成 `TrafficLab-iOS-1.0.2-build102-unsigned.ipa`；
4. 上传到 Actions Artifacts，并更新滚动发布页 **Releases → `ios-latest`**；
5. 如果编译失败，自动开一个 Issue 贴上 `build.log` 尾部与报错行，方便直接定位。

> 仓库已改为不再保存访问密钥。**推送前请先在仓库 Settings → Secrets and variables → Actions 新建 Repository secret：`TL_SHARE_CODE`**（值为你的服务端 sharecode）。Secret 缺失时仍能编译，只是内置云端端点（节点同步 / 升级检查 / 归属查询 / 上传）自动停用。

**拿 IPA 的两个入口**

| 入口 | 地址 | 说明 |
|---|---|---|
| Releases | `https://github.com/jinxianlu124-bit/SpeedTestApp/releases/tag/ios-latest` | 指向最新一次成功构建，`TrafficLab-iOS-*-unsigned.ipa` 可直接下载 |
| Actions Artifacts | 仓库 **Actions → Build iOS IPA → 最近一次运行** | 每次构建独立保存 30 天 |

**安装到 iPhone 14 Pro / iOS 26.3（未签名 IPA 必须自签）**

1. 电脑装 **AltStore**（或 Sideloadly / 爱思助手 / ESign），手机用数据线连电脑；
2. 把 `TrafficLab-iOS-*-unsigned.ipa` 拖进工具，登录你的 Apple ID 完成签名并安装；
3. 手机 **设置 → 通用 → VPN 与设备管理** 信任证书；**设置 → 隐私与安全性 → 开发者模式** 打开并重启；
4. 免费 Apple ID 签名 7 天过期，到期用同一工具重新签名即可（付费开发者账号 1 年）。

> 想用自己的开发者证书在 CI 里直接出已签名 IPA？在仓库 Settings → Secrets 里配置证书与描述文件后，在 `build-ipa.yml` 的 Build 步骤换成 `-allowProvisioningUpdates` 并去掉 `CODE_SIGNING_ALLOWED=NO` 即可；当前默认产出未签名包，适配所有侧载工具。

**手动触发**：仓库 **Actions → Build iOS IPA → Run workflow**。

---

## 二、在 Mac 上用 Xcode 编译

1. 克隆仓库，直接双击 `TrafficLab.xcodeproj`（`AppIcon-1024.png` 已随仓库提交，不需要再生成）。
   - 想换图标：`python3 -m pip install pillow && python3 scripts/make_icon.py` 会重新覆盖 `TrafficLab/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png`。
   - 本地构建拿不到仓库 Secret，`TL_SHARE_CODE` 为空：内置云端端点自动停用，节点仍可正常使用；需要节点同步 / 升级检查 / 上传时，在「设置」里填自己的地址，或在 Xcode 的 Build Settings 里给 `TL_SHARE_CODE` 加一个 User-Defined 值。
2. Xcode 左侧选中工程 `TrafficLab` → TARGETS `TrafficLab` → **Signing & Capabilities**：
   - 勾选 `Automatically manage signing`
   - `Team` 选择你的 Apple ID（没有就点 `Add an Account` 登录，个人免费账号即可）
   - 如提示 Bundle ID 冲突，把 `com.trafficlab.ios` 改成 `com.你的名字.trafficlab`
3. 数据线连接 iPhone，手机弹「信任此电脑」点信任；Xcode 顶部设备栏选择你的 iPhone。
4. 首次真机运行前，在 iPhone 上打开 **设置 → 隐私与安全性 → 开发者模式** 并重启（iOS 16+ 必开）。
5. 点 Xcode 左上角 ▶ 运行。首次安装后若提示「未受信任的开发者」，到 **设置 → 通用 → VPN 与设备管理** 里点你的 Apple ID → 信任。
6. 免费个人账号签名的应用 **7 天过期**，到期后重新用 Xcode 运行一次即可。

也可以命令行直接编译（不需要签名）：

```bash
xcodebuild -project TrafficLab.xcodeproj -scheme TrafficLab -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build \
  CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO build
```

---

## 三、功能对照（与安卓 2.0.6 一致）

| 模块 | 安卓 | iOS | 说明 |
|---|---|---|---|
| 内置运营商节点 | ✅ | ✅ | 同一份 `nodes.json`（移动/联通/电信/广电/其他 + 上下行双跑演示节点），按运营商分组展示 |
| 云端节点同步 | ✅ | ✅ | 设置里填 `nodes.json` 地址，合并优先级：内置 < 云端 < 自建，节点开关独立保存 |
| 自建 / 删除节点 | ✅ | ✅ | 节点页「添加节点」，校验 http/https，可填上传地址 |
| 线程数 1–32 | ✅ | ✅ | 下行 N 路并发 URLSession 循环拉取 8MB Range 分片 |
| 目标流量 | ✅ | ✅ | 不限 / 500MB / 1G / 5G / 10G / 50G，到量自动结束 |
| 同时上行 | ✅ | ✅ | 节点有 `uploadUrl` 时才启用，256KB POST 循环；否则提示并自动跳过 |
| 暂停 / 继续 / 结束 | ✅ | ✅ | 状态机 `IDLE → RUNNING ⇄ PAUSED → DONE`，暂停冻结计时、保留字节，继续接着累加，结束才落记录 |
| 实时计量 | ✅ | ✅ | 总流量、平均/实时/峰值速度、进度条、已运行时长、线程数、状态提示，250ms 刷新 |
| 最近记录 + 累计 | ✅ | ✅ | JSON Lines 追加写入 `Documents/consume_history.jsonl`，字段与安卓一致；取最近 30 条，消耗页展示最近 6 条 |
| 网络信息 | ✅ | ✅ | 网络类型 + 4G/5G 代际（蜂窝）、SIM 运营商、宽带/出口运营商、本机 IP、公网 IP、归属地、ASN 线路、探测源 |
| 出口 IP 识别 | ✅ | ✅ | 客户端直连多源降级：ipip.net → ip.3322.net → ipify → ipinfo → 自家服务端兜底（标记不可信）；归属走 `/ip?query=真实IP` |
| 切换网络自动重测 | ✅ | ✅ | NWPathMonitor 监听 Wi-Fi ↔ 移动数据，类型或本机 IP 变化即重新探测；20 秒总超时，失败清空旧值并提示 |
| 内置升级检查 | ✅ | ⚠️ 仅检查 | iOS 不允许应用覆盖安装：比对 `version.json` → 弹出更新日志 → 「打开下载页」跳 Safari |
| 夜间模式 | ✅ | ✅ | 系统色 + 自定义渐变卡片，深浅色自适应 |
| 图标 | 旧图标 | 新图标 | 1024×1024 RGB 无透明通道，蓝→青渐变 + 速度表弧 + 闪电；PNG 已入库，脚本仅用于重绘 |

---

## 四、iOS 与安卓的必要差异

1. **后台保活**：安卓用前台服务 + 常驻通知；iOS 没有等价能力，这里用「静音音频」方案（`UIBackgroundModes: audio` + `AVAudioEngine` 循环零分贝）。开启时锁屏/切后台流量不中断，代价是状态栏可能不显示音频图标、耗电略增；可在 **设置 → 后台保活** 关闭。仅适合自用安装，上架 App Store 会被审核拒绝。
2. **运行时保持亮屏**：消耗中会把 `isIdleTimerDisabled` 置真（与安卓体验一致），暂停/结束恢复。
3. **运营商名称**：iOS 16+ 起 `CTCarrier` 对第三方应用逐步收紧，部分机型/卡拿不到「中国移动」等中文名。代码按 MCC/MNC（46000/46001/46003/46011/46015…）做映射兜底，仍拿不到就显示「—」，此时以「出口运营商」（由公网 IP 归属反查）为准，与安卓 2.0.6 的逻辑一致。
4. **蜂窝代际**：`serviceCurrentRadioAccessTechnology` 映射为 5G / 4G / 3G / 2G，每 3 秒刷新；Wi-Fi 下不显示代际。
5. **通知**：iOS 端不做常驻通知（系统不允许），只在应用内展示 Toast 提示。
6. **自更新**：只做检查与引导，不下载安装包。

---

## 五、更新源（version.json）说明

默认升级地址与安卓共用同一个服务端，但**地址里的 `sharecode` 不再写进仓库**：CI 构建时由仓库 Secret `TL_SHARE_CODE` 注入 Info.plist，运行时拼成：

```
https://trafficlab-upload.app.workbuddy.host/version.json?sharecode=<注入的密钥>
```

- 检查逻辑：`iosVersionCode ?? versionCode` 与工程的 `CURRENT_PROJECT_VERSION`（Build 号，当前 102）比较；大于才提示更新。因为内置 Build = 102 > 线上 versionCode 9，默认会提示「已是最新版本」。
- 以后要给 iOS 推更新，可在 `version.json` 里追加可选字段：

```json
{
  "versionCode": 9,
  "versionName": "2.0.6",
  "iosVersionCode": 101,
  "iosUrl": "https://github.com/jinxianlu124-bit/SpeedTestApp/releases/tag/ios-latest",
  "changelog": "更新说明",
  "apkUrl": "..."
}
```

- `iosUrl` 缺省时，「打开下载页」会打开 `apkUrl` 所在站点首页（`https://trafficlab-upload.app.workbuddy.host/`）。
- 改完代码重新发版时，在 Xcode 里递增 `CURRENT_PROJECT_VERSION`（TARGETS → Build Settings 或 General → Build）即可，工作流产出的 IPA 文件名也会带上新 Build 号。

---

## 六、目录结构

```
SpeedTestApp/
├── .github/workflows/build-ipa.yml  # 云端构建 → 打包未签名 IPA → Artifact + ios-latest Release
├── .gitignore
├── README.md
├── scripts/
│   └── make_icon.py                 # 重绘 1024×1024 App 图标（Pillow，可选）
├── TrafficLab.xcodeproj/
│   ├── project.pbxproj
│   └── xcshareddata/xcschemes/TrafficLab.xcscheme
└── TrafficLab/
    ├── TrafficLabApp.swift          # @main 入口
    ├── AppModel.swift               # 全局状态与动作（对应安卓 MainViewModel）
    ├── Info.plist                   # ATS 明文放行、后台音频、竖屏
    ├── Assets.xcassets/
    │   ├── AppIcon.appiconset/      # Contents.json + AppIcon-1024.png（已入库）
    │   └── AccentColor.colorset/
    ├── Resources/nodes.json         # 内置节点（与安卓同源）
    ├── Core/
    │   ├── Models.swift             # Node / ConsumeState / ConsumeRecord / UpdateInfo…
    │   ├── SettingsStore.swift      # UserDefaults 设置，内置端点与密钥注入解析
    │   ├── RecordStore.swift        # JSONL 记录读写
    │   ├── NodeRepository.swift     # 节点合并与云端同步
    │   ├── TrafficPump.swift        # 下行/上行泵（URLSession 并发，失败指数退避 + 连续失败熔断）
    │   ├── ConsumeEngine.swift      # 状态机 + 计量
    │   ├── PublicIpClient.swift     # 多源出口 IP 与归属探测
    │   ├── NetworkMonitor.swift     # NWPathMonitor + CoreTelephony + 本机 IP
    │   ├── BackgroundKeeper.swift   # 静音音频后台保活
    │   ├── UpdateChecker.swift      # 版本检查
    │   ├── Http.swift               # 极简 HTTP 工具
    │   └── Formatters.swift         # 字节/速度/时长格式化
    └── UI/
        ├── Components.swift         # 主题色、卡片、按钮样式、Toast 等
        ├── RootView.swift           # TabView（消耗 / 节点 / 设置）
        ├── ConsoleView.swift        # 消耗页：总流量卡、动作、节点、参数、网络卡、记录
        ├── NodesView.swift          # 节点页：分组列表、同步、添加自建
        └── SettingsView.swift       # 设置页：云端配置、升级检查、保活开关、清空记录
```

---

## 七、界面与设计

- **消耗页**：蓝→青渐变 Hero 卡片（总流量大数字、状态胶囊、目标进度、三栏速度指标、已运行时间），下方依次是动作按钮、当前节点卡、参数卡（线程步进器 / 目标流量胶囊 / 上行开关）、当前网络卡、最近记录。运行中按钮变为「暂停 + 结束」，暂停后为「继续 + 结束本轮」，结束后为「再消耗一轮」。
- **节点页**：顶部「同步云端 / 添加节点」，按运营商分组，每行开关 + 自建节点删除按钮。
- **设置页**：云端配置（节点地址、升级地址 + 恢复内置）、版本升级、后台保活、清空记录、提示文案。
- **图标**：蓝→青对角渐变底，速度表底环 + 青白渐变进度弧 + 末端发光圆点 + 白色闪电，玻璃质感。`AppIcon-1024.png` 由 `scripts/make_icon.py` 纯代码绘制（3× 超采样后 LANCZOS 缩放），已直接提交到仓库。

---

## 八、上手自检清单

1. 打开应用 → 消耗页出现节点「移动 · 阿里云杭州」，网络卡显示 Wi-Fi、本机 IP、公网 IP、归属地、线路、探测源。
2. 切到移动数据，约 3–8 秒后网络卡自动变为「移动数据 · 4G/5G」，运营商变为 SIM 卡所属，出口 IP 刷新。
3. 线程数调到 8、目标流量选「不限」，点「开始消耗」，总流量与速度开始跳动。
4. 点「暂停」→ 数字停住、按钮变「继续 / 结束本轮」→ 点「继续」→ 从原数值接着涨。
5. 点「结束本轮」→ 状态变「已结束」，记录区出现一条记录，「累计」增加。
6. 锁屏 1 分钟再点亮，回到应用，总流量应继续增长（后台保活开启时）。
7. 设置页点「检查更新」应提示「当前已是最新版本 1.0.2」（若该构建注入了密钥）。

---

## 九、已知事项

- 工程源码在 Windows 上编写，已通过 Swift 语法解析检查与工程文件校验；实际编译由 GitHub Actions 的 macOS 环境完成，若报错会自动开 Issue 贴出日志。
- **密钥安全**：`sharecode` 只存在于仓库 Secret `TL_SHARE_CODE` 与运行时的 Info.plist 中，源码、`nodes.json`、README 均不再出现。曾公开过的旧 sharecode 视为已泄露，建议在服务端轮换后同步更新 Secret。
- **流量计量**：下行按实际收到的字节计数；上行只统计服务端返回 2xx 的请求，4xx/5xx、超时、断网不计入。
- **失败退避**：下载失败按 0.05s → 5s 指数退避；每路连续失败 3 次且期间没有任何新增字节，判定节点不可用，自动结束本轮并在状态栏提示原因，不再空转刷请求。
- `CTCarrier` 相关 API 在 iOS 16+ 标记为弃用（仅警告，不影响编译运行）。
- 消耗会产生真实流量，请先确认套餐余量；仅用于自有网络与自有套餐自测，勿用于伪造流量或对第三方服务施压。
