# 汐汐Todo · iOS

[汐汐Todo](https://github.com/yzq219/HarmonyTodo) 的 iOS 移植版，SwiftUI 编写，功能与鸿蒙版 1.5.0 对齐：待办、日历、备忘、记账、课表和桌面小组件。所有数据只保存在本机；唯一的联网场景是课表 AI 识别，且只在你确认后发送选中的那张图片。

## 下载安装包

本仓库不需要在本地编译。每次推送都会由 GitHub Actions 的 macOS 机器编译：

1. 打开 [Actions](../../actions) → 最新一次 **Build IPA** 运行。
2. 在页面底部 **Artifacts** 下载 `XixiTodo-unsigned-ipa`（解压后得到 `XixiTodo-unsigned.ipa`）。
3. 用你自己的证书签名后安装。

安装包未签名。签名时需要两个 Bundle ID 和一个 App Group（桌面小组件靠它和 App 共享数据）：

| 用途 | 标识 |
| --- | --- |
| App | `com.yzq219.xixitodo` |
| 小组件扩展 | `com.yzq219.xixitodo.widgets` |
| App Group | `group.com.yzq219.xixitodo` |

如果签名后没有 App Group，App 仍可正常使用，只是小组件读不到数据。

## 从鸿蒙版迁移数据

在鸿蒙版 **设置 → 导出 JSON**，把文件传到 iPhone，然后在 iOS 版 **设置 → 从 JSON 备份导入** 选择该文件。导入会替换 iOS 版里的全部数据（待办、完成记录、备忘及图片、记账、课表、学期与作息设置）。AI 服务地址和密钥不在备份里，需要重新填写。

## 开发

- 工程由 [XcodeGen](https://github.com/yonaskolb/XcodeGen) 根据 `project.yml` 生成，`*.xcodeproj` 不进仓库。
- `Shared/`：模型、业务逻辑（`*Plan.swift`，从鸿蒙版 `common/*Plan.ets` 移植）、SQLite 数据层、偏好设置、提醒；App 和小组件共用。
- `App/`：SwiftUI 界面和 App 专用服务（导入导出、课表识别）。
- `Widget/`：待办倒计时（小/中/大）、备忘（小）、今日课表（大）。
- `Tests/`：业务逻辑单元测试，CI 里在模拟器上运行。
- 数据库 `todo.db` 的表结构和 JSON 字段与鸿蒙版一致，备份格式为 `HarmonyTodo` / schema 5。
