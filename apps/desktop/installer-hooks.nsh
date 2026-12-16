; PomoFlow NSIS 安装钩子
; Tauri 内置模板仅在静默(/S)或被动(/P)安装时调用 CreateOrUpdateDesktopShortcut,
; 交互式安装默认只创建开始菜单快捷方式。这里补上桌面快捷方式;
; 更新模式(/UPDATE)与 /NS 跳过逻辑由该函数内部处理,卸载删除由内置模板负责。
!macro NSIS_HOOK_POSTINSTALL
  Call CreateOrUpdateDesktopShortcut
!macroend
