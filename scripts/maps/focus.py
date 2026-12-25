MAP = {
    "专注时段": "focus.phaseFocus",
    "短休息": "settings.shortBreak",
    "长休息": "settings.longBreak",
    "需要通知权限才能开启提醒": "focus.needNotifPermission",
    "任务结束": "settings.focusEndSound",
    "休息结束": "settings.breakEndSound",
    "专注": "nav.timer",
    "保持节奏，一次只做一件事": "focus.tagline",
    "关闭提醒": "focus.reminderOff",
    "开启提醒": "focus.reminderOn",
    "${focusTask.completedPomos}/${focusTask.estimatedPomos} 番茄": "@I18n.t('focus.pomodoroProgress').replaceFirst('%s', '${focusTask.completedPomos}').replaceFirst('%s', '${focusTask.estimatedPomos}')",
    "选择专注任务": "tasks.pickFocus",
    "从清单中挑一件事开始": "focus.pickHint",
    "切换 ▾": "focus.switchLabel",
    "今日已完成 ": "timer.todayDone",
    " 个番茄钟": "timer.pomodoros",
}

DICT = {
    "focus.phaseFocus": ("专注时段", "Focus session"),
    "focus.needNotifPermission": ("需要通知权限才能开启提醒", "Notification permission is required to enable reminders"),
    "focus.tagline": ("保持节奏，一次只做一件事", "Keep the rhythm — one thing at a time"),
    "focus.reminderOff": ("关闭提醒", "Turn reminders off"),
    "focus.reminderOn": ("开启提醒", "Turn reminders on"),
    "focus.pomodoroProgress": ("%s/%s 番茄", "%s/%s pomodoros"),
    "focus.pickHint": ("从清单中挑一件事开始", "Pick one thing from your list"),
    "focus.switchLabel": ("切换 ▾", "Switch ▾"),
}
