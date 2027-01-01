//! 发布分发(ADR-013):版本与安装包资产的管理面 + 公开下载面 + 更新清单。
//!
//! - 管理面 `/internal/releases*`:Admin BFF 经服务间通道调用(ADR-008),
//!   由 main.rs 的 service-token route_layer 统一覆盖;上传为**原始字节流**
//!   (无 multipart),逐帧落盘 + 滚动 sha256。`POST /internal/assets/{id}/sig`
//!   为资产补传 minisign 签名(Tauri 更新清单用;接受 tauri .sig 的 base64
//!   与 armored 文本两种形态,统一按 base64 存储 —— 插件 `verify_signature`
//!   先 base64 解码再验签,与 latest.json 同构,2026-12-22 修复)。
//! - 公开面 `/api/public/*`:无鉴权只读,官网与各端下载入口;
//!   下载 URL 只暴露资产 UUID,存储路径永不出库。
//!   单平台上/下架(2026-12-17):资产 `status` listed/unlisted,
//!   公开列表 / 更新清单 / 下载三处统一只认 listed,版本状态不受影响。
//! - 更新清单 `GET /api/public/update-manifest/{target}`(检查更新,2026-11-22):
//!   桌面靶返回 Tauri dynamic JSON(仅含带签名的该平台条目;无可用更新 204,
//!   插件原生「已是最新」语义),其中 url 为**绝对地址**(Host +
//!   X-Forwarded-Proto 推导 —— 插件以 `Url` 反序列化该字段,相对路径会让
//!   检查更新直接失败,2026-12-22 修复);android 靶返回 versionCode 比较
//!   所需字段(download_path 保持相对路径,Flutter 客户端自拼服务器地址,
//!   契约不变)。客户端自行比较版本,服务端只报最新。

use std::collections::HashMap;
use std::net::SocketAddr;

use axum::body::Body;
use axum::extract::{ConnectInfo, DefaultBodyLimit, Path, Query, State};
use axum::http::{header, HeaderMap, StatusCode};
use axum::response::{IntoResponse, Response};
use axum::routing::{delete, get, post};
use axum::{Json, Router};
use http_body_util::BodyExt;
use percent_encoding::{percent_decode_str, utf8_percent_encode, NON_ALPHANUMERIC};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use sqlx::PgPool;
use tokio::io::AsyncWriteExt;
use tokio_util::io::ReaderStream;

use crate::state::AppState;

type ApiError = (StatusCode, String);

/// CI/jq 管道消费的错误体:JSON 化(2027-01-01)。
/// 0.2.3 入库事故根因之一:纯文本 409 在 `curl | jq` 管道里炸解析、
/// 兜底成死代码。现 workflow 虽已查-建先行,此响应体仍须 jq 安全。
/// 注意:管理面「人读」错误(如删除已发布版本的 409)保持纯文本,
/// 不走本函数 —— 后管界面直接展示原文。
fn json_err(status: StatusCode, msg: &str) -> ApiError {
    (status, format!(r#"{{"error":"{msg}"}}"#))
}

fn internal(e: sqlx::Error) -> ApiError {
    log::error!("database error: {e}");
    (
        StatusCode::INTERNAL_SERVER_ERROR,
        crate::errors::INTERNAL_ERROR_MESSAGE.to_string(),
    )
}

/// 平台清单(官网下载区的固定顺序即此序)
pub const PLATFORMS: [&str; 6] = ["windows", "linux", "mac", "ios", "android", "harmony"];

/// 安装包扩展白名单(单段;多段扩展取末段比对 —— `gz` 为 macOS 更新包
/// `.app.tar.gz` 特批入表(2026-11-22 更新批),其余多段扩展仍自然拒绝)
const EXT_WHITELIST: [&str; 13] = [
    "exe", "msi", "zip", "appimage", "deb", "rpm", "dmg", "pkg", "ipa", "apk", "hap", "app", "gz",
];

/// 展示名最大字节数
const DISPLAY_NAME_MAX_BYTES: usize = 200;
/// 内部列表单页上限(发布频率极低,无需分页)
const RELEASES_LIST_LIMIT: i64 = 200;

// ============ 纯逻辑助手(含单测) ============

fn parse_platform(s: &str) -> Option<&'static str> {
    PLATFORMS.iter().copied().find(|p| *p == s)
}

/// 取文件名最后一段扩展(不含点)并校验白名单,返回小写形式。
fn validate_ext(filename: &str) -> Option<&'static str> {
    let (_, ext) = filename.rsplit_once('.')?;
    if ext.is_empty() || ext.len() > 8 {
        return None;
    }
    let lower = ext.to_ascii_lowercase();
    EXT_WHITELIST.iter().copied().find(|w| *w == lower)
}

/// 展示名清洗:剥控制字符与 `"` `\` `/`(防头注入与路径混淆),去两端空白与
/// 尾部点,按 UTF-8 字符边界截 200 字节。仅用于 Content-Disposition 与展示,
/// 磁盘文件名永远是服务端生成的 `{uuid}.{ext}`。
fn sanitize_display_name(name: &str) -> String {
    let cleaned: String = name
        .chars()
        .filter(|c| !c.is_control() && !matches!(c, '"' | '\\' | '/'))
        .collect();
    let trimmed = cleaned.trim().trim_end_matches(['.', ' ']);
    let mut out = String::new();
    for c in trimmed.chars() {
        if out.len() + c.len_utf8() > DISPLAY_NAME_MAX_BYTES {
            break;
        }
        out.push(c);
    }
    out
}

/// 版本号格式:非空、≤50 字符、仅字母数字与 `.-_+`。
fn valid_version(v: &str) -> bool {
    let v = v.trim();
    !v.is_empty()
        && v.len() <= 50
        && v.chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '-' | '_' | '+'))
}

/// 版本比较:数字段按数值("0.2.10" > "0.2.9");段类型不一致回退字符串序;
/// 前缀相等时长版更高("1.0.1" > "1.0");prerelease(连字符)低于同级正式版。
fn compare_versions(a: &str, b: &str) -> std::cmp::Ordering {
    use std::cmp::Ordering::*;
    fn core(v: &str) -> (&str, bool) {
        match v.split_once('-') {
            Some((c, _)) => (c, true),
            None => (v, false),
        }
    }
    let (ca, pa) = core(a.trim());
    let (cb, pb) = core(b.trim());
    let mut sa = ca.split('.');
    let mut sb = cb.split('.');
    loop {
        match (sa.next(), sb.next()) {
            (None, None) => break,
            (Some(_), None) => return Greater,
            (None, Some(_)) => return Less,
            (Some(x), Some(y)) => {
                let ord = match (x.parse::<i64>(), y.parse::<i64>()) {
                    (Ok(nx), Ok(ny)) => nx.cmp(&ny),
                    _ => x.cmp(y),
                };
                if ord != Equal {
                    return ord;
                }
            }
        }
    }
    if pa != pb {
        return if pa { Less } else { Greater };
    }
    a.trim().cmp(b.trim())
}

fn to_hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

fn cap_message(cap: u64) -> String {
    format!("安装包超过上限 {} MiB", cap / 1024 / 1024)
}

// ============ 响应结构(平铺,对齐 internal_handlers 风格) ============

