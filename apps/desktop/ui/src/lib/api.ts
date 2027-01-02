//! Tauri invoke 的类型化封装 —— 与 `apps/desktop/src/commands.rs` 一一对应。
//!
//! 设计要点:
//! - 单一 `invoke` 入口,统一错误捕获(返回 `string`,与后端 `Result<_, String>` 对齐)。
//! - 不在每处 try/catch:调用方拿到 string 错误直接 `alert` / 显示 toast 即可。
//! - 类型是 `crates/core/src/model/*` 的**精确镜像**(serde 输出 snake_case);
//!   带 `#[serde(default)]` 的字段在此标 `?` —— 响应里后端总会给,构造请求时可省。
//! - 此文件不依赖 `lib/store` 等其他模块;纯 invoke 包装,组件层自由组合。

import { invoke } from "@tauri-apps/api/core";
import { listen } from "@tauri-apps/api/event";

// === 后端 model 类型(前端 mirror) ===

export type Priority = "high" | "medium" | "low" | "none";

/** Rust `Reminder` serde(snake_case)输出 —— 注意 Minutes5 → "minutes5"(无下划线) */
export type Reminder =
  | "none"
  | "on_time"
  | "minutes5"
  | "minutes30"
  | "hour1"
  | "day1"
  | "days2";

/** Rust `Repeat` serde(snake_case)输出 */
export type Repeat =
  | "none"
  | "daily"
  | "weekdays"
  | "weekly"
  | "monthly"
  | "yearly"
  | "custom";

/** 同步元数据(Rust 侧非 Option + serde(default);构造请求时可省) */
interface SyncMeta {
  revision?: number;
  deleted_at?: string | null;
  updated_at?: string;
}

/** 同步实体公共字段:归属用户(多租户;本地由后端盖章,前端只读) */
interface UserScoped {
  user_id?: string;
}

export interface Task extends SyncMeta, UserScoped {
  id: string;
  title: string;
  description?: string;
  project_id?: string | null;
  priority?: Priority;
  status: "active" | "completed";
  due_date?: string | null;
  estimated_pomodoros?: number;
  completed_pomodoros?: number;
  pomodoro_duration?: number | null;
  reminder?: Reminder;
  repeat?: Repeat;
  /** 自定义重复规则 JSON(仅 repeat === "custom" 有值) */
  repeat_config?: string | null;
  /** 重复实例指向模板任务;模板与普通任务为 null */
  repeat_parent_id?: string | null;
  /** 重复终止时间(模板任务上按规则计算) */
  repeat_end_date?: string | null;
  completed_at?: string | null;
  /** 创建时间(v1 created_date;列表"新建在前"排序依据) */
  created_at?: string;
}

/** `get/list/upsert/complete/reopen` 命令的实际返回(Rust TaskView flatten) */
export interface TaskView extends Task {
  tags: Tag[];
  subtasks: SubTask[];
}

export interface Project extends SyncMeta, UserScoped {
  id: string;
  name: string;
  color?: string;
  parent_id?: string | null;
  /** 同级排序(拖拽用,v1 display_order) */
  display_order?: number;
  created_at?: string;
  /** 结束时间(2026-11-22 批):非空即已结束;任务归档是派生可见性,不落任务标记 */
  closed_at?: string | null;
}

export interface Tag extends SyncMeta, UserScoped {
  id: string;
  name: string;
  color?: string;
  /** 全局排序(拖拽用,v1 display_order) */
  display_order?: number;
  created_at?: string;
}

export interface PomodoroSession extends SyncMeta, UserScoped {
  id: string;
  task_id?: string | null;
  project_id?: string | null;
  /** 专注时长(分钟) */
  duration: number;
  started_at: string;
  ended_at: string;
  is_completed: boolean;
  created_at?: string;
}

export interface SubTask extends SyncMeta, UserScoped {
  id: string;
  task_id: string;
  title: string;
  is_completed: boolean;
  position: number;
  created_at?: string;
}

/** 复盘族:Rust 侧只有 id / 键 / content / updated_at(无 created_at) */
interface ReviewBase extends SyncMeta, UserScoped {
  content: string;
  updated_at?: string;
}

export interface DailyReview extends ReviewBase {
  id: string;
  date: string;
}

