# Orbit · iPad 原生多智能体

SwiftUI 原生 iPadOS 26 演示工程。界面使用 Apple Liquid Glass API，编译使用 GitHub Actions 的 Xcode 26 Runner。

## LiveContainer

Actions 成功后会生成独立的 `Orbit-0.1.3-LiveContainer.ipa` 文件，用于 LiveContainer 加载。此包没有 Apple Developer 证书签名。

## 开发状态

0.1.3 仍是本地界面样例。智能体交流入口会打开独立只读页面，不复用原聊天输入框。Bot 长按菜单提供未读、置顶、建组、分享模板、重命名、隐藏和更多操作。头像轮廓直接向量插值，切换只变形当前头像到目标头像，不经过编号中间形状。