/// 资产行(fetch_assets 组装用;release_id 走分组键,不进结构体)
struct AssetRow {
    id: String,
    platform: String,
    filename: String,
    size_bytes: i64,
    sha256: String,
    download_count: i64,
    created_ms: i64,
    /// 已补传 minisign 签名(Tauri 更新清单可用性判断)
    has_sig: bool,
    /// 单平台上/下架:listed/unlisted(公开面与更新清单只认 listed)
    status: String,
}

#[derive(Deserialize)]
struct CreateReleaseBody {
    version: String,
    #[serde(default)]
    notes: String,
    /// Android 更新清单比较用 versionCode(可选;不录则该版本不进 Android 清单)
    #[serde(default)]
    version_code: Option<i64>,
}

#[derive(Serialize)]
struct InternalAssetJson {
    id: String,
    platform: String,
    filename: String,
    size_bytes: i64,
    sha256: String,
    download_count: i64,
    created_ms: i64,
    /// 已补传 minisign 签名(管理台展示更新清单可用性)
    has_sig: bool,
    /// 单平台上/下架状态:listed / unlisted
    status: String,
    /// 公开下载相对路径(BFF 拼 RELEASE_DOWNLOAD_BASE_URL 供后台复制链接)
    download_path: String,
}

#[derive(Serialize)]
struct InternalReleaseJson {
    id: String,
    version: String,
    notes: String,
    status: String,
    created_ms: i64,
    published_ms: Option<i64>,
    /// Android 更新清单比较用(可选;None = 不进 Android 清单)
    version_code: Option<i64>,
    assets: Vec<InternalAssetJson>,
}

#[derive(Serialize)]
struct InternalReleaseListResponse {
    items: Vec<InternalReleaseJson>,
}

#[derive(Serialize)]
struct PublishResponse {
    id: String,
    status: String,
}

#[derive(Serialize)]
struct AssetJson {
    id: String,
    platform: String,
    filename: String,
    size_bytes: i64,
    download_count: i64,
}

#[derive(Serialize)]
struct PublicReleaseJson {
    id: String,
    version: String,
    notes: String,
    published_ms: i64,
    assets: Vec<AssetJson>,
}

#[derive(Serialize)]
struct PublicReleasesResponse {
    items: Vec<PublicReleaseJson>,
}

// ============ 路由 ============

/// 管理面(并入 /internal,由 main.rs 的 service-token route_layer 覆盖)。
/// `upload_cap` 挂在**方法路由层**:内层扩展覆盖 main.rs 最外层的全局 8MB
/// DefaultBodyLimit —— 若只改全局,所有端点被放宽;若不挂这层,大包必 413。
pub fn internal_router(upload_cap: u64) -> Router<AppState> {
    let cap = usize::try_from(upload_cap).unwrap_or(usize::MAX);
    Router::new()
        .route(
            "/internal/releases",
            get(list_releases).post(create_release),
        )
        .route(
            "/internal/releases/{id}/assets",
            post(upload_asset).layer(DefaultBodyLimit::max(cap)),
        )
        .route("/internal/releases/{id}/publish", post(publish_release))
        .route("/internal/releases/{id}/unpublish", post(unpublish_release))
        .route("/internal/releases/{id}", delete(delete_release))
        .route("/internal/assets/{id}", delete(delete_asset))
        .route("/internal/assets/{id}/list", post(list_asset))
        .route("/internal/assets/{id}/unlist", post(unlist_asset))
        .route("/internal/assets/{id}/sig", post(upload_sig))
}

/// 公开面(无鉴权只读)
pub fn public_router() -> Router<AppState> {
    Router::new()
        .route("/api/public/releases", get(public_releases))
        .route("/api/public/releases/latest", get(public_latest))
        .route("/api/public/update-manifest/{target}", get(update_manifest))
        .route("/api/public/download/{asset_id}", get(download))
        .route(
            "/api/public/download-latest/{platform}",
            get(download_latest),
        )
}

// ============ 最新版直链(QR 稳定地址)============

/// download-latest 合法平台(= 资产 platform 列的取值域)。
fn valid_download_platform(s: &str) -> Option<&'static str> {
    match s {
        "android" => Some("android"),
        "windows" => Some("windows"),
        "linux" => Some("linux"),
        "mac" => Some("mac"),
        _ => None,
    }
}

/// 最新已发布版直链:302 → /api/public/download/{asset_id}。
/// 动机(2026-12-26 官网扫码双包疑云):QR 若编码具体 asset id,手机浏览器
/// 缓存了发布前的旧页面时就会扫出旧版本包;稳定 URL 永远落在「当前最新
/// 已发布版」,对页面缓存免疫。下载计数/限流仍由终端 download 端点统计。
async fn download_latest(
    State(app): State<AppState>,
    Path(platform): Path<String>,
) -> Result<Response, ApiError> {
    let Some(platform) = valid_download_platform(&platform) else {
        return Err((StatusCode::NOT_FOUND, "未知下载平台".to_string()));
    };
    let row: Option<(String,)> = sqlx::query_as(
        "SELECT a.id FROM release_assets a \
         JOIN releases r ON r.id = a.release_id \
         WHERE r.status = 'published' AND a.status = 'listed' AND a.platform = $1 \
         ORDER BY r.created_ms DESC, a.created_ms DESC LIMIT 1",
    )
    .bind(platform)
    .fetch_optional(&app.pool)
    .await
    .map_err(internal)?;
    let Some((asset_id,)) = row else {
        return Err((StatusCode::NOT_FOUND, "当前平台暂无可用安装包".to_string()));
    };
    Ok((
        StatusCode::FOUND,
        [("Location", format!("/api/public/download/{asset_id}"))],
    )
        .into_response())
}

// ============ 管理面 handlers ============

/// 全状态版本列表(管理台;发布频率极低,固定上限不分页)
async fn list_releases(
    State(app): State<AppState>,
) -> Result<Json<InternalReleaseListResponse>, ApiError> {
    type ReleaseRow = (
        String,
        String,
        String,
        String,
        i64,
        Option<i64>,
        Option<i64>,
    );
    let releases: Vec<ReleaseRow> = sqlx::query_as(
        "SELECT id, version, notes, status, created_ms, published_ms, version_code \
         FROM releases ORDER BY created_ms DESC LIMIT $1",
    )
    .bind(RELEASES_LIST_LIMIT)
    .fetch_all(&app.pool)
    .await
    .map_err(internal)?;

    let ids: Vec<String> = releases.iter().map(|r| r.0.clone()).collect();
    let mut assets = fetch_assets(&app.pool, &ids, false).await?;

    let items = releases
        .into_iter()
        .map(
            |(id, version, notes, status, created_ms, published_ms, version_code)| {
                let own = assets.remove(&id).unwrap_or_default();
                InternalReleaseJson {
                    id,
                    version,
                    notes,
                    status,
                    created_ms,
                    published_ms,
                    version_code,
                    assets: own
                        .into_iter()
                        .map(|a| InternalAssetJson {
                            download_path: format!("/api/public/download/{}", a.id),
                            id: a.id,
                            platform: a.platform,
                            filename: a.filename,
                            size_bytes: a.size_bytes,
                            sha256: a.sha256,
                            download_count: a.download_count,
                            created_ms: a.created_ms,
                            has_sig: a.has_sig,
                            status: a.status,
                        })
                        .collect(),
                }
            },
        )
        .collect();

    Ok(Json(InternalReleaseListResponse { items }))
}