export interface WeeklyReview extends ReviewBase {
  id: string;
  week_start: string;
}

export interface MonthlyReview extends ReviewBase {
  id: string;
  year_month: string;
}

export interface YearlyReview extends ReviewBase {
  id: string;
  year: string;
}

export interface Motto extends SyncMeta, UserScoped {
  id: string;
  text: string;
  author: string | null;
  created_at?: string;
}

/** 随手记 —— 四类手账 journal 实体(v2 新语义;桌面「随手记」= 移动端「手账」) */
export type JournalKind = "todo" | "wish" | "plan" | "note";

export interface Journal extends SyncMeta, UserScoped {
  id: string;
  kind: JournalKind;
  /** 完成态 —— 仅 todo 有 UI 语义(勾选框),wish/plan/note 恒 active */
  status?: "active" | "completed";
  title: string;
  content: string;
  /** 自由文本标签(不关联 tag 实体) */
  tags: string[];
  created_at?: string;
}

/** 通知文案模板(全库单行,id 固定 "1");文案字段仅 custom 风格有值 */
export interface NotificationTemplate {
  id: string;
  style: string;
  style_description?: string | null;
  focus_end_title?: string | null;
  focus_end_body?: string | null;
  break_end_title?: string | null;
  break_end_body?: string | null;
  reminder_title?: string | null;
  reminder_body?: string | null;
  updated_at?: string;
}

export interface TaskQuery {
  project_id?: string | null;
  tag_id?: string | null;
  status?: "active" | "completed" | null;
  limit?: number | null;
  /** v1 番茄钟页右侧任务清单支持按优先级筛选 */
  priority?: Priority | null;
  /** v1 番茄钟页右侧任务清单支持按 due_date 维度筛选(today / tomorrow / this_week) */
  date?: "today" | "tomorrow" | "this_week" | null;
  /** 番茄钟页右侧任务清单限定"当月任务" */
  month_start_ms?: number | null;
  /** 请求方本地时区偏移(分钟,东正西负):date 过滤按本地日界展开 */
  tz_offset_min?: number | null;
  month_end_ms?: number | null;
}

// === Task ===

export const listTasks = (query: TaskQuery) =>
  invoke<TaskView[]>("list_tasks", { query });

export const getTask = (id: string) => invoke<TaskView>("get_task", { id });

/**
 * 新建/更新任务。
 * 可选 tagIds:v1 TaskCreate.tag_ids 原子语义 —— 先链标签再落任务,
 * 使重复实例生成时能复制到模板标签;编辑 repeat 时传入当前标签,
 * 重生成实例与 v1 update_task(标签应用在重生成前)语义一致。
 *
 * tzOffsetMin 自动注入(东正西负):重复实例的日期算术按本地墙钟日历做,
 * 否则纯日期任务(本地午夜存 UTC)的年界会差一年。
 */
export const upsertTask = (task: Task, tagIds?: string[] | null) =>
  invoke<TaskView>("upsert_task", {
    task,
    tagIds,
    tzOffsetMin: -new Date().getTimezoneOffset(),
  });

export const deleteTask = (id: string) => invoke<void>("delete_task", { id });

export const completeTask = (id: string) =>
  invoke<TaskView>("complete_task", { id });

export const reopenTask = (id: string) =>
  invoke<TaskView>("reopen_task", { id });

// === Project ===

export const listProjects = () => invoke<Project[]>("list_projects");

export const upsertProject = (project: Project) =>
  invoke<Project>("upsert_project", { project });

export const deleteProject = (id: string) =>
  invoke<void>("delete_project", { id });

/** 结束 / 重新开启项目(归档派生:属该子树的任务随项目隐显) */
export const setProjectClosed = (id: string, closed: boolean) =>
  invoke<Project>("set_project_closed", { id, closed });

/** 拖拽排序项(项目含 parent_id;标签只用 id + display_order) */
export interface ReorderItem {
  id: string;
  parent_id?: string | null;
  display_order?: number;
}

/** 项目树拖拽排序:环/深度/存在性校验在后端,失败整体回滚。 */
export const reorderProjects = (items: ReorderItem[]) =>
  invoke<void>("reorder_projects", { items });

// === Tag ===

