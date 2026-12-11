# 调研记录：无 Apple 开发者证书时消除 App Group 授权弹窗

日期：2026-12-02。问题：妙右主 App 与 Finder 扩展共享 group.com.miaoright.app，macOS 15 起 App Group 容器受 SIP 保护，自签名且无 Team ID 时每次访问都会弹「访问其他 App 数据」授权，授权只对当次进程实例有效。系统日志确认主 App 与扩展各弹一次。

## 官方规则（Apple 文档要点）

- macOS 15 Release Notes：满足以下任一条件才静默放行：Mac App Store 分发；App Group ID 以 Team ID 为前缀；App 内嵌授权该 App Group 的 provisioning profile。否则系统弹窗，授权仅当次实例有效；对扩展不弹窗而直接拒绝。
- Accessing app group containers：group.<name> 形式的 ID 也可用，但系统校验签名中的 Team Identifier 与 ID 前缀一致；<TeamID>.<name> 形式无需 provisioning profile，也无需在开发者网站注册。
- Configuring app groups：<TeamID>.<name> 命名使 macOS 校验进程签名中的 Team ID 与容器 ID 前缀一致。
- 验证方法：sudo launchctl procinfo <pid> 输出含 entitlements validated 即已验证。

## 替代方案逐条评估

1. 改用非 App Group 机制共享数据（可行，推荐）
   - 完全去掉 com.apple.security.application-groups，改用共享文件目录（如 ~/Library/Application Support/MiaoRight/）自行协调。无 App Group 就没有 App Group 授权弹窗。
   - Finder 扩展在沙盒内，默认只能读自己的容器。需给扩展加 com.apple.security.temporary-exception.files.absolute-path.read-write 指向共享目录，或改用 NSXPCConnection 经主 App 中转。
   - 缺点：临时豁免 entitlement 在 Mac App Store 不被接受（不打算上商店则可用）；XPC 中转改动大。

2. 保持 App Group，减少触发次数（缓解，不根治）
   - 扩展侧只读一次容器后常驻缓存，或合并写入。能降低频次，但每次冷启动仍会弹。

3. XPC 服务中转（可行，成本中）
   - 扩展不直接读容器，全部经主 App 的 XPC 服务读写。扩展无需 App Group entitlement，弹窗消失。
   - 代价：剪切粘贴的「App 未运行也能粘贴」失效，需要常驻 LaunchAgent 或接受功能退化。

4. 自制签名证书并固定 requirements（无效）
   - 系统校验 Apple 签发的 Team Identifier，不是证书 DR 哈希。自签证书 TeamIdentifier 恒为 not set，弹窗依旧。

5. 免费 Apple 账号签出的证书（无效）
   - 免费账号签出的签名同样 TeamIdentifier 为空，把 App Group ID 改成 TeamID 前缀形式也无济于事。

6. 付费开发者账号注册 App Group（根治路径）
   - 付费账号签出带 Team ID 的证书后，App Group ID 改为 TEAMID.group.com.miaoright.app，或保持现名并加内嵌 provisioning profile。

## 建议路径

- 短期（无证书）：方案 1，去掉 App Group 改用 Application Support 共享目录，扩展加临时文件豁免 entitlement；同时把扩展侧容器读取合并到冷启动一次，尽量少弹。
- 中期（有付费账号）：切到 TEAMID.group.com.miaoright.app，一次性根治。
- 已排除：方案 4、5 这类「换张自签证书」思路，官方规则明确不适用。