/// 资产批量拉取并按 release_id 分组(内部列表拉全量;公开面 `listed_only`
/// 只拉已上架 —— 单平台下架对官网/更新清单/下载三处同时生效)
async fn fetch_assets(
    pool: &PgPool,
    release_ids: &[String],
    listed_only: bool,
) -> Result<HashMap<String, Vec<AssetRow>>, ApiError> {
    if release_ids.is_empty() {
        return Ok(HashMap::new());
    }
    type Row = (
        String,
        String,
        String,
        String,
        i64,
        String,
        i64,
        i64,
        bool,
        String,
    );
    let sql = if listed_only {
        "SELECT id, release_id, platform, filename, size_bytes, sha256, download_count, \
         created_ms, (sig_content IS NOT NULL) AS has_sig, status \
         FROM release_assets WHERE release_id = ANY($1) AND status = 'listed' \
         ORDER BY created_ms"
    } else {
        "SELECT id, release_id, platform, filename, size_bytes, sha256, download_count, \
         created_ms, (sig_content IS NOT NULL) AS has_sig, status \
         FROM release_assets WHERE release_id = ANY($1) ORDER BY created_ms"
    };
    let rows: Vec<Row> = sqlx::query_as(sql)
        .bind(release_ids.to_vec())
        .fetch_all(pool)
        .await
        .map_err(internal)?;

    let mut grouped: HashMap<String, Vec<AssetRow>> = HashMap::new();
    for (
        id,
        release_id,
        platform,
        filename,
        size_bytes,
        sha256,
        download_count,
        created_ms,
        has_sig,
        status,
    ) in rows
    {
        let asset = AssetRow {
            id,
            platform,
            filename,
            size_bytes,
            sha256,
            download_count,
            created_ms,
            has_sig,
            status,
        };
        grouped.entry(release_id).or_default().push(asset);
    }
    Ok(grouped)
}

/// 建版本(draft;version 唯一,重复 409)
async fn create_release(
    State(app): State<AppState>,
    Json(body): Json<CreateReleaseBody>,
) -> Result<(StatusCode, Json<InternalReleaseJson>), ApiError> {
    let version = body.version.trim().to_string();
    if !valid_version(&version) {
        return Err((
            StatusCode::BAD_REQUEST,
            "版本号非法:非空、≤50 字符、仅字母数字与 .-_+".to_string(),
        ));
    }
    let id = uuid::Uuid::new_v4().to_string();
    let now = chrono::Utc::now().timestamp_millis();
    let inserted = sqlx::query(
        "INSERT INTO releases (id, version, notes, status, created_ms, version_code) \
         VALUES ($1, $2, $3, 'draft', $4, $5) ON CONFLICT (version) DO NOTHING",
    )
    .bind(&id)
    .bind(&version)
    .bind(body.notes.trim())
    .bind(now)
    .bind(body.version_code)
    .execute(&app.pool)
    .await
    .map_err(internal)?;
    if inserted.rows_affected() == 0 {
        return Err(json_err(StatusCode::CONFLICT, "版本号已存在"));
    }
    Ok((
        StatusCode::CREATED,
        Json(InternalReleaseJson {
            id,
            version,
            notes: body.notes.trim().to_string(),
            status: "draft".to_string(),
            created_ms: now,
            published_ms: None,
            version_code: body.version_code,
            assets: Vec::new(),
        }),
    ))
}

#[derive(Deserialize)]
struct UploadAssetQuery {
    platform: String,
    #[serde(default)]
    filename: Option<String>,
}