export const listTags = () => invoke<Tag[]>("list_tags");

export const upsertTag = (tag: Tag) => invoke<Tag>("upsert_tag", { tag });

export const deleteTag = (id: string) => invoke<void>("delete_tag", { id });

/** 标签拖拽排序(只更新 display_order)。 */
export const reorderTags = (items: ReorderItem[]) =>
  invoke<void>("reorder_tags", { items });

export const listTagsForTask = (taskId: string) =>
  invoke<Tag[]>("list_tags_for_task", { taskId });

export const setTagsForTask = (taskId: string, tagIds: string[]) =>
  invoke<void>("set_tags_for_task", { taskId, tagIds });

// === Pomodoro ===

export const startPomodoro = (
  taskId: string | null,
  projectId: string | null,
  duration: number,
) =>
  invoke<PomodoroSession>("start_pomodoro", {
    taskId,
    projectId,
    duration,
  });

export const stopPomodoro = (sessionId: string, isCompleted: boolean) =>
  invoke<PomodoroSession>("stop_pomodoro", { sessionId, isCompleted });

export const listPomodoros = () =>
  invoke<PomodoroSession[]>("list_pomodoros");

// === Review ===

export const getDailyReview = (date: string) =>
  invoke<DailyReview | null>("get_daily_review", { date });

export const upsertDailyReview = (review: DailyReview) =>
  invoke<DailyReview>("upsert_daily_review", { review });

/** 日期区间列表(手账模式;双端包含 YYYY-MM-DD) */
export const listDailyReviews = (startDate: string, endDate: string) =>
  invoke<DailyReview[]>("list_daily_reviews", { startDate, endDate });

/** 删除某天日复盘(硬删) */
export const deleteDailyReview = (date: string) =>
  invoke<void>("delete_daily_review", { date });

export const getWeeklyReview = (weekStart: string) =>
  invoke<WeeklyReview | null>("get_weekly_review", { weekStart });

export const upsertWeeklyReview = (review: WeeklyReview) =>
  invoke<WeeklyReview>("upsert_weekly_review", { review });

/** 某月的周复盘列表(周一落在该月内的自然周) */
export const listWeeklyReviews = (year: number, month: number) =>
  invoke<WeeklyReview[]>("list_weekly_reviews", { year, month });

/** 删除某周复盘(硬删) */
export const deleteWeeklyReview = (weekStart: string) =>
  invoke<void>("delete_weekly_review", { weekStart });

export const getMonthlyReview = (yearMonth: string) =>
  invoke<MonthlyReview | null>("get_monthly_review", { yearMonth });

export const upsertMonthlyReview = (review: MonthlyReview) =>
  invoke<MonthlyReview>("upsert_monthly_review", { review });

/** 删除某月复盘(硬删) */
export const deleteMonthlyReview = (yearMonth: string) =>
  invoke<void>("delete_monthly_review", { yearMonth });

export const getYearlyReview = (year: string) =>
  invoke<YearlyReview | null>("get_yearly_review", { year });

export const upsertYearlyReview = (review: YearlyReview) =>
  invoke<YearlyReview>("upsert_yearly_review", { review });

/** 删除某年复盘(硬删) */
export const deleteYearlyReview = (year: string) =>
  invoke<void>("delete_yearly_review", { year });

// === SubTask ===

export const listSubtasksForTask = (taskId: string) =>
  invoke<SubTask[]>("list_subtasks_for_task", { taskId });

export const upsertSubtask = (subtask: SubTask) =>
  invoke<SubTask>("upsert_subtask", { subtask });

export const deleteSubtask = (id: string) =>
  invoke<void>("delete_subtask", { id });

// === Motto ===

export const listMottos = () => invoke<Motto[]>("list_mottos");

export const upsertMotto = (motto: Motto) =>
  invoke<Motto>("upsert_motto", { motto });

export const deleteMotto = (id: string) =>
  invoke<void>("delete_motto", { id });

// === Journal(随手记) ===

/** upsert 入参:id 省略 = 新建;revision/created_at 由后端管理 */
export interface JournalUpsertInput {
  id?: string | null;
  kind: JournalKind;
  title: string;
  content: string;
  tags: string[];
}

export const listJournals = () => invoke<Journal[]>("list_journals");

