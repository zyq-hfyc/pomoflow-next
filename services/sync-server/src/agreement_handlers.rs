//! App 协议配置与发布(P5 商店合规前置,2027-01-02)。
//!
//! 5 类协议(用户服务协议/隐私政策/收集清单/SDK 清单/权限说明)走
//! `draft → published → retired` 生命周期,形态仿 release_handlers(ADR-013),
//! 关键差异:**无 unpublish、published/retired 不可删不可改** —— 已生效协议
//! 必须始终存在一份(端上登录页勾选/移动端首启门依赖),纠错 = 发布新版本。
//!
//! 三个消费面:
//! - 公开 `/api/public/agreements*`(无鉴权):端上拉取当前生效版 + view
//!   HTML 阅读页(商店审核直接给 URL;官网页脚链接);
//! - 内部 `/internal/agreements*`(service token):后管 BFF 代理面;
//! - auth `/v1/auth/agreements/*`(JWT):登录态同意留痕补报/查询。
//!
//! 正文唯一真源是 `content_md`;`content_html` 在创建/更新 draft 时由
//! `render_markdown` 渲染并持久化(raw HTML 降级转义,见函数注释)。
//! 启动时 `seed_if_empty` 把 `agreements/*.md` 底稿注入为 draft v1,
//! 管理员在后管审阅后发布 —— **git 内 md 是审阅底稿,线上以后管库为准**。

use std::collections::HashMap;

use axum::extract::{Path, State};
use axum::http::{header, HeaderMap, StatusCode};
use axum::response::{IntoResponse, Response};
use axum::routing::{get, post, put};
use axum::{Json, Router};
use pulldown_cmark::{html::push_html, Event, Options, Parser};
use serde::{Deserialize, Serialize};
use serde_json::json;

use crate::auth_handlers::{self, AuthenticatedUser};
use crate::errors::ApiErr;
use crate::state::AppState;

/// 协议展示上限:内容 512KB、标题 200 字(对齐 core validate 的标题上限口径)。
const MAX_CONTENT_BYTES: usize = 512 * 1024;
const MAX_TITLE_CHARS: usize = 200;
const AGREEMENTS_LIST_LIMIT: i64 = 200;

// ============ 类型解析 ============

/// 5 类协议 slug(schema CHECK 同步维护)。
fn parse_type(s: &str) -> Option<&'static str> {
    match s {
        "service_agreement" => Some("service_agreement"),
        "privacy_policy" => Some("privacy_policy"),
        "collection_list" => Some("collection_list"),
        "sdk_shared_list" => Some("sdk_shared_list"),
        "permissions_guide" => Some("permissions_guide"),
        _ => None,
    }
}

// ============ Markdown → 净化 HTML ============

/// md → HTML。安全策略:raw HTML(块级 `Event::Html` / 内联 `Event::InlineHtml`)
/// 降级为纯文本事件,`push_html` 对 Text 统一转义 —— 标签变成**可见的转义文本**
/// (内容不静默丢失,`<script>`/`onerror`/`javascript:` 全部失效);HTML 注释
/// 本就不渲染,直接剥除。协议正文约定只用标题/表格/列表/粗体,净化是兜底防线。
pub(crate) fn render_markdown(md: &str) -> String {
    let parser = Parser::new_ext(md, Options::ENABLE_TABLES).filter_map(|ev| match ev {
        Event::Html(h) | Event::InlineHtml(h) => {
            if h.trim_start().starts_with("<!--") {
                None
            } else {
                Some(Event::Text(h))
            }
        }
        other => Some(other),
    });
    let mut out = String::new();
    push_html(&mut out, parser);
    out
}

/// 取正文首个一级标题作展示标题(seed 与后管标题留空时兜底)。
fn title_from_md(md: &str) -> String {
    md.lines()
        .filter_map(|l| l.trim().strip_prefix("# "))
        .map(str::trim)
        .next()
        .filter(|s| !s.is_empty())
        .unwrap_or("未命名协议")
        .to_string()
}