/// 上传安装包(原始字节流):临时文件逐帧落盘 + 滚动 sha256 → rename 成正式名
/// → 同(版本,平台)替换旧资产。**本路由单独放宽 body limit(见 internal_router)**。
async fn upload_asset(
    State(app): State<AppState>,
    Path(release_id): Path<String>,
    Query(q): Query<UploadAssetQuery>,
    headers: HeaderMap,
    request: axum::extract::Request,
) -> Result<Json<InternalAssetJson>, ApiError> {
    let Some(platform) = parse_platform(&q.platform) else {
        return Err((
            StatusCode::BAD_REQUEST,
            format!("platform 非法,合法值:{}", PLATFORMS.join("/")),
        ));
    };
    // 展示名:X-Filename 头(BFF QueryEscape 转发)优先,query 兜底
    let raw_name = headers
        .get("x-filename")
        .and_then(|v| v.to_str().ok())
        .map(|v| percent_decode_str(v).decode_utf8_lossy().to_string())
        .or(q.filename)
        .unwrap_or_default();
    let display = sanitize_display_name(&raw_name);
    if display.is_empty() {
        return Err((
            StatusCode::BAD_REQUEST,
            "文件名缺失或全为非法字符".to_string(),
        ));
    }
    let Some(ext) = validate_ext(&display) else {
        return Err((
            StatusCode::BAD_REQUEST,
            format!("不支持的文件类型,白名单:{}", EXT_WHITELIST.join("/")),
        ));
    };
    let Some(dir) = app.release_files_dir.clone() else {
        return Err((
            StatusCode::INTERNAL_SERVER_ERROR,
            "RELEASE_FILES_DIR 未配置,发布分发未启用".to_string(),
        ));
    };
    // Content-Length 头预检(流式计数器仍是最终权威:漏发/谎报长度时靠它拦)
    if let Some(len) = headers
        .get(header::CONTENT_LENGTH)
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.parse::<u64>().ok())
    {
        if len > app.release_upload_cap {
            return Err((
                StatusCode::PAYLOAD_TOO_LARGE,
                cap_message(app.release_upload_cap),
            ));
        }
    }
    // 版本必须存在(状态不限:已发布版本允许重传替换,属热修复通道;审计在 BFF 侧留痕)
    let exists: Option<String> = sqlx::query_scalar("SELECT id FROM releases WHERE id = $1")
        .bind(&release_id)
        .fetch_optional(&app.pool)
        .await
        .map_err(internal)?;
    if exists.is_none() {
        return Err((StatusCode::NOT_FOUND, "版本不存在".to_string()));
    }

    // 流式落盘:每条错误路径都必须清掉临时文件(客户端中途断开是常态失败模式)
    let tmp_path = dir.join(format!(".tmp-{}", uuid::Uuid::new_v4()));
    let mut hasher = Sha256::new();
    let stream_result: Result<u64, ApiError> = async {
        let mut file = tokio::fs::File::create(&tmp_path).await.map_err(|e| {
            (
                StatusCode::INTERNAL_SERVER_ERROR,
                format!("创建临时文件失败: {e}"),
            )
        })?;
        let mut body = request.into_body();
        let mut total: u64 = 0;
        while let Some(frame) = body.frame().await {
            let frame =
                frame.map_err(|e| (StatusCode::BAD_REQUEST, format!("读取上传流失败: {e}")))?;
            let bytes = frame
                .into_data()
                .map_err(|_| (StatusCode::BAD_REQUEST, "上传流包含非数据帧".to_string()))?;
            total += bytes.len() as u64;
            if total > app.release_upload_cap {
                return Err((
                    StatusCode::PAYLOAD_TOO_LARGE,
                    cap_message(app.release_upload_cap),
                ));
            }
            hasher.update(&bytes);
            file.write_all(&bytes)
                .await
                .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, format!("写盘失败: {e}")))?;
        }
        file.flush().await.map_err(|e| {
            (
                StatusCode::INTERNAL_SERVER_ERROR,
                format!("写盘刷洗失败: {e}"),
            )
        })?;
        Ok(total)
    }
    .await;
    let total = match stream_result {
        Ok(n) => n,
        Err(err) => {
            let _ = tokio::fs::remove_file(&tmp_path).await;
            return Err(err);
        }
    };
    if total == 0 {
        let _ = tokio::fs::remove_file(&tmp_path).await;
        return Err((StatusCode::BAD_REQUEST, "上传内容为空".to_string()));
    }
    let sha256 = to_hex(&hasher.finalize());

    // 改名落定(新 uuid,Windows 上不会撞已有目标)
    let storage_name = format!("{}.{ext}", uuid::Uuid::new_v4());
    let final_path = dir.join(&storage_name);
    if let Err(e) = tokio::fs::rename(&tmp_path, &final_path).await {
        let _ = tokio::fs::remove_file(&tmp_path).await;
        return Err((
            StatusCode::INTERNAL_SERVER_ERROR,
            format!("落盘改名失败: {e}"),
        ));
    }

    // 入库:同 (release_id, platform) 替换旧资产;任一步失败删新文件
    let asset_id = uuid::Uuid::new_v4().to_string();
    let now = chrono::Utc::now().timestamp_millis();
    let mut tx = app.pool.begin().await.map_err(internal)?;
    let old: Option<(String, String)> = sqlx::query_as(
        "SELECT id, storage_path FROM release_assets \
         WHERE release_id = $1 AND platform = $2 FOR UPDATE",
    )
    .bind(&release_id)
    .bind(platform)
    .fetch_optional(&mut *tx)
    .await
    .map_err(internal)?;
    if let Some((old_id, _)) = &old {
        sqlx::query("DELETE FROM release_assets WHERE id = $1")
            .bind(old_id)
            .execute(&mut *tx)
            .await
            .map_err(internal)?;
    }
    let insert = sqlx::query(
        "INSERT INTO release_assets \
         (id, release_id, platform, filename, ext, size_bytes, sha256, storage_path, download_count, created_ms) \
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, 0, $9)",
    )
    .bind(&asset_id)
    .bind(&release_id)
    .bind(platform)
    .bind(&display)
    .bind(ext)
    .bind(i64::try_from(total).unwrap_or(i64::MAX))
    .bind(&sha256)
    .bind(&storage_name)
    .bind(now)
    .execute(&mut *tx)
    .await;
    if let Err(e) = insert {
        let _ = tokio::fs::remove_file(&final_path).await;
        return Err(internal(e));
    }
    if let Err(e) = tx.commit().await {
        let _ = tokio::fs::remove_file(&final_path).await;
        return Err(internal(e));
    }
    // 成功后清理被替换的旧文件(best-effort,失败仅留孤儿文件不影响正确性)
    if let Some((_, old_path)) = old {
        if let Err(e) = tokio::fs::remove_file(dir.join(old_path)).await {
            log::warn!("旧安装包清理失败(孤儿文件): {e}");
        }
    }

    Ok(Json(InternalAssetJson {
        download_path: format!("/api/public/download/{asset_id}"),
        id: asset_id,
        platform: platform.to_string(),
        filename: display,
        size_bytes: i64::try_from(total).unwrap_or(i64::MAX),
        sha256,
        download_count: 0,
        created_ms: now,
        // 新上传的安装包必然尚未补签名(重传即旧签名随行失效)
        has_sig: false,
        // 新上传默认上架(重传替换后同样回到上架态,语义与「换包即恢复分发」一致)
        status: "listed".to_string(),
    }))
}

/// 单平台资产上/下架:只动资产行,版本整体状态不变。
/// 生效范围:官网公开列表 / 更新清单 / 下载端点三处统一只认 listed。
async fn set_asset_status(
    State(app): State<AppState>,
    Path(asset_id): Path<String>,
    status: &'static str,
) -> Result<Json<PublishResponse>, ApiError> {
    let r = sqlx::query("UPDATE release_assets SET status = $2 WHERE id = $1")
        .bind(&asset_id)
        .bind(status)
        .execute(&app.pool)
        .await
        .map_err(internal)?;
    if r.rows_affected() == 0 {
        return Err((StatusCode::NOT_FOUND, "资产不存在".to_string()));
    }
    Ok(Json(PublishResponse {
        id: asset_id,
        status: status.to_string(),
    }))
}

async fn list_asset(
    app: State<AppState>,
    asset_id: Path<String>,
) -> Result<Json<PublishResponse>, ApiError> {
    set_asset_status(app, asset_id, "listed").await
}

async fn unlist_asset(
    app: State<AppState>,
    asset_id: Path<String>,
) -> Result<Json<PublishResponse>, ApiError> {
    set_asset_status(app, asset_id, "unlisted").await
}

async fn publish_release(
    State(app): State<AppState>,
    Path(release_id): Path<String>,
) -> Result<Json<PublishResponse>, ApiError> {
    let now = chrono::Utc::now().timestamp_millis();
    let r = sqlx::query(
        "UPDATE releases SET status = 'published', published_ms = COALESCE(published_ms, $2) \
         WHERE id = $1",
    )
    .bind(&release_id)
    .bind(now)
    .execute(&app.pool)
    .await
    .map_err(internal)?;
    if r.rows_affected() == 0 {
        return Err((StatusCode::NOT_FOUND, "版本不存在".to_string()));
    }
    Ok(Json(PublishResponse {
        id: release_id,
        status: "published".to_string(),
    }))
}

async fn unpublish_release(
    State(app): State<AppState>,
    Path(release_id): Path<String>,
) -> Result<Json<PublishResponse>, ApiError> {
    let r = sqlx::query("UPDATE releases SET status = 'unpublished' WHERE id = $1")
        .bind(&release_id)
        .execute(&app.pool)
        .await
        .map_err(internal)?;
    if r.rows_affected() == 0 {
        return Err((StatusCode::NOT_FOUND, "版本不存在".to_string()));
    }
    Ok(Json(PublishResponse {
        id: release_id,
        status: "unpublished".to_string(),
    }))
}