export const upsertJournal = (input: JournalUpsertInput) =>
  invoke<Journal>("upsert_journal", { ...input });

export const deleteJournal = (id: string) =>
  invoke<void>("delete_journal", { id });

/** 待办勾选切换:翻转完成态(active↔completed);仅 todo 卡片使用。 */
export const toggleJournal = (id: string) =>
  invoke<Journal>("toggle_journal", { id });

// === NotificationTemplate ===

export const getNotificationTemplate = () =>
  invoke<NotificationTemplate>("get_notification_template");

export const upsertNotificationTemplate = (template: NotificationTemplate) =>
  invoke<NotificationTemplate>("upsert_notification_template", { template });

// === Stats ===

/** 番茄钟页"今日专注"分钟数(start_ms / end_ms 由前端按本地时区算出后传入) */
export const todayCompletedMinutes = (startMs: number, endMs: number) =>
  invoke<number>("today_completed_minutes", { startMs, endMs });

/** 趋势聚合粒度(v1 /api/stats/range?group=) */
export type StatsGroup = "day" | "week" | "month";

export interface RangeTrendPoint {
  /** 日(YYYY-MM-DD)/ 周一日期(YYYY-MM-DD)/ 月(YYYY-MM) */
  key: string;
  minutes: number;
  sessions: number;
}

/** 项目时间分布一行(完成任务口径:completed_pomodoros × pomodoro_duration) */
export interface ProjectStat {
  project_id: string;
  project_name: string;
  project_color: string;
  total_minutes: number;
}

export interface RangeStats {
  trend: RangeTrendPoint[];
  summary: {
    total_minutes: number;
    total_sessions: number;
    completed_tasks: number;
  };
  projects: ProjectStat[];
}

export interface OverviewStats {
  today_minutes: number;
  today_sessions: number;
  week_minutes: number;
  week_sessions: number;
  month_minutes: number;
  total_sessions: number;
  total_tasks_completed: number;
}

/**
 * 统计页维度查询(v1 /api/stats/range)。
 * start/end 是本地日期 YYYY-MM-DD(双端包含);tzOffsetMin 东正西负(如上海 +480)。
 */
export const statsRange = (
  startDate: string,
  endDate: string,
  group: StatsGroup,
  tzOffsetMin: number,
) =>
  invoke<RangeStats>("stats_range", {
    startDate,
    endDate,
    group,
    tzOffsetMin,
  });

/** 统计总览(v1 /api/stats/overview);三个日期为本地时区的 YYYY-MM-DD */
export const statsOverview = (
  today: string,
  weekStart: string,
  monthStart: string,
  tzOffsetMin: number,
) =>
  invoke<OverviewStats>("stats_overview", {
    today,
    weekStart,
    monthStart,
    tzOffsetMin,
  });

// === 系统通知 ===

/**
 * 发送系统通知(替代 @tauri-apps/plugin-notification 的 sendNotification)。
 * 后端显式带 AUMID 并在启动时注册其显示名 —— dev 与安装态的签名都显示
 * "PomoFlow";走插件则 dev 下回落 PowerShell 标识。权限查询仍用插件。
 */
export const sendSystemNotification = (title: string, body: string) =>
  invoke<void>("send_notification", { title, body });

// === 同步(P1a 手动 / P1b 自动;配置存 SQLite meta,与 Rust 侧引擎同侧) ===

export interface SyncConfig {
  server_url: string | null;
  token: string | null;
  /** 启动时 + 定时自动同步(P1b) */
  auto_sync: boolean;
  /** 自动同步间隔(分钟,1..=1440) */
  interval_min: number;
  /** 账号登录状态(null = 未登录,走静态 Token) */
  auth: { username: string; user_id: string } | null;
  /** 发布受管版:true = 地址为编译期烘焙,UI 只读展示、不提供配置 */
  managed: boolean;
  /** 生效服务器地址(managed = 烘焙值;否则 = meta 值) */
  effective_server_url: string | null;
}

export interface SyncIdentity {
  user_id: string;
  device_id: string;
}

export interface SyncReport {
  pushed: number;
  conflicts: number;
  dropped: number;
  pulled: number;
}