/// 极简 HTML 阅读页(view 端点):商店审核直接访问的 URL,自带内联样式,
/// 不依赖官网静态资源。`title`/日期为本服务生成的受控内容,`body_html`
/// 已经 render_markdown 净化。
fn view_page(title: &str, version: i32, published_ms: Option<i64>, body_html: &str) -> String {
    let date = published_ms
        .and_then(chrono::DateTime::from_timestamp_millis)
        .map(|t| t.format("%Y-%m-%d").to_string())
        .unwrap_or_default();
    format!(
        r#"<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>{title} · PomoFlow</title>
<style>
body {{ margin: 0; background: #fbfaf8; color: #26221e; line-height: 1.75;
  font-family: 'Inter', 'Noto Sans SC', 'PingFang SC', 'Microsoft YaHei', system-ui, sans-serif; }}
main {{ max-width: 44rem; margin-inline: auto; padding: 3rem 1.25rem 5rem; }}
h1 {{ font-size: 1.9rem; letter-spacing: -0.015em; }}
h2 {{ margin-top: 2.2rem; font-size: 1.2rem; }}
p, li {{ color: #3f3b36; }}
.meta {{ color: #78716c; font-size: 0.9rem; }}
table {{ border-collapse: collapse; width: 100%; margin: 1rem 0; }}
th, td {{ border: 1px solid #d6d3d1; padding: 0.4rem 0.6rem; text-align: left;
  font-size: 0.92rem; vertical-align: top; }}
th {{ background: #f5f5f4; }}
code {{ background: #f5f5f4; padding: 0.1rem 0.3rem; border-radius: 4px; }}
</style>
</head>
<body>
<main>
<h1>{title}</h1>
<p class="meta">版本:v{version} · 生效日期:{date}</p>
{body_html}
</main>
</body>
</html>"#
    )
}

// ============ JSON 形状 ============

#[derive(Debug, Serialize)]
struct AgreementJson {
    id: String,
    agreement_type: String,
    version: i32,
    title: String,
    content_md: String,
    content_html: String,
    status: String,
    created_ms: i64,
    published_ms: Option<i64>,
}

#[derive(Serialize)]
struct AgreementListResponse {
    items: Vec<AgreementJson>,
}

#[derive(Deserialize)]
struct CreateAgreementBody {
    agreement_type: String,
    /// 留空时取正文首个一级标题
    #[serde(default)]
    title: String,
    content_md: String,
}

#[derive(Deserialize)]
struct UpdateAgreementBody {
    #[serde(default)]
    title: Option<String>,
    #[serde(default)]
    content_md: Option<String>,
}

#[derive(Serialize)]
struct PublishAgreementResponse {
    id: String,
    agreement_type: String,
    version: i32,
    status: String,
    published_ms: i64,
}

#[derive(Serialize)]
struct PublicSummary {
    agreement_type: &'static str,
    version: i32,
    title: String,
    published_ms: Option<i64>,
}

#[derive(Serialize)]
struct PublicListResponse {
    items: Vec<PublicSummary>,
}

#[derive(Serialize)]
struct PublicDetail {
    agreement_type: &'static str,
    version: i32,
    title: String,
    content_md: String,
    content_html: String,
    published_ms: Option<i64>,
}

// ============ 路由 ============

/// 管理面(并入 /internal,由 main.rs 的 service-token route_layer 覆盖)。
pub fn internal_router() -> Router<AppState> {
    Router::new()
        .route(
            "/internal/agreements",
            get(list_agreements).post(create_agreement),
        )
        .route(
            "/internal/agreements/{id}",
            put(update_agreement).delete(delete_agreement),
        )
        .route("/internal/agreements/{id}/publish", post(publish_agreement))
}

/// 公开面(无鉴权只读):端上登录前就要拉协议,不能设鉴权。
pub fn public_router() -> Router<AppState> {
    Router::new()
        .route("/api/public/agreements", get(public_list))
        .route("/api/public/agreements/{ty}", get(public_detail))
        .route("/api/public/agreements/{ty}/view", get(public_view))
}

// ============ 管理面 handlers ============

/// 全状态版本列表(管理台;发布频率极低,固定上限不分页)。
async fn list_agreements(
    State(app): State<AppState>,
) -> Result<Json<AgreementListResponse>, ApiErr> {
    type Row = (
        String,
        String,
        i32,
        String,
        String,
        String,
        String,
        i64,
        Option<i64>,
    );
    let rows: Vec<Row> = sqlx::query_as(
        "SELECT id, agreement_type, version, title, content_md, content_html, status, \
         created_ms, published_ms FROM agreements \
         ORDER BY agreement_type, version DESC LIMIT $1",
    )
    .bind(AGREEMENTS_LIST_LIMIT)
    .fetch_all(&app.pool)
    .await
    .map_err(ApiErr::db)?;

    let items = rows
        .into_iter()
        .map(
            |(
                id,
                agreement_type,
                version,
                title,
                content_md,
                content_html,
                status,
                created_ms,
                published_ms,
            )| AgreementJson {
                id,
                agreement_type,
                version,
                title,
                content_md,
                content_html,
                status,
                created_ms,
                published_ms,
            },
        )
        .collect();
    Ok(Json(AgreementListResponse { items }))
}

/// 建 draft:版本号 type 内自增(服务端分配 MAX+1),渲染 html 后落库。
async fn create_agreement(
    State(app): State<AppState>,
    Json(body): Json<CreateAgreementBody>,
) -> Result<(StatusCode, Json<AgreementJson>), ApiErr> {
    let ty = parse_type(body.agreement_type.trim()).ok_or_else(|| {
        ApiErr::bad_request(
            "INVALID_AGREEMENT_TYPE",
            "agreement_type 非法,合法值:service_agreement/privacy_policy/collection_list/sdk_shared_list/permissions_guide",
        )
    })?;
    let md = body.content_md.trim().to_string();
    validate_content(&md)?;
    let title = resolve_title(&body.title, &md);

    let id = uuid::Uuid::new_v4().to_string();
    let now = chrono::Utc::now().timestamp_millis();
    let html = render_markdown(&md);
    type Row = (
        String,
        String,
        i32,
        String,
        String,
        String,
        String,
        i64,
        Option<i64>,
    );
    let row: Row = sqlx::query_as(
        "INSERT INTO agreements \
            (id, agreement_type, version, title, content_md, content_html, status, created_ms) \
         SELECT $1, $2, COALESCE(MAX(version), 0) + 1, $3, $4, $5, 'draft', $6 \
         FROM agreements WHERE agreement_type = $2 \
         RETURNING id, agreement_type, version, title, content_md, content_html, status, \
                   created_ms, published_ms",
    )
    .bind(&id)
    .bind(ty)
    .bind(&title)
    .bind(&md)
    .bind(&html)
    .bind(now)
    .fetch_one(&app.pool)
    .await
    .map_err(ApiErr::db)?;
    Ok((StatusCode::CREATED, Json(row_to_json(row))))
}

/// 更新 draft(仅 draft 可改;published/retired 不可变 —— 协议历史必须可信)。
async fn update_agreement(
    State(app): State<AppState>,
    Path(id): Path<String>,
    Json(body): Json<UpdateAgreementBody>,
) -> Result<Json<AgreementJson>, ApiErr> {
    let cur: Option<(String, String)> = sqlx::query_as(
        "SELECT title, content_md FROM agreements WHERE id = $1 AND status = 'draft'",
    )
    .bind(&id)
    .fetch_optional(&app.pool)
    .await
    .map_err(ApiErr::db)?;
    let Some((cur_title, cur_md)) = cur else {
        return Err(match draft_or_other_status(&app, &id).await? {
            Some(_) => ApiErr::conflict(
                "AGREEMENT_IMMUTABLE",
                "仅草稿可修改;已发布协议不可变,纠错请创建新版本",
            ),
            None => ApiErr::not_found("协议版本不存在"),
        });
    };
    let md = match body.content_md {
        Some(v) => {
            let v = v.trim().to_string();
            validate_content(&v)?;
            v
        }
        None => cur_md,
    };
    // 标题未传 → 保留原标题;传了(含空串)→ resolve_title 兜底 md 一级标题
    let title = match body.title {
        Some(ref t) => resolve_title(t, &md),
        None => cur_title,
    };
    let html = render_markdown(&md);
    let updated = sqlx::query(
        "UPDATE agreements SET title = $2, content_md = $3, content_html = $4 \
         WHERE id = $1 AND status = 'draft'",
    )
    .bind(&id)
    .bind(&title)
    .bind(&md)
    .bind(&html)
    .execute(&app.pool)
    .await
    .map_err(ApiErr::db)?;
    if updated.rows_affected() == 0 {
        return Err(ApiErr::not_found("协议版本不存在"));
    }
    fetch_agreement(&app, &id).await.map(Json)
}

/// 发布(仅 draft):事务内同 type 旧 published → retired,目标 → published。
/// 发布即生效,published_ms 只记首次发布时间。
async fn publish_agreement(
    State(app): State<AppState>,
    Path(id): Path<String>,
) -> Result<Json<PublishAgreementResponse>, ApiErr> {
    let mut tx = app.pool.begin().await.map_err(ApiErr::db)?;
    let cur: Option<(String, String)> =
        sqlx::query_as("SELECT agreement_type, status FROM agreements WHERE id = $1 FOR UPDATE")
            .bind(&id)
            .fetch_optional(&mut *tx)
            .await
            .map_err(ApiErr::db)?;
    let Some((ty, status)) = cur else {
        return Err(ApiErr::not_found("协议版本不存在"));
    };
    if status != "draft" {
        return Err(ApiErr::conflict(
            "AGREEMENT_NOT_DRAFT",
            "仅草稿可发布;该版本已发布或已退役",
        ));
    }
    let now = chrono::Utc::now().timestamp_millis();
    sqlx::query(
        "UPDATE agreements SET status = 'retired' \
         WHERE agreement_type = $1 AND status = 'published'",
    )
    .bind(&ty)
    .execute(&mut *tx)
    .await
    .map_err(ApiErr::db)?;
    let row: (i32, i64) = sqlx::query_as(
        "UPDATE agreements SET status = 'published', published_ms = COALESCE(published_ms, $2) \
         WHERE id = $1 RETURNING version, published_ms",
    )
    .bind(&id)
    .bind(now)
    .fetch_one(&mut *tx)
    .await
    .map_err(ApiErr::db)?;
    tx.commit().await.map_err(ApiErr::db)?;
    Ok(Json(PublishAgreementResponse {
        id,
        agreement_type: ty,
        version: row.0,
        status: "published".to_string(),
        published_ms: row.1,
    }))
}

/// 删除(仅 draft):published/retired 保留 —— retired 行是同意留痕的回溯依据。
async fn delete_agreement(
    State(app): State<AppState>,
    Path(id): Path<String>,
) -> Result<StatusCode, ApiErr> {
    match draft_or_other_status(&app, &id).await? {
        None => Err(ApiErr::not_found("协议版本不存在")),
        Some(s) if s == "draft" => {
            sqlx::query("DELETE FROM agreements WHERE id = $1")
                .bind(&id)
                .execute(&app.pool)
                .await
                .map_err(ApiErr::db)?;
            Ok(StatusCode::NO_CONTENT)
        }
        Some(_) => Err(ApiErr::conflict(
            "AGREEMENT_IMMUTABLE",
            "已生效/已退役协议不可删除,纠错请发布新版本",
        )),
    }
}

// ============ 公开面 handlers ============

/// 当前各 type 的 published 清单(每 type 至多一条,状态机保证)。
async fn public_list(State(app): State<AppState>) -> Result<Json<PublicListResponse>, ApiErr> {
    let rows: Vec<(String, i32, String, Option<i64>)> = sqlx::query_as(
        "SELECT agreement_type, version, title, published_ms FROM agreements \
         WHERE status = 'published' ORDER BY agreement_type",
    )
    .fetch_all(&app.pool)
    .await
    .map_err(ApiErr::db)?;
    // type slug 从库里读出后映射回 &'static str(库内容受 CHECK 约束,必命中)
    let items = rows
        .into_iter()
        .map(|(ty, version, title, published_ms)| PublicSummary {
            agreement_type: parse_type(&ty).unwrap_or("service_agreement"),
            version,
            title,
            published_ms,
        })
        .collect();
    Ok(Json(PublicListResponse { items }))
}

/// 当前生效版全文(端上渲染 content_html;content_md 备用)。
async fn public_detail(
    State(app): State<AppState>,
    Path(ty): Path<String>,
) -> Result<Json<PublicDetail>, ApiErr> {
    let ty = require_type(&ty)?;
    let row: Option<(i32, String, String, String, Option<i64>)> = sqlx::query_as(
        "SELECT version, title, content_md, content_html, published_ms \
         FROM agreements WHERE agreement_type = $1 AND status = 'published'",
    )
    .bind(ty)
    .fetch_optional(&app.pool)
    .await
    .map_err(ApiErr::db)?;
    let Some((version, title, md, html, published_ms)) = row else {
        return Err(ApiErr::not_found("该协议暂无已发布版本"));
    };
    Ok(Json(PublicDetail {
        agreement_type: ty,
        version,
        title,
        content_md: md,
        content_html: html,
        published_ms,
    }))
}

/// 极简 HTML 阅读页(商店审核直接给这个 URL)。
async fn public_view(
    State(app): State<AppState>,
    Path(ty): Path<String>,
) -> Result<Response, ApiErr> {
    let ty = require_type(&ty)?;
    let row: Option<(String, i32, String, String, Option<i64>)> = sqlx::query_as(
        "SELECT title, version, content_md, content_html, published_ms FROM agreements \
         WHERE agreement_type = $1 AND status = 'published'",
    )
    .bind(ty)
    .fetch_optional(&app.pool)
    .await
    .map_err(ApiErr::db)?;
    let Some((title, version, md, html, published_ms)) = row else {
        return Err(ApiErr::not_found("该协议暂无已发布版本"));
    };
    let title = if title.trim().is_empty() {
        title_from_md(&md)
    } else {
        title
    };
    let page = view_page(&title, version, published_ms, &html);
    Ok((
        StatusCode::OK,
        [(header::CONTENT_TYPE, "text/html; charset=utf-8")],
        page,
    )
        .into_response())
}

// ============ 同意留痕(auth 面,复用 registration 校验语义)============

#[derive(Debug, Deserialize, Serialize)]
pub struct AgreedAgreementItem {
    pub agreement_type: String,
    pub version: i32,
}

#[derive(Deserialize)]
pub struct ConsentReportRequest {
    pub items: Vec<AgreedAgreementItem>,
}

#[derive(Deserialize, Serialize)]
struct ConsentItemJson {
    agreement_type: String,
    version: i32,
    agreed_ms: i64,
}

/// 对照当前 published 版本校验同意项(不写库)。
/// 宽容策略:未知 type 与尚无 published 的 type 一律忽略(不给探测面,旧客户端
/// 不被卡死);version 与当前 published 不一致 → 400 AGREEMENT_STALE。
/// 返回通过校验、应当写入的条目子集。
fn validate_items<'a>(
    published: &HashMap<String, i32>,
    items: &'a [AgreedAgreementItem],
) -> Result<Vec<&'a AgreedAgreementItem>, ApiErr> {
    let mut writable = Vec::new();
    for item in items {
        let Some(&current) = published.get(item.agreement_type.as_str()) else {
            continue;
        };
        if current != item.version {
            return Err(ApiErr::bad_request(
                "AGREEMENT_STALE",
                format!(
                    "协议 {} 已更新到 v{current},请重新阅读并同意最新版本",
                    item.agreement_type
                ),
            ));
        }
        writable.push(item);
    }
    Ok(writable)
}

async fn published_versions(pool: &sqlx::PgPool) -> Result<HashMap<String, i32>, ApiErr> {
    let rows: Vec<(String, i32)> =
        sqlx::query_as("SELECT agreement_type, version FROM agreements WHERE status = 'published'")
            .fetch_all(pool)
            .await
            .map_err(ApiErr::db)?;
    Ok(rows.into_iter().collect())
}

/// 同意留痕写库(agreed_ms 服务端时钟,客户端时钟不可信;三元组主键幂等)。
/// 调用方负责先 `validate_consents` —— 注册路径就是"先校验后建号"。
pub(crate) async fn write_consents(
    pool: &sqlx::PgPool,
    user_id: &str,
    items: &[&AgreedAgreementItem],
) -> Result<(), ApiErr> {
    let now = chrono::Utc::now().timestamp_millis();
    for item in items {
        sqlx::query(
            "INSERT INTO user_agreement_consents (user_id, agreement_type, version, agreed_ms) \
             VALUES ($1, $2, $3, $4) ON CONFLICT DO NOTHING",
        )
        .bind(user_id)
        .bind(&item.agreement_type)
        .bind(item.version)
        .bind(now)
        .execute(pool)
        .await
        .map_err(ApiErr::db)?;
    }
    Ok(())
}

/// 校验并落库(登录态补报端点用);注册路径分两步走(见 write_consents 注释)。
pub(crate) async fn record_consents(
    pool: &sqlx::PgPool,
    user_id: &str,
    items: &[AgreedAgreementItem],
) -> Result<(), ApiErr> {
    if items.is_empty() {
        return Ok(());
    }
    let published = published_versions(pool).await?;
    let writable = validate_items(&published, items)?;
    write_consents(pool, user_id, &writable).await
}

/// 仅校验不写库(注册路径在 INSERT users **之前**调用 —— 版本过期要在建号前
/// 拒绝,否则留下一个没有同意留痕的孤儿账号)。
pub(crate) async fn validate_consents(
    pool: &sqlx::PgPool,
    items: &[AgreedAgreementItem],
) -> Result<(), ApiErr> {
    if items.is_empty() {
        return Ok(());
    }
    let published = published_versions(pool).await?;
    validate_items(&published, items).map(|_| ())
}

/// POST /v1/auth/agreements/consent —— 登录态补报(版本升级重同意等场景)。
pub async fn report_consent(
    State(app): State<AppState>,
    headers: HeaderMap,
    Json(req): Json<ConsentReportRequest>,
) -> Result<Json<serde_json::Value>, ApiErr> {
    let user = auth_user(&app, &headers).await?;
    record_consents(&app.pool, user.id.as_str(), &req.items).await?;
    Ok(Json(json!({ "ok": true })))
}

/// GET /v1/auth/agreements/consents —— 本人同意记录(端上展示/排障)。
pub async fn list_consents(
    State(app): State<AppState>,
    headers: HeaderMap,
) -> Result<Json<serde_json::Value>, ApiErr> {
    let user = auth_user(&app, &headers).await?;
    let raw: Vec<(String, i32, i64)> = sqlx::query_as(
        "SELECT agreement_type, version, agreed_ms FROM user_agreement_consents \
         WHERE user_id = $1 ORDER BY agreed_ms, agreement_type",
    )
    .bind(user.id.as_str())
    .fetch_all(&app.pool)
    .await
    .map_err(ApiErr::db)?;
    let rows: Vec<ConsentItemJson> = raw
        .into_iter()
        .map(|(agreement_type, version, agreed_ms)| ConsentItemJson {
            agreement_type,
            version,
            agreed_ms,
        })
        .collect();
    Ok(Json(json!({ "items": rows })))
}

async fn auth_user(app: &AppState, headers: &HeaderMap) -> Result<AuthenticatedUser, ApiErr> {
    auth_handlers::authenticate_detailed(app, headers)
        .await
        .map_err(|(status, message)| ApiErr {
            status,
            code: if status == StatusCode::FORBIDDEN {
                "ACCOUNT_BANNED"
            } else {
                "UNAUTHORIZED"
            },
            message,
            retry_after_secs: None,
        })
}

// ============ seed(启动时注入审阅底稿)============

/// `agreements/*.md` 底稿(文件名 = type slug;git 内审阅源,线上以后管库为准)。
const SEED_DOCS: [(&str, &str); 5] = [
    (
        "service_agreement",
        include_str!("../agreements/service_agreement.md"),
    ),
    (
        "privacy_policy",
        include_str!("../agreements/privacy_policy.md"),
    ),
    (
        "collection_list",
        include_str!("../agreements/collection_list.md"),
    ),
    (
        "sdk_shared_list",
        include_str!("../agreements/sdk_shared_list.md"),
    ),
    (
        "permissions_guide",
        include_str!("../agreements/permissions_guide.md"),
    ),
];

/// 启动时幂等 seed:每 type 无任何行 → 注入 draft v1(渲染 html)。
/// ON CONFLICT DO NOTHING 保证多副本并发启动安全;失败只告警不阻断启动
/// (协议是运营内容,服务可用性优先,后管可随时手动创建)。
pub async fn seed_if_empty(pool: &sqlx::PgPool) {
    let mut seeded = 0usize;
    for (ty, md) in SEED_DOCS {
        let exists: bool =
            sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM agreements WHERE agreement_type = $1)")
                .bind(ty)
                .fetch_one(pool)
                .await
                .unwrap_or(false);
        if exists {
            continue;
        }
        let html = render_markdown(md);
        let result = sqlx::query(
            "INSERT INTO agreements \
                (id, agreement_type, version, title, content_md, content_html, status, created_ms) \
             VALUES ($1, $2, 1, $3, $4, $5, 'draft', $6) \
             ON CONFLICT (agreement_type, version) DO NOTHING",
        )
        .bind(uuid::Uuid::new_v4().to_string())
        .bind(ty)
        .bind(title_from_md(md))
        .bind(md)
        .bind(html)
        .bind(chrono::Utc::now().timestamp_millis())
        .execute(pool)
        .await;
        match result {
            Ok(r) if r.rows_affected() > 0 => seeded += 1,
            Ok(_) => {}
            Err(e) => log::warn!("agreement seed {ty} failed: {e}"),
        }
    }
    if seeded > 0 {
        log::info!("agreements seeded {seeded} draft version(s) from bundled documents");
    }
}

// ============ 私有工具 ============

fn validate_content(md: &str) -> Result<(), ApiErr> {
    if md.is_empty() {
        return Err(ApiErr::bad_request("EMPTY_CONTENT", "协议正文不能为空"));
    }
    if md.len() > MAX_CONTENT_BYTES {
        return Err(ApiErr::bad_request(
            "CONTENT_TOO_LARGE",
            format!("协议正文超过 {}KB 上限", MAX_CONTENT_BYTES / 1024),
        ));
    }
    Ok(())
}

/// 标题留空 → 正文首个一级标题兜底;超长截断校验。
fn resolve_title(raw: &str, md: &str) -> String {
    let trimmed = raw.trim();
    let title = if trimmed.is_empty() {
        title_from_md(md)
    } else {
        trimmed.to_string()
    };
    if title.chars().count() > MAX_TITLE_CHARS {
        title.chars().take(MAX_TITLE_CHARS).collect()
    } else {
        title
    }
}

async fn draft_or_other_status(app: &AppState, id: &str) -> Result<Option<String>, ApiErr> {
    sqlx::query_scalar("SELECT status FROM agreements WHERE id = $1")
        .bind(id)
        .fetch_optional(&app.pool)
        .await
        .map_err(ApiErr::db)
}

async fn fetch_agreement(app: &AppState, id: &str) -> Result<AgreementJson, ApiErr> {
    type Row = (
        String,
        String,
        i32,
        String,
        String,
        String,
        String,
        i64,
        Option<i64>,
    );
    let row: Row = sqlx::query_as(
        "SELECT id, agreement_type, version, title, content_md, content_html, status, \
         created_ms, published_ms FROM agreements WHERE id = $1",
    )
    .bind(id)
    .fetch_one(&app.pool)
    .await
    .map_err(ApiErr::db)?;
    Ok(row_to_json(row))
}

#[allow(clippy::type_complexity)]
fn row_to_json(
    (
        id,
        agreement_type,
        version,
        title,
        content_md,
        content_html,
        status,
        created_ms,
        published_ms,
    ): (
        String,
        String,
        i32,
        String,
        String,
        String,
        String,
        i64,
        Option<i64>,
    ),
) -> AgreementJson {
    AgreementJson {
        id,
        agreement_type,
        version,
        title,
        content_md,
        content_html,
        status,
        created_ms,
        published_ms,
    }
}

fn require_type(ty: &str) -> Result<&'static str, ApiErr> {
    parse_type(ty).ok_or_else(|| {
        ApiErr::bad_request(
            "INVALID_AGREEMENT_TYPE",
            "agreement_type 非法,合法值:service_agreement/privacy_policy/collection_list/sdk_shared_list/permissions_guide",
        )
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn script_tag_is_escaped_into_visible_text() {
        let md = "正文<script>alert(1)</script>结束";
        let html = render_markdown(md);
        assert!(
            !html.contains("<script>"),
            "script 标签不得原样输出: {html}"
        );
        assert!(
            html.contains("&lt;script&gt;"),
            "应降级为可见转义文本: {html}"
        );
    }

    #[test]
    fn img_onerror_is_neutralized() {
        let html = render_markdown("<img src=x onerror=alert(1)>");
        // 标签整体降级为可见转义文本后,属性天然失去可执行上下文
        assert!(!html.contains("<img"), "img 标签不得原样输出: {html}");
        assert!(
            html.contains("&lt;img src=x onerror=alert(1)&gt;"),
            "整段应转义为可见文本: {html}"
        );
    }

    #[test]
    fn markdown_comment_is_stripped_not_shown() {
        let html = render_markdown("<!-- 底稿注释 -->\n\n# 标题\n\n正文");
        assert!(!html.contains("底稿注释"), "注释不得出现在渲染结果: {html}");
        assert!(html.contains("正文"), "正文必须保留: {html}");
    }

    #[test]
    fn tables_render_and_titles_map_to_h_tags() {
        let md = "| a | b |\n| --- | --- |\n| 1 | 2 |\n\n# 协议标题\n";
        let html = render_markdown(md);
        assert!(html.contains("<table>"), "表格应正常渲染: {html}");
        assert!(
            html.contains("<h1>协议标题</h1>"),
            "一级标题应为 h1: {html}"
        );
    }

    #[test]
    fn title_from_md_takes_first_h1() {
        assert_eq!(
            title_from_md("<!-- 注释 -->\n# PomoFlow 用户服务协议\n\n## 一、总则"),
            "PomoFlow 用户服务协议"
        );
        assert_eq!(title_from_md("没有标题"), "未命名协议");
    }

    #[test]
    fn parse_type_covers_all_five_and_rejects_unknown() {
        for ty in [
            "service_agreement",
            "privacy_policy",
            "collection_list",
            "sdk_shared_list",
            "permissions_guide",
        ] {
            assert_eq!(parse_type(ty), Some(ty));
        }
        assert_eq!(parse_type("unknown"), None);
        assert_eq!(parse_type(""), None);
    }

    #[test]
    fn seed_docs_are_bundled_with_matching_types() {
        // 文件名 = type slug,且每份底稿非空
        assert_eq!(SEED_DOCS.len(), 5);
        for (ty, md) in SEED_DOCS {
            assert_eq!(parse_type(ty), Some(ty));
            assert!(md.len() > 100, "{ty} 底稿不应为空");
        }
    }
}