/// 删版本(仅 draft/unpublished;published 先下架 —— 防误删线上下载源)。
/// 行由 FK ON DELETE CASCADE 级联,文件 best-effort 清理。
async fn delete_release(
    State(app): State<AppState>,
    Path(release_id): Path<String>,
) -> Result<StatusCode, ApiError> {
    let status: Option<String> = sqlx::query_scalar("SELECT status FROM releases WHERE id = $1")
        .bind(&release_id)
        .fetch_optional(&app.pool)
        .await
        .map_err(internal)?;
    let Some(status) = status else {
        return Err((StatusCode::NOT_FOUND, "版本不存在".to_string()));
    };
    if status == "published" {
        return Err((
            StatusCode::CONFLICT,
            "已发布版本不可删除,请先下架".to_string(),
        ));
    }
    let paths: Vec<String> =
        sqlx::query_scalar("SELECT storage_path FROM release_assets WHERE release_id = $1")
            .bind(&release_id)
            .fetch_all(&app.pool)
            .await
            .map_err(internal)?;
    sqlx::query("DELETE FROM releases WHERE id = $1")
        .bind(&release_id)
        .execute(&app.pool)
        .await
        .map_err(internal)?;
    if let Some(dir) = app.release_files_dir.clone() {
        for p in paths {
            if let Err(e) = tokio::fs::remove_file(dir.join(p)).await {
                log::warn!("安装包清理失败(孤儿文件): {e}");
            }
        }
    }
    Ok(StatusCode::NO_CONTENT)
}

/// 删单个资产(同删除语义:published 版本先下架)
async fn delete_asset(
    State(app): State<AppState>,
    Path(asset_id): Path<String>,
) -> Result<StatusCode, ApiError> {
    let row: Option<(String, String)> = sqlx::query_as(
        "SELECT r.status, a.storage_path FROM release_assets a \
         JOIN releases r ON r.id = a.release_id WHERE a.id = $1",
    )
    .bind(&asset_id)
    .fetch_optional(&app.pool)
    .await
    .map_err(internal)?;
    let Some((status, storage_path)) = row else {
        return Err((StatusCode::NOT_FOUND, "资产不存在".to_string()));
    };
    if status == "published" {
        return Err((
            StatusCode::CONFLICT,
            "已发布版本的资产不可删除,请先下架".to_string(),
        ));
    }
    sqlx::query("DELETE FROM release_assets WHERE id = $1")
        .bind(&asset_id)
        .execute(&app.pool)
        .await
        .map_err(internal)?;
    if let Some(dir) = app.release_files_dir.clone() {
        if let Err(e) = tokio::fs::remove_file(dir.join(storage_path)).await {
            log::warn!("安装包清理失败(孤儿文件): {e}");
        }
    }
    Ok(StatusCode::NO_CONTENT)
}

// ============ 签名补传(检查更新,2026-11-22) ============

/// minisign 签名大小上限:真实 .sig 文件(base64 单行)< 1 KiB,16 KiB 已是
/// 百里冗余,防止把签名通道当垃圾堆。
const SIG_MAX_BYTES: usize = 16 * 1024;

/// 签名入库的规范形态 = **base64 单行**(即 tauri 产 .sig 文件的内容;更新
/// 清单原样吐出,tauri-plugin-updater `verify_signature` 先 base64 解码再
/// 反序列化 minisign 签名,latest.json 的 signature 字段同构)。
/// 接受两种上传形态并统一归一化:
/// - base64(CI / first-release.sh 直传的 .sig 文件):解码后必须是 armored
///   文本,原样入库;
/// - armored 文本(`untrusted comment:` 头,minisign CLI 直出形态):转
///   base64 入库。
///
/// 其余形态(含解码后非 armored 的 base64、多行、空串)一律拒绝。
fn normalize_sig_to_base64(text: &str) -> Option<String> {
    use base64::Engine as _;
    if text.starts_with("untrusted comment:") {
        return Some(base64::engine::general_purpose::STANDARD.encode(text));
    }
    // .sig 文件是单行 base64:含空白/空串一律视为非法形态
    if text.is_empty() || text.contains(char::is_whitespace) {
        return None;
    }
    let decoded = base64::engine::general_purpose::STANDARD
        .decode(text)
        .ok()?;
    let decoded_text = std::str::from_utf8(&decoded).ok()?;
    decoded_text
        .starts_with("untrusted comment:")
        .then(|| text.to_string())
}

/// 为安装包资产补传 minisign 签名(Tauri 更新清单 signature 字段)。
///
/// 语义:签名是资产的**附属**,不是独立资产 —— 直接写资产行的 `sig_content`
/// 列。重传安装包会整行替换(签名随旧行删除)→ 该平台自动退出更新清单,
/// 不可能给客户端配出「新包 + 旧签名」的死局。
///
/// 形态归一(2026-12-22 修复):插件消费的 signature 是 **base64**(与
/// latest.json 同构),旧校验却只认 armored 明文 —— CI 直传 .sig 文件必被
/// 400 拒,桌面靶因 has_sig=false 永远退出更新清单(应用内更新静默不可用)。
/// 现两种形态都接受、统一按 base64 入库,见 `normalize_sig_to_base64`。
async fn upload_sig(
    State(app): State<AppState>,
    Path(asset_id): Path<String>,
    request: axum::extract::Request,
) -> Result<Json<InternalAssetJson>, ApiError> {
    // axum 自带 to_bytes(带硬上限):超限直接 Err,不用手写计数循环
    let bytes = axum::body::to_bytes(request.into_body(), SIG_MAX_BYTES + 1)
        .await
        .map_err(|e| (StatusCode::BAD_REQUEST, format!("读取上传流失败: {e}")))?;
    if bytes.is_empty() {
        return Err((StatusCode::BAD_REQUEST, "上传内容为空".to_string()));
    }
    if bytes.len() > SIG_MAX_BYTES {
        return Err((
            StatusCode::BAD_REQUEST,
            "签名文件超过 16KiB 上限".to_string(),
        ));
    }
    let text = std::str::from_utf8(&bytes)
        .map_err(|_| (StatusCode::BAD_REQUEST, "签名必须是 UTF-8 文本".to_string()))?
        .trim();
    let Some(sig_b64) = normalize_sig_to_base64(text) else {
        return Err((
            StatusCode::BAD_REQUEST,
            "不是 minisign 签名(既非 tauri .sig 的 base64,也非 armored 文本)".to_string(),
        ));
    };

    let updated = sqlx::query("UPDATE release_assets SET sig_content = $1 WHERE id = $2")
        .bind(&sig_b64)
        .bind(&asset_id)
        .execute(&app.pool)
        .await
        .map_err(internal)?;
    if updated.rows_affected() == 0 {
        return Err((StatusCode::NOT_FOUND, "资产不存在".to_string()));
    }
    asset_json_by_id(&app.pool, &asset_id)
        .await?
        .ok_or((StatusCode::NOT_FOUND, "资产不存在".to_string()))
        .map(Json)
}

/// 按 id 取资产(签名补传响应组装用)
async fn asset_json_by_id(
    pool: &PgPool,
    asset_id: &str,
) -> Result<Option<InternalAssetJson>, ApiError> {
    type Row = (String, String, String, i64, String, i64, i64, bool, String);
    let row: Option<Row> = sqlx::query_as(
        "SELECT id, platform, filename, size_bytes, sha256, download_count, created_ms, \
         (sig_content IS NOT NULL) AS has_sig, status \
         FROM release_assets WHERE id = $1",
    )
    .bind(asset_id)
    .fetch_optional(pool)
    .await
    .map_err(internal)?;
    Ok(row.map(
        |(
            id,
            platform,
            filename,
            size_bytes,
            sha256,
            download_count,
            created_ms,
            has_sig,
            status,
        )| {
            InternalAssetJson {
                download_path: format!("/api/public/download/{id}"),
                id,
                platform,
                filename,
                size_bytes,
                sha256,
                download_count,
                created_ms,
                has_sig,
                status,
            }
        },
    ))
}