/** 后台自动同步结果事件(`sync://auto`,Rust 侧每次后台同步后发出)。 */
export interface AutoSyncEvent {
  ok: boolean;
  error: string | null;
  pushed: number;
  pulled: number;
  conflicts: number;
  dropped: number;
  /** 事件时间(Unix 毫秒) */
  at_ms: number;
}

export const getSyncConfig = () => invoke<SyncConfig>("get_sync_config");

/**
 * 保存/清除配置(地址传空串或 null 清除);地址须 http(s),服务端规范化。
 * `autoSync`/`intervalMin` 为自动同步开关与间隔(改后 ≤30s 生效,无需重启)。
 */
export const setSyncConfig = (
  serverUrl: string | null,
  token: string | null,
  autoSync: boolean,
  intervalMin: number,
) => invoke<void>("set_sync_config", { serverUrl, token, autoSync, intervalMin });

export const getSyncIdentity = () => invoke<SyncIdentity>("get_sync_identity");

/** 手动全量同步:push 推到清空 + pull 拉到空批;返回统计。 */
export const syncNow = () => invoke<SyncReport>("sync_now");

// === 账号体系(P1b;服务端配置 JWT_SECRET 后可用,优先于静态 Token) ===

export interface AuthStatus {
  username: string;
  user_id: string;
}

/** 注册首个账号会自动采纳本机存量数据(服务端首账号采纳机制)。 */
export const authRegister = (
  username: string,
  password: string,
  agreedAgreements?: AgreedAgreement[],
) =>
  invoke<AuthStatus>("auth_register", {
    username,
    password,
    ...(agreedAgreements?.length ? { agreedAgreements } : {}),
  });

export const authLogin = (username: string, password: string) =>
  invoke<AuthStatus>("auth_login", { username, password });

export const authLogout = () => invoke<void>("auth_logout");

// === 账号完善(P1c:改密码 / 会话管理) ===

/** 修改密码:成功后服务端全端踢出并给本机签发新令牌对(Rust 侧自动替换)。 */
export const authChangePassword = (oldPassword: string, newPassword: string) =>
  invoke<AuthStatus>("auth_change_password", { oldPassword, newPassword });

/** 登录会话(= 有效 refresh token),current 标记本机。 */
export interface SessionInfo {
  id: number;
  device_id: string;
  device_name: string;
  created_ms: number;
  expires_ms: number;
  current: boolean;
}

export const authListSessions = () => invoke<SessionInfo[]>("auth_list_sessions");

/** 踢出指定会话(不能踢当前会话)。 */
export const authRevokeSession = (id: number) =>
  invoke<void>("auth_revoke_session", { id });

/** 退出其他所有设备,返回踢出数量。 */
export const authRevokeOthers = () => invoke<number>("auth_revoke_others");

// === 邮箱渠道(P1d:验证码/邮箱注册登录/找回/换绑/资料) ===

export const authRegisterEmail = (
  email: string,
  code: string,
  password: string,
  agreedAgreements?: AgreedAgreement[],
) =>
  invoke<AuthStatus>("auth_register_email", {
    email,
    code,
    password,
    ...(agreedAgreements?.length ? { agreedAgreements } : {}),
  });

export const authLoginEmail = (email: string, password: string) =>
  invoke<AuthStatus>("auth_login_email", { email, password });

/** 找回密码:验码 → 重置 → 服务端全端踢出(本机也需重新登录)。 */
export const authResetPassword = (email: string, code: string, newPassword: string) =>
  invoke<void>("auth_reset_password", { email, code, newPassword });

/** 绑定/换绑邮箱(需新邮箱验证码 + 当前密码)。 */
export const authBindEmail = (email: string, code: string, password: string) =>
  invoke<void>("auth_bind_email", { email, code, password });

export interface AccountProfile {
  user_id: string;
  username: string;
  display_name: string;
  bio: string;
  email: string | null;
  email_verified: boolean;
  created_ms: number;
  password_changed_ms: number | null;
  deletion_requested_ms: number | null;
}

export const authGetProfile = () => invoke<AccountProfile>("auth_get_profile");

/** 改资料:显示名/个性签名均可选更新(null = 保持)。 */
export const authUpdateProfile = (displayName: string | null, bio: string | null) =>
  invoke<void>("auth_update_profile", { displayName, bio });

