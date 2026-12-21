# R8/ProGuard 应用级规则 —— 本文件必须入仓:v0.2.1 起 CI release 构建
# (flutter build apk --release)在 GitHub runner 上跑,gradle 的
# proguardFiles 显式引用本文件,缺失 = :app:minifyReleaseWithR8 直接失败
# (2026-09-01 批曾误判为「自动生成的空文件」加进 .gitignore,本地构建
# 一直能过、v0.2.1 首打 tag 才在 CI 暴露;2026-12-22 修复入库)。
#
# 当前有意保持无 keep 规则:Flutter 嵌入层与各原生插件
# (flutter_local_notifications / workmanager_android / device_info_plus /
# package_info_plus / share_plus)均随 AAR 自带 consumer rules,
# 2026-09-01 本地 release 构建(18.5MB split-per-abi)即空规则通过。
# 若日后新增原生插件后 release 包出现「debug 正常、release 崩溃/功能失效」,
# 优先怀疑 R8 误删,在此补对应 -keep 规则。