// ============ 公开面 handlers ============

async fn public_releases(
    State(app): State<AppState>,
) -> Result<Json<PublicReleasesResponse>, ApiError> {
    let items = published_releases(&app.pool).await?;
    Ok(Json(PublicReleasesResponse { items }))
}

async fn public_latest(State(app): State<AppState>) -> Result<Json<PublicReleaseJson>, ApiError> {
    let items = published_releases(&app.pool).await?;
    items
        .into_iter()
        .next()
        .ok_or_else(|| (StatusCode::NOT_FOUND, "暂无发布版本".to_string()))
        .map(Json)
}

/// 已发布版本(版本号降序)+ 各平台资产
async fn published_releases(pool: &PgPool) -> Result<Vec<PublicReleaseJson>, ApiError> {
    type ReleaseRow = (String, String, String, i64);
    let releases: Vec<ReleaseRow> = sqlx::query_as(
        "SELECT id, version, notes, COALESCE(published_ms, created_ms) \
         FROM releases WHERE status = 'published'",
    )
    .fetch_all(pool)
    .await
    .map_err(internal)?;

    let ids: Vec<String> = releases.iter().map(|r| r.0.clone()).collect();
    // 公开面只出 listed 资产(单平台下架即对官网隐藏)
    let mut grouped = fetch_assets(pool, &ids, true).await?;

    let mut items: Vec<PublicReleaseJson> = releases
        .into_iter()
        .map(|(id, version, notes, published_ms)| {
            let own = grouped.remove(&id).unwrap_or_default();
            PublicReleaseJson {
                id,
                version,
                notes,
                published_ms,
                assets: own
                    .into_iter()
                    .map(|a| AssetJson {
                        id: a.id,
                        platform: a.platform,
                        filename: a.filename,
                        size_bytes: a.size_bytes,
                        download_count: a.download_count,
                    })
                    .collect(),
            }
        })
        .collect();
    items.sort_by(|a, b| compare_versions(&b.version, &a.version));
    Ok(items)
}

// ============ 更新清单(检查更新,2026-11-22) ============

/// 桌面靶 → (资产平台, Tauri 平台键)。与 release.yml matrix 一一对应。
const DESKTOP_TARGETS: [(&str, &str, &str); 3] = [
    ("windows-x86_64", "windows", "windows-x86_64"),
    ("linux-x86_64", "linux", "linux-x86_64"),
    ("darwin-aarch64", "mac", "darwin-aarch64"),
];

/// 更新清单靶(路径参数)
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum UpdateTarget {
    /// 桌面靶:返回 Tauri dynamic JSON(platform 字段, tauri 平台键)
    Desktop {
        platform: &'static str,
        tauri_key: &'static str,
    },
    /// Android 靶:返回 versionCode 比较所需字段
    Android,
}

fn parse_target(s: &str) -> Option<UpdateTarget> {
    if s == "android" {
        return Some(UpdateTarget::Android);
    }
    DESKTOP_TARGETS
        .iter()
        .find(|(t, _, _)| *t == s)
        .map(|(_, platform, key)| UpdateTarget::Desktop {
            platform,
            tauri_key: key,
        })
}

/// ms → RFC 3339(Tauri 清单 pub_date 格式)
fn pub_date_rfc3339(ms: i64) -> Option<String> {
    chrono::DateTime::from_timestamp_millis(ms).map(|d| d.to_rfc3339())
}

/// 公网基址(桌面 Tauri 清单的绝对 url 用,2026-12-22 修复):scheme 取
/// X-Forwarded-Proto 首个合法值(Caddy 反代必写;回环直连冒烟缺省 http),
/// host 取 Host 头。插件以 `Url` 反序列化清单 url 字段,相对路径会让检查
/// 更新在反序列化阶段直接报错。
///
/// 信任边界:清单响应本身无签名,但 URL 被篡改也无法通过插件的 minisign
/// 验签(签名锚定的是工件字节,不是地址);且 8080 仅监听回环、公网流量
/// 必经 Caddy(Host 即真实域名),Header 注入面收敛。
fn public_base_url(headers: &HeaderMap) -> Result<String, ApiError> {
    let host = headers
        .get(header::HOST)
        .and_then(|v| v.to_str().ok())
        .map(str::trim)
        .filter(|h| {
            !h.is_empty()
                && h.len() <= 253
                && !h.contains(['/', '\\'])
                && !h.contains(char::is_whitespace)
        })
        .ok_or((StatusCode::BAD_REQUEST, "Host 头缺失或非法".to_string()))?;
    let scheme = headers
        .get("x-forwarded-proto")
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.split(',').next())
        .map(str::trim)
        .filter(|s| *s == "http" || *s == "https")
        .unwrap_or("http");
    Ok(format!("{scheme}://{host}"))
}

#[derive(Serialize)]
struct TauriPlatformJson {
    signature: String,
    url: String,
}

#[derive(Serialize)]
struct TauriManifestJson {
    version: String,
    notes: String,
    pub_date: String,
    platforms: HashMap<&'static str, TauriPlatformJson>,
}

#[derive(Serialize)]
struct AndroidManifestJson {
    version: String,
    /// Android 系统覆盖安装的硬闸:必须严格大于已装版本
    version_code: i64,
    notes: String,
    /// 公开下载相对路径(客户端拼服务器地址)
    download_path: String,
    size_bytes: i64,
    sha256: String,
    pub_date: String,
}

/// 清单候选行(最新已发布版本 × 指定平台资产)
struct ManifestCandidate {
    version: String,
    notes: String,
    published_ms: i64,
    version_code: Option<i64>,
    asset_id: String,
    size_bytes: i64,
    sha256: String,
    sig_content: Option<String>,
}

async fn manifest_candidates(
    pool: &PgPool,
    platform: &str,
) -> Result<Vec<ManifestCandidate>, ApiError> {
    type Row = (
        String,
        String,
        i64,
        Option<i64>,
        String,
        i64,
        String,
        Option<String>,
    );
    let rows: Vec<Row> = sqlx::query_as(
        "SELECT r.version, r.notes, COALESCE(r.published_ms, r.created_ms), r.version_code, \
         a.id, a.size_bytes, a.sha256, a.sig_content \
         FROM releases r JOIN release_assets a ON a.release_id = r.id \
         WHERE r.status = 'published' AND a.platform = $1 AND a.status = 'listed'",
    )
    .bind(platform)
    .fetch_all(pool)
    .await
    .map_err(internal)?;
    let mut out: Vec<ManifestCandidate> = rows
        .into_iter()
        .map(
            |(
                version,
                notes,
                published_ms,
                version_code,
                asset_id,
                size_bytes,
                sha256,
                sig_content,
            )| {
                ManifestCandidate {
                    version,
                    notes,
                    published_ms,
                    version_code,
                    asset_id,
                    size_bytes,
                    sha256,
                    sig_content,
                }
            },
        )
        .collect();
    // 最新版本优先(与公开列表同一套比较语义)
    out.sort_by(|a, b| compare_versions(&b.version, &a.version));
    Ok(out)
}