/** 发邮箱验证码。purpose 加 "delete"(注销确认)。 */
export const authSendEmailCode = (
  email: string,
  purpose: "register" | "reset" | "bind" | "delete",
) => invoke<void>("auth_send_email_code", { email, purpose });

/** 申请注销:15 天冷静期,期间可撤销;到期云端数据级联删除。 */
export const authRequestDeletion = (password: string, code: string | null) =>
  invoke<void>("auth_request_deletion", { password, code });

/** 撤销注销申请。 */
export const authCancelDeletion = (password: string) =>
  invoke<void>("auth_cancel_deletion", { password });

// === 头像 + 数据导出(P1d) ===

/** 上传/替换头像(本地图片路径;JPG/PNG ≤2MB,后端魔法字节核验)。 */
export const authSetAvatar = (path: string) =>
  invoke<void>("auth_set_avatar", { path });

/** 取头像;成功返回 data: URL(直接 <img src>),无头像返回 null。 */
export const authGetAvatar = () => invoke<string | null>("auth_get_avatar");

/** 移除头像(幂等)。 */
export const authDeleteAvatar = () => invoke<void>("auth_delete_avatar");

/** 导出账号全部云端数据为 JSON(path 由保存对话框取得)。 */
export const authExportData = (path: string) =>
  invoke<void>("auth_export_data", { path });

// === 登录记录(P1d) ===

export interface LoginLogItem {
  created_ms: number;
  device_id: string;
  device_name: string;
  ip: string;
  method: string;
  ok: boolean;
  detail: string;
}

/** 本人最近 50 条登录记录(含失败)。 */
export const authGetLoginLogs = () => invoke<LoginLogItem[]>("auth_get_login_logs");

/** 改用户名(验密码;其他设备下线,本机自动换新令牌)。 */
export const authUpdateUsername = (username: string, password: string) =>
  invoke<AuthStatus>("auth_update_username", { username, password });

// === 协议(合规批:登录前可读的公开协议 + 同意上报) ===

/** 公开协议清单项(每 type 只回当前 published 一条) */
export interface AgreementSummary {
  agreement_type: string;
  version: number;
  title: string;
  /** 英文标题(单版本双渲染;旧 server 无此字段 → undefined,按空回退 title) */
  title_en?: string;
  published_ms: number | null;
}

/** 协议全文(content_html 服务端渲染+净化;script/事件属性已转义为可见文本) */
export interface AgreementDetail {
  agreement_type: string;
  version: number;
  title: string;
  content_md: string;
  content_html: string;
  /** 英文版(单版本双渲染;旧 server 无此字段 → undefined,按空回退 zh) */
  title_en?: string;
  content_md_en?: string;
  content_html_en?: string;
  published_ms: number | null;
}

/** 同意项(协议类型 + 同意时的版本;服务端对照当前 published 校验) */
export interface AgreedAgreement {
  agreement_type: string;
  version: number;
}

/**
 * 当前已发布协议清单。fail-open 数据源:调用失败或返回空(服务端未发布)
 * → 调用方隐藏勾选行,不阻塞登录/注册。
 */
export const agreementsList = () => invoke<AgreementSummary[]>("agreements_list");

/** 协议全文(agreementType 为 5 类 slug 之一)。 */
export const agreementGet = (agreementType: string) =>
  invoke<AgreementDetail>("agreement_get", { agreementType });

/** 登录态补报同意(注册后协议发新版,登录页重勾后补记留痕)。 */
export const agreementConsent = (items: AgreedAgreement[]) =>
  invoke<void>("agreement_consent", { items });

/** 监听后台自动同步结果(设置页展示"最近自动同步");返回取消监听函数。 */
export const onAutoSync = (cb: (e: AutoSyncEvent) => void) =>
  listen<AutoSyncEvent>("sync://auto", (ev) => cb(ev.payload));

// === Export(xlsx) ===

/** 导出一行(展示字段全部本地化/格式化后传入;Rust 不做 i18n) */
export interface ExportRow {
  title: string;
  project: string;
  priority: string;
  dueDate: string;
  /** 预计番茄数:数字(v1 estimated_pomodoros,Excel 可直接求和) */
  estimated: number;
  tags: string;
  subtasks: string;
  status: string;
}

