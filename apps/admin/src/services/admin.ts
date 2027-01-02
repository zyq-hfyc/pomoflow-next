import { apiFetch } from './api'
import type {
  AdminUser,
  Agreement,
  AgreementList,
  AgreementType,
  AuditRecord,
  DashboardData,
  Membership,
  MembershipChange,
  Page,
  Release,
  ReleaseAsset,
  ReleaseList,
  Role,
  UserDetail,
  UserListItem,
} from '../types'

function queryString(params: Record<string, string | number | boolean | undefined>): string {
  const query = new URLSearchParams()
  for (const [key, value] of Object.entries(params)) {
    if (value !== undefined && value !== '') query.set(key, String(value))
  }
  const text = query.toString()
  return text ? `?${text}` : ''
}

export function getDashboard(params: { from?: string; to?: string; granularity?: string } = {}) {
  return apiFetch<DashboardData>(`/api/dashboard${queryString(params)}`)
}

export function listUsers(params: Record<string, string | number | boolean | undefined> = {}) {
  return apiFetch<Page<UserListItem>>(`/api/users${queryString(params)}`)
}

export function getUser(userID: string) {
  return apiFetch<UserDetail>(`/api/users/${encodeURIComponent(userID)}`)
}

export function banUser(userID: string, reason: string) {
  return apiFetch<void>(`/api/users/${encodeURIComponent(userID)}/ban`, {
    method: 'POST', body: { reason },
  })
}

export function unbanUser(userID: string, reason: string) {
  return apiFetch<void>(`/api/users/${encodeURIComponent(userID)}/unban`, {
    method: 'POST', body: { reason },
  })
}

export function revokeUserSessions(userID: string, sessionID?: number) {
  return apiFetch<{ revoked: number }>(`/api/users/${encodeURIComponent(userID)}/sessions/revoke`, {
    method: 'POST', body: sessionID ? { session_id: sessionID } : {},
  })
}

export function listMemberships(params: Record<string, string | number | boolean | undefined> = {}) {
  return apiFetch<Page<Membership>>(`/api/memberships${queryString(params)}`)
}

export function changeMembershipLevel(userID: string, level: string, endsMS: number | null, reason: string) {
  return apiFetch<Membership>(`/api/memberships/${encodeURIComponent(userID)}/level`, {
    method: 'POST', body: { level, ends_ms: endsMS, reason },
  })
}

export function adjustEntitlement(userID: string, key: string, value: string | number | boolean, reason: string) {
  return apiFetch<Membership>(`/api/memberships/${encodeURIComponent(userID)}/entitlement`, {
    method: 'POST', body: { key, value, reason },
  })
}

export function renewMembership(userID: string, days: number, reason: string) {
  return apiFetch<Membership>(`/api/memberships/${encodeURIComponent(userID)}/renew`, {
    method: 'POST', body: { days, reason },
  })
}

export function listMembershipChanges(params: Record<string, string | number | boolean | undefined> = {}) {
  return apiFetch<Page<MembershipChange>>(`/api/memberships/changes${queryString(params)}`)
}

export function listAudit(params: Record<string, string | number | boolean | undefined> = {}) {
  return apiFetch<Page<AuditRecord>>(`/api/audit${queryString(params)}`)
}

export function listAdminUsers() {
  return apiFetch<AdminUser[]>('/api/admin-users')
}

export function grantAdminRole(input: {
  issuer: string
  subject: string
  display_name: string
  role: Role
  reason: string
}) {
  return apiFetch<AdminUser>('/api/admin-users/role', { method: 'POST', body: { ...input } })
}

export function setAdminStatus(issuer: string, subject: string, status: 'active' | 'disabled', reason: string) {
  return apiFetch<AdminUser>('/api/admin-users/status', {
    method: 'POST', body: { issuer, subject, status, reason },
  })
}

// ---- 发布分发(ADR-013)----

export function listReleases() {
  return apiFetch<ReleaseList>('/api/releases')
}

export function createRelease(version: string, notes: string) {
  return apiFetch<Release>('/api/releases', { method: 'POST', body: { version, notes } })
}

/**
 * 上传安装包:File 以 Blob 原样穿透 apiFetch(不设 Content-Type),
 * BFF 流式转发 sync-server;展示名走 query。
 */
export function uploadReleaseAsset(releaseID: string, platform: string, file: File) {
  const query = new URLSearchParams({ platform, filename: file.name })
  return apiFetch<ReleaseAsset>(
    `/api/releases/${encodeURIComponent(releaseID)}/assets?${query.toString()}`,
    { method: 'POST', body: file },
  )
}

export function publishRelease(releaseID: string) {
  return apiFetch<{ id: string; status: string }>(
    `/api/releases/${encodeURIComponent(releaseID)}/publish`,
    { method: 'POST', body: {} },
  )
}

export function unpublishRelease(releaseID: string) {
  return apiFetch<{ id: string; status: string }>(
    `/api/releases/${encodeURIComponent(releaseID)}/unpublish`,
    { method: 'POST', body: {} },
  )
}

export function deleteRelease(releaseID: string) {
  return apiFetch<{ ok: boolean }>(`/api/releases/${encodeURIComponent(releaseID)}`, {
    method: 'DELETE',
  })
}

export function deleteReleaseAsset(releaseID: string, assetID: string) {
  return apiFetch<{ ok: boolean }>(
    `/api/releases/${encodeURIComponent(releaseID)}/assets/${encodeURIComponent(assetID)}`,
    { method: 'DELETE' },
  )
}

/** 单平台资产上/下架:版本状态不动,只对官网/更新清单/下载显隐该平台 */
export function setReleaseAssetStatus(releaseID: string, assetID: string, action: 'list' | 'unlist') {
  return apiFetch<{ id: string; status: string }>(
    `/api/releases/${encodeURIComponent(releaseID)}/assets/${encodeURIComponent(assetID)}/${action}`,
    { method: 'POST', body: {} },
  )
}

// ---- App 协议管理(P5 合规,2027-01-02)----
// 状态机 draft→published→retired 由 sync-server 裁决:无 unpublish,
// published/retired 不可改不可删(上游 409),纠错 = 创建新版本并发布。

export function listAgreements() {
  return apiFetch<AgreementList>('/api/agreements')
}

export function createAgreement(
  agreementType: AgreementType,
  title: string,
  contentMd: string,
  titleEn: string,
  contentMdEn: string,
) {
  return apiFetch<Agreement>('/api/agreements', {
    method: 'POST',
    body: {
      agreement_type: agreementType,
      title,
      content_md: contentMd,
      title_en: titleEn,
      content_md_en: contentMdEn,
    },
  })
}

export function updateAgreement(
  agreementID: string,
  patch: {
    title?: string
    content_md?: string
    title_en?: string
    content_md_en?: string
  },
) {
  return apiFetch<Agreement>(`/api/agreements/${encodeURIComponent(agreementID)}`, {
    method: 'PUT',
    body: patch,
  })
}

export function publishAgreement(agreementID: string, reason: string) {
  return apiFetch<{ id: string; agreement_type: string; version: number; status: string }>(
    `/api/agreements/${encodeURIComponent(agreementID)}/publish`,
    { method: 'POST', body: { reason } },
  )
}

export function deleteAgreement(agreementID: string, reason: string) {
  return apiFetch<{ ok: boolean }>(`/api/agreements/${encodeURIComponent(agreementID)}`, {
    method: 'DELETE',
    body: { reason },
  })
}