/// 更新清单端点:按靶返回机器可读清单。
/// - 桌面靶:Tauri dynamic JSON,单平台条目;资产无签名 → 204(无可用更新,
///   插件原生语义;宁可不推,不可给出验签必败的更新)
/// - android 靶:versionCode 格式;版本未录 version_code → 204
async fn update_manifest(
    Path(target): Path<String>,
    State(app): State<AppState>,
    headers: HeaderMap,
) -> Result<Response, ApiError> {
    let Some(target) = parse_target(&target) else {
        return Err((StatusCode::NOT_FOUND, "未知更新靶".to_string()));
    };
    match target {
        UpdateTarget::Desktop {
            platform,
            tauri_key,
        } => {
            let candidates = manifest_candidates(&app.pool, platform).await?;
            // 签名缺失的版本直接跳过(取「最新的带签名版本」而非「最新版本」)
            let Some(c) = candidates.into_iter().find(|c| c.sig_content.is_some()) else {
                return Ok(StatusCode::NO_CONTENT.into_response());
            };
            let Some(pub_date) = pub_date_rfc3339(c.published_ms) else {
                return Err((
                    StatusCode::INTERNAL_SERVER_ERROR,
                    "发布时间非法".to_string(),
                ));
            };
            // 插件按绝对 Url 反序列化(ReleaseManifestPlatform.url: Url),
            // 相对路径会让检查更新直接失败 —— 用反代头拼公网基址
            let base = public_base_url(&headers)?;
            let mut platforms = HashMap::new();
            platforms.insert(
                tauri_key,
                TauriPlatformJson {
                    signature: c.sig_content.unwrap_or_default(),
                    url: format!("{base}/api/public/download/{}", c.asset_id),
                },
            );
            Ok((
                [(header::CACHE_CONTROL, "no-store")],
                Json(TauriManifestJson {
                    version: c.version,
                    notes: c.notes,
                    pub_date,
                    platforms,
                }),
            )
                .into_response())
        }
        UpdateTarget::Android => {
            let candidates = manifest_candidates(&app.pool, "android").await?;
            let Some(c) = candidates.into_iter().find(|c| c.version_code.is_some()) else {
                return Ok(StatusCode::NO_CONTENT.into_response());
            };
            let Some(pub_date) = pub_date_rfc3339(c.published_ms) else {
                return Err((
                    StatusCode::INTERNAL_SERVER_ERROR,
                    "发布时间非法".to_string(),
                ));
            };
            Ok((
                [(header::CACHE_CONTROL, "no-store")],
                Json(AndroidManifestJson {
                    version: c.version,
                    version_code: c.version_code.unwrap_or_default(),
                    notes: c.notes,
                    download_path: format!("/api/public/download/{}", c.asset_id),
                    size_bytes: c.size_bytes,
                    sha256: c.sha256,
                    pub_date,
                }),
            )
                .into_response())
        }
    }
}

/// 流式下载:先自增计数(best-effort)再回流;响应开始后不得再做任何副作用。
async fn download(
    State(app): State<AppState>,
    Path(asset_id): Path<String>,
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
) -> Result<Response, ApiError> {
    if !app.release_limiter.check(addr.ip()) {
        return Ok((
            StatusCode::TOO_MANY_REQUESTS,
            [("Retry-After", "60")],
            "下载过于频繁,请一分钟后再试",
        )
            .into_response());
    }
    let Some(dir) = app.release_files_dir.clone() else {
        return Err((StatusCode::NOT_FOUND, "资产不存在".to_string()));
    };
    let row: Option<(String, String, i64, String, String)> = sqlx::query_as(
        "SELECT a.storage_path, a.filename, a.size_bytes, r.status, a.status \
         FROM release_assets a JOIN releases r ON r.id = a.release_id WHERE a.id = $1",
    )
    .bind(&asset_id)
    .fetch_optional(&app.pool)
    .await
    .map_err(internal)?;
    let Some((storage_path, filename, size_bytes, release_status, asset_status)) = row else {
        return Err((StatusCode::NOT_FOUND, "资产不存在".to_string()));
    };
    // 版本下架与单平台下架对下载者一视同仁:都报 404,不暴露资产存在性
    if release_status != "published" || asset_status != "listed" {
        return Err((StatusCode::NOT_FOUND, "资产不存在".to_string()));
    }
    let _ =
        sqlx::query("UPDATE release_assets SET download_count = download_count + 1 WHERE id = $1")
            .bind(&asset_id)
            .execute(&app.pool)
            .await;

    let file = match tokio::fs::File::open(dir.join(&storage_path)).await {
        Ok(f) => f,
        Err(e) => {
            log::error!("安装包文件缺失({storage_path}): {e}");
            return Err((
                StatusCode::INTERNAL_SERVER_ERROR,
                "文件暂不可用".to_string(),
            ));
        }
    };
    // Content-Disposition:ASCII 兜底 + RFC 5987 UTF-8(中文文件名)
    let ascii: String = filename
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || matches!(c, '.' | '_' | '-') {
                c
            } else {
                '_'
            }
        })
        .collect();
    let encoded = utf8_percent_encode(&filename, NON_ALPHANUMERIC).to_string();
    Response::builder()
        .status(StatusCode::OK)
        .header(header::CONTENT_TYPE, "application/octet-stream")
        .header(header::CONTENT_LENGTH, size_bytes.to_string())
        .header("X-Content-Type-Options", "nosniff")
        .header(
            header::CONTENT_DISPOSITION,
            format!("attachment; filename=\"{ascii}\"; filename*=UTF-8''{encoded}"),
        )
        .body(Body::from_stream(ReaderStream::new(file)))
        .map_err(|e| {
            (
                StatusCode::INTERNAL_SERVER_ERROR,
                format!("构造响应失败: {e}"),
            )
        })
}