/**
 * 任务清单导出 .xlsx(v1 exportTasksToExcel;9 列/表头灰底加粗/自动换行)。
 * `path` 由调用方用 save 对话框取得;`headers` 为 9 个本地化列名。
 */
export const exportTasksXlsx = (
  path: string,
  sheetName: string,
  headers: string[],
  rows: ExportRow[],
) => invoke<void>("export_tasks_xlsx", { path, sheetName, headers, rows });

// === conflict_log(P2 冲突可视化) ===

export interface ConflictLogItem {
  entity: string;
  entity_id: string;
  entity_title: string;
  direction: "overrode" | "lost";
  remote_device: string;
  local_updated_ms: number;
  remote_updated_ms: number;
  occurred_at_ms: number;
}

/** 最近 N 条冲突记录(时间倒序)。 */
export const listConflicts = (limit = 50) =>
  invoke<ConflictLogItem[]>("list_conflicts", { limit });

/** 当前冲突记录总数。 */
export const countConflicts = () => invoke<number>("count_conflicts");

/** 清空全部冲突记录。 */
export const clearConflicts = () => invoke<void>("clear_conflicts");

// === Trash(P2+ 垃圾箱 UI) ===

/** 列出已软删除的任务(按删除时间倒序)。 */
export const listDeletedTasks = () => invoke<TaskView[]>("list_deleted_tasks");

/** 还原软删除的任务(同步给其他端收敛)。 */
export const restoreTask = (id: string) =>
  invoke<void>("restore_task", { id });

/** 硬删除任务(从 DB 物理删除,不可恢复)。 */
export const purgeTask = (id: string) =>
  invoke<void>("purge_task", { id });

// === Migration(离线数据迁移,2026-11-20) ===

/** 单类实体的导入计数(Rust migration::KindCounts 镜像) */
export interface MigrationKindCounts {
  total: number;
  applied: number;
  skipped_invalid: number;
  skipped_error: number;
  first_error: string | null;
}

/** core::migration::ImportReport 镜像(12 类实体 + 单行配置 + 主题) */
export interface MigrationImportReport {
  projects: MigrationKindCounts;
  tags: MigrationKindCounts;
  tasks: MigrationKindCounts;
  task_tags: MigrationKindCounts;
  subtasks: MigrationKindCounts;
  pomodoros: MigrationKindCounts;
  mottos: MigrationKindCounts;
  journals: MigrationKindCounts;
  daily_reviews: MigrationKindCounts;
  weekly_reviews: MigrationKindCounts;
  monthly_reviews: MigrationKindCounts;
  yearly_reviews: MigrationKindCounts;
  notification_template: MigrationKindCounts;
  theme_present: boolean;
}

/** 导出成功摘要(前端只用于展示文案) */
export interface MigrationExportSummary {
  path: string;
  rows: number;
}

/** 导入结果:逐类报告 + 文件携带的主题 blob(原样交 theme 层校验回填) */
export interface MigrationImportResult {
  report: MigrationImportReport;
  theme: unknown | null;
}

/** 导出迁移 JSON(JSON 是迁移真源,可导回;theme 为当前 localStorage blob) */
export const exportMigrationJson = (path: string, theme: unknown) =>
  invoke<MigrationExportSummary>("export_migration_json", { path, theme });

/** 导出迁移 xlsx(13 sheet 只读快照,人看,不可导回) */
export const exportMigrationXlsx = (path: string) =>
  invoke<MigrationExportSummary>("export_migration_xlsx", { path });

/** 导入迁移文件(按 id upsert 覆盖/其余保留/归账本机/全部标 pending) */
export const importMigration = (path: string) =>
  invoke<MigrationImportResult>("import_migration", { path });

// === 品牌本地化(时笺/PomoFlow) ===

/** 推送展示语言给 Rust:托盘菜单/tooltip、AUMID 通知签名、display_lang 落盘(App.svelte $effect) */
export const setDisplayLang = (lang: string) =>
  invoke<void>("set_display_lang", { lang });

/** 原生窗口标题跟随页面 <title>(tauri 2 的 on_document_title_changed 对 conf 窗口不可用) */
export const setWindowTitle = (title: string) =>
  invoke<void>("set_window_title", { title });
