export type Role =
  | 'analyst'
  | 'user_operator'
  | 'membership_operator'
  | 'auditor'
  | 'security_admin'
  | 'emergency_admin'

export type Permission =
  | 'dashboard:read'
  | 'users:read'
  | 'users:ban'
  | 'users:revoke_sessions'
  | 'membership:read'
  | 'membership:write'
  | 'audit:read'
  | 'audit:export'
  | 'admin:grant'
  | 'releases:manage'
  | 'agreements:manage'

// ---- App 协议管理(P5 商店合规,2027-01-02)----

export type AgreementType =
  | 'service_agreement'
  | 'privacy_policy'
  | 'collection_list'
  | 'sdk_shared_list'
  | 'permissions_guide'

/** 状态机 draft→published→retired;无 unpublish,纠错 = 发布新版本 */
export type AgreementStatus = 'draft' | 'published' | 'retired'

export interface Agreement {
  id: string
  agreement_type: AgreementType
  version: number
  title: string
  content_md: string
  /** 服务端 pulldown-cmark 渲染(raw HTML 已转义),后管只用于预览 */
  content_html: string
  /** 英文版(单版本双渲染):publish 校验非空,保证已发布必双语齐全 */
  title_en: string
  content_md_en: string
  content_html_en: string
  status: AgreementStatus
  created_ms: number
  published_ms: number | null
}

export interface AgreementList {
  items: Agreement[]
}

export interface AdminIdentity {
  issuer: string
  subject: string
  display_name: string
  role: Role
}

export interface AdminSession {
  user: AdminIdentity
  permissions: Permission[]
  session_expires_ms: number
}

export interface Page<T> {
  items: T[]
  total: number
}

export interface DashboardData {
  range: { from: string; to: string; granularity: 'day' | 'week' | 'month'; timezone: string }
  generated_at_ms: number
  source_updated_at_ms: number | null
  stale: boolean
  metrics: {
    total_users: number
    new_users: number
    active_users: number
    // dau/wau/mau、留存、pulled 需要行为明细(Analytics 服务,P4 后续),
    // 未上线期间 BFF 置 null,前端渲染 "—"
    dau: number | null
    wau: number | null
    mau: number | null
    d1_retention: number | null
    d7_retention: number | null
    d30_retention: number | null
    pushed_changes: number
    pulled_changes: number | null
    sync_users: number
    sync_devices: number
  }
  trends: Array<{
    bucket: string
    new_users: number
    active_users: number
    pushed_changes: number
    pulled_changes: number | null
  }>
}

export interface UserListItem {
  id: string
  username: string
  display_name: string
  masked_email: string | null
  email_verified: boolean
  status: 'active' | 'banned' | 'deletion_pending'
  created_ms: number
  last_login_ms: number | null
  last_sync_ms: number | null
  membership: { level: string; status: string; ends_ms: number | null } | null
}

export interface UserSession {
  id: number
  device_id: string
  device_name: string
  created_ms: number
  expires_ms: number
  revoked_ms: number | null
}

export interface LoginLog {
  id: number
  device_id: string
  device_name: string
  masked_ip: string
  method: string
  ok: boolean
  detail: string
  created_ms: number
}

export interface SyncEntityMetadata {
  entity: string
  record_count: number
  latest_revision: number
  latest_updated_ms: number
}

export interface SyncMetadata {
  device_count: number
  change_count: number
  latest_seq: number | null
  last_sync_ms: number | null
  entities: SyncEntityMetadata[]
}

export interface UserDetail {
  profile: UserListItem & { deletion_requested_ms: number | null; ban_reason: string }
  sessions: UserSession[]
  login_logs: LoginLog[]
  sync: SyncMetadata
  operations: AuditRecord[]
}

export interface Membership {
  user_id: string
  username: string
  masked_email: string | null
  level: string
  status: 'active' | 'expired' | 'none'
  starts_ms: number | null
  ends_ms: number | null
  source: string
  entitlements: Record<string, string | number | boolean>
  updated_ms: number | null
  updated_by: string
}

export interface MembershipChange {
  id: number
  user_id: string
  change_type: 'grant' | 'level_change' | 'entitlement_change' | 'renew'
  before: Record<string, unknown>
  after: Record<string, unknown>
  reason: string
  actor: string
  result: string
  created_ms: number
}

export interface AuditRecord {
  id: number
  request_id: string
  actor_issuer: string
  actor_subject: string
  actor_role: Role | ''
  ip: string
  module: string
  action: string
  target_type: string
  target_id: string
  result: 'ok' | 'denied' | 'error'
  reason: string
  detail: Record<string, unknown>
  created_ms: number
}

export interface AdminUser extends AdminIdentity {
  status: 'active' | 'disabled'
  created_ms: number
  updated_ms: number
  last_login_ms: number | null
}

// ---- 发布分发(ADR-013)----

export type ReleasePlatform = 'windows' | 'linux' | 'mac' | 'ios' | 'android' | 'harmony'

export type ReleaseStatus = 'draft' | 'published' | 'unpublished'

/** 单平台资产上架状态:listed = 官网/更新清单可见;unlisted = 该平台单独隐藏 */
export type ReleaseAssetStatus = 'listed' | 'unlisted'

export interface ReleaseAsset {
  id: string
  platform: ReleasePlatform
  filename: string
  size_bytes: number
  sha256: string
  download_count: number
  created_ms: number
  status: ReleaseAssetStatus
  /** 公开下载相对路径,拼 download_base_url 得完整链接 */
  download_path: string
}

export interface Release {
  id: string
  version: string
  notes: string
  status: ReleaseStatus
  created_ms: number
  published_ms: number | null
  assets: ReleaseAsset[]
}

export interface ReleaseList {
  items: Release[]
  download_base_url: string
}