// ============ 单测(纯逻辑;CI cargo test 无 PG,DB 路径不在本文件测) ============

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_platform_accepts_exactly_the_six_values() {
        for p in PLATFORMS {
            assert_eq!(parse_platform(p), Some(p));
        }
        assert_eq!(parse_platform("Windows"), None); // 大小写敏感,规范化在 BFF/前端
        assert_eq!(parse_platform("windows11"), None);
        assert_eq!(parse_platform(""), None);
    }

    #[test]
    fn validate_ext_checks_whitelist_on_last_segment() {
        assert_eq!(validate_ext("PomoFlow-0.2.0-setup.exe"), Some("exe"));
        assert_eq!(validate_ext("POMOFLOW.DMG"), Some("dmg"));
        assert_eq!(validate_ext("app.apk"), Some("apk"));
        assert_eq!(validate_ext("installer"), None); // 无扩展
                                                     // gz 特批在表(macOS 更新包 .app.tar.gz);其他多段扩展仍拒
        assert_eq!(validate_ext("PomoFlow.app.tar.gz"), Some("gz"));
        assert_eq!(validate_ext("archive.tar.bz2"), None);
        assert_eq!(validate_ext("file."), None); // 空扩展
        assert_eq!(validate_ext("x.abcdefghi"), None); // 超 8 字符
    }

    #[test]
    fn sanitize_display_name_strips_hostile_chars_keeps_cjk() {
        assert_eq!(
            sanitize_display_name("  安装包 0.2.0.exe  "),
            "安装包 0.2.0.exe"
        );
        assert_eq!(sanitize_display_name("a\"b\\c/d.exe"), "abcd.exe");
        assert_eq!(sanitize_display_name("x\u{0000}\u{0007}y.exe"), "xy.exe");
        assert_eq!(sanitize_display_name("name.. ."), "name"); // 尾点尾空格
        assert_eq!(sanitize_display_name("../../etc/passwd"), "....etcpasswd");
        // 200 字节上限按字符边界截断,不 panic
        let long = "中".repeat(300);
        let got = sanitize_display_name(&long);
        assert!(got.len() <= DISPLAY_NAME_MAX_BYTES);
        assert!(got.chars().all(|c| c == '中'));
    }

    #[test]
    fn valid_version_shape() {
        assert!(valid_version("0.2.0"));
        assert!(valid_version("1.0.0-beta+build.1"));
        assert!(valid_version("  v2026.10.18  "));
        assert!(!valid_version(""));
        assert!(!valid_version("版本 1")); // 非 ASCII
        assert!(!valid_version(&"a".repeat(51)));
    }

    #[test]
    fn compare_versions_numeric_and_prerelease() {
        use std::cmp::Ordering::*;
        assert_eq!(compare_versions("0.2.10", "0.2.9"), Greater);
        assert_eq!(compare_versions("1.0.0", "1.0.0"), Equal);
        assert_eq!(compare_versions("1.0.0-beta", "1.0.0"), Less);
        assert_eq!(compare_versions("1.0", "1.0.1"), Less);
        assert_eq!(compare_versions("2.0", "1.9.9"), Greater);
        // 段类型不一致回退字符串序
        assert_eq!(compare_versions("a.b", "a.c"), Less);
        assert_eq!(compare_versions("abc", "abd"), Less);
    }

    // ===== 更新清单(检查更新)=====

    #[test]
    fn json_err_body_is_jq_safe() {
        // 契约:json_err 的响应体必须是合法 JSON(0.2.3 教训 —— 纯文本
        // 409 在 curl|jq 管道里炸解析,拖垮整条入库兜底链)
        let body = json_err(StatusCode::CONFLICT, "版本号已存在").1;
        let v: serde_json::Value = serde_json::from_str(&body).expect("error body 必须为合法 JSON");
        assert_eq!(v["error"].as_str(), Some("版本号已存在"));
    }

    #[test]
    fn download_latest_platform_whitelist() {
        // 合法平台 = 资产 platform 列取值域(android/windows/linux/mac)
        assert_eq!(valid_download_platform("android"), Some("android"));
        assert_eq!(valid_download_platform("windows"), Some("windows"));
        assert_eq!(valid_download_platform("linux"), Some("linux"));
        assert_eq!(valid_download_platform("mac"), Some("mac"));
        // 非法输入一律 None(404),不暴露资产存在性
        assert_eq!(valid_download_platform("win"), None);
        assert_eq!(valid_download_platform("Android"), None);
        assert_eq!(valid_download_platform(""), None);
    }

    #[test]
    fn parse_target_accepts_desktop_and_android_only() {
        assert_eq!(
            parse_target("windows-x86_64"),
            Some(UpdateTarget::Desktop {
                platform: "windows",
                tauri_key: "windows-x86_64"
            })
        );
        assert_eq!(
            parse_target("linux-x86_64"),
            Some(UpdateTarget::Desktop {
                platform: "linux",
                tauri_key: "linux-x86_64"
            })
        );
        assert_eq!(
            parse_target("darwin-aarch64"),
            Some(UpdateTarget::Desktop {
                platform: "mac",
                tauri_key: "darwin-aarch64"
            })
        );
        assert_eq!(parse_target("android"), Some(UpdateTarget::Android));
        // 非法靶:裸平台名、iOS 资产平台、大小写、乱串
        assert_eq!(parse_target("windows"), None);
        assert_eq!(parse_target("mac"), None);
        assert_eq!(parse_target("ios"), None);
        assert_eq!(parse_target("Windows-X86_64"), None);
        assert_eq!(parse_target(""), None);
    }

    #[test]
    fn pub_date_rfc3339_formats_millis() {
        // 2026-01-01T00:00:00Z
        assert_eq!(
            pub_date_rfc3339(1_767_225_600_000).as_deref(),
            Some("2026-01-01T00:00:00+00:00")
        );
        // 带毫秒截断输出(RFC 3339 合法形式,chrono to_rfc3330 保留毫秒)
        assert_eq!(
            pub_date_rfc3339(1_767_225_600_001).as_deref(),
            Some("2026-01-01T00:00:00.001+00:00")
        );
    }

    #[test]
    fn sig_normalization_canonicalizes_to_base64() {
        use base64::Engine as _;
        let armored = "untrusted comment: signature from tauri secret key\n\
                       RURrZ1Z6\n\
                       trusted comment: timestamp:1797874510\tfile:a.exe\tversion:0.2.1\n\
                       Z2xvYmFs\n";
        let b64 = base64::engine::general_purpose::STANDARD.encode(armored);
        // tauri .sig 文件(base64 单行,CI/first-release.sh 直传)→ 原样入库
        assert_eq!(normalize_sig_to_base64(&b64).as_deref(), Some(b64.as_str()));
        // armored 明文(minisign CLI 直出)→ 转 base64 入库
        assert_eq!(
            normalize_sig_to_base64(armored).as_deref(),
            Some(b64.as_str())
        );
        // 解码后非 armored 的 base64 / 垃圾文本 / 空串 / 多行 base64 → 拒
        let not_sig = base64::engine::general_purpose::STANDARD.encode("hello world");
        assert_eq!(normalize_sig_to_base64(&not_sig), None);
        assert_eq!(normalize_sig_to_base64("dGhpcyBpcyBub3QgYSBzaWc="), None);
        assert_eq!(normalize_sig_to_base64(""), None);
        assert_eq!(normalize_sig_to_base64(&format!("{b64}\n{b64}")), None);
    }

    #[test]
    fn public_base_url_follows_forwarded_headers() {
        let mut h = HeaderMap::new();
        h.insert(header::HOST, "pomoflow.szdcxd.com.cn".parse().unwrap());
        h.insert("x-forwarded-proto", "https".parse().unwrap());
        assert_eq!(
            public_base_url(&h).unwrap(),
            "https://pomoflow.szdcxd.com.cn"
        );
        // 多跳代理:X-Forwarded-Proto 取首个合法值
        h.insert("x-forwarded-proto", "https, http".parse().unwrap());
        assert_eq!(
            public_base_url(&h).unwrap(),
            "https://pomoflow.szdcxd.com.cn"
        );
        // 回环直连(本机冒烟):无 XFP → http + Host 原样
        let loopback = HeaderMap::from_iter([(header::HOST, "127.0.0.1:8080".parse().unwrap())]);
        assert_eq!(public_base_url(&loopback).unwrap(), "http://127.0.0.1:8080");
        // Host 缺失 / Host 注入路径 → 400
        assert!(public_base_url(&HeaderMap::new()).is_err());
        let evil = HeaderMap::from_iter([(header::HOST, "evil.com/x".parse().unwrap())]);
        assert!(public_base_url(&evil).is_err());
    }
}
