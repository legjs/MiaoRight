//! MiaoRight adapter. Dufs v0.47.0 remains responsible for listing and streaming downloads.
//! Mutations use capability-relative handles, temporary files and atomic publication.
use crate::{args::Args, http_utils::body_full, server::{Request, Response, Server}};
use anyhow::{bail, Context, Result};
use base64::{engine::general_purpose::STANDARD, Engine};
use cap_std::{ambient_authority, fs::{Dir, OpenOptions}};
use http_body_util::{BodyExt, Limited};
use hyper::{header::{HeaderValue, CONTENT_TYPE, SET_COOKIE}, Method, StatusCode};
use hyper_util::{rt::{TokioExecutor, TokioIo}, server::conn::auto::Builder};
use serde::{Deserialize, Serialize};
use std::{collections::HashMap, net::{IpAddr, SocketAddr}, path::{Component, Path, PathBuf}, sync::{Arc, atomic::AtomicBool}, time::{Duration, Instant}};
use subtle::ConstantTimeEq;
use tokio::{io::{AsyncBufReadExt, AsyncWriteExt, BufReader}, net::TcpListener, sync::{Mutex, Semaphore}};
use uuid::Uuid;

const ANONYMOUS: &str = "00000000-0000-0000-0000-000000000000";

#[derive(Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Config { #[serde(rename = "bindIP")] bind_ip: IpAddr, port: u16, users: Vec<User>, shares: Vec<Share>, #[serde(default = "upload_limit")] max_upload_bytes: u64, #[serde(default)] hostnames: Vec<String> }
fn upload_limit() -> u64 { 20 * 1024 * 1024 * 1024 }
#[derive(Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
struct User { id: String, name: String, salt: String, password_hash: String, enabled: bool }
#[derive(Clone, Deserialize)]
struct Share { id: String, name: String, path: PathBuf, enabled: bool, grants: Vec<Grant> }
#[derive(Clone, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
struct Grant { #[serde(rename = "userID")] user_id: String, read: bool, upload: bool, overwrite: bool, delete: bool }
struct Mount { share: Share, root: PathBuf, server: Arc<Server>, directory: Option<Arc<Dir>>, identity: (u64, u64) }
struct State { config: Config, mounts: Vec<Mount>, sessions: Mutex<HashMap<String,(String,Instant)>>, attempts: Mutex<HashMap<IpAddr,(u32,Instant)>>, logins: Arc<Semaphore>, writes: Arc<Semaphore> }

pub async fn run() -> Result<()> {
    let mut lines = BufReader::new(tokio::io::stdin()).lines();
    let line = lines.next_line().await?.context("Missing configuration on stdin")?;
    let config: Config = serde_json::from_str(&line)?;
    if config.bind_ip.is_unspecified() || config.bind_ip.is_multicast() { bail!("Select a specific local interface"); }
    let mut mounts = Vec::new();
    for share in config.shares.iter().filter(|s| s.enabled) {
        Uuid::parse_str(&share.id)?;
        let root = std::fs::canonicalize(&share.path)?;
        let metadata = std::fs::metadata(&root)?;
        let directory = if metadata.is_dir() { Some(Arc::new(Dir::open_ambient_dir(&root, ambient_authority())?)) } else { None };
        let args = Args { serve_path: root.clone(), path_is_file: metadata.is_file(), path_prefix: format!("s/{}", share.id), uri_prefix: format!("/s/{}/", share.id), hidden: vec![".miaoright-*".into(), ".DS_Store".into()], ..Args::default() };
        mounts.push(Mount { share: share.clone(), root, directory, identity: identity(&metadata), server: Arc::new(Server::init(args, Arc::new(AtomicBool::new(true)))?) });
    }
    let listener = TcpListener::bind(SocketAddr::new(config.bind_ip, config.port)).await?;
    let port = listener.local_addr()?.port();
    let state = Arc::new(State { config: Config { port, ..config }, mounts, sessions: Mutex::new(HashMap::new()), attempts: Mutex::new(HashMap::new()), logins: Arc::new(Semaphore::new(2)), writes: Arc::new(Semaphore::new(4)) });
    println!("{{\"ready\":{port}}}");
    let connections = Arc::new(Semaphore::new(32));
    let accepting = async {
        loop {
            let permit = connections.clone().acquire_owned().await?;
            let (stream, address) = listener.accept().await?;
            let state = state.clone();
            tokio::spawn(async move {
                let _permit = permit;
                let service = hyper::service::service_fn(move |request| {
                    let state = state.clone();
                    async move { Ok::<_, std::convert::Infallible>(match state.route(request, address).await { Ok(r) => r, Err(_) => response(StatusCode::INTERNAL_SERVER_ERROR,"Operation failed. / 操作失败，请检查文件访问权限。") }) }
                });
                let _ = Builder::new(TokioExecutor::new()).http1().timer(hyper_util::rt::TokioTimer::new()).header_read_timeout(Duration::from_secs(15)).serve_connection(TokioIo::new(stream), service).await;
            });
        }
        #[allow(unreachable_code)] Ok::<(),anyhow::Error>(())
    };
    let mut terminate = tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate())?;
    tokio::select! {
        _ = terminate.recv() => {},
        result = accepting => result?,
        _ = lines.next_line() => {}, // Parent closes stdin on stop, quit, or crash.
        _ = tokio::signal::ctrl_c() => {},
    }
    Ok(())
}

impl State {
    async fn route(self: Arc<Self>, req: Request, remote: SocketAddr) -> Result<Response> {
        let host = req.headers().get("host").and_then(|h| h.to_str().ok()).unwrap_or_default();
        let expected = format!("{}:{}", self.config.bind_ip, self.config.port);
        let allowed_host = |value: &str| {
            value.eq_ignore_ascii_case(&expected) || self.config.hostnames.iter().any(|name| {
                value.eq_ignore_ascii_case(&format!("{}:{}", name, self.config.port))
            })
        };
        if !allowed_host(host) { return Ok(response(StatusCode::FORBIDDEN,"Invalid host")); }
        if let Some(origin) = req.headers().get("origin") {
            let origin = origin.to_str().ok().unwrap_or_default();
            let origin_host = origin.strip_prefix("http://").unwrap_or_default();
            if !allowed_host(origin_host) { return Ok(response(StatusCode::FORBIDDEN,"Invalid origin")); }
        }
        if req.headers().get("sec-fetch-site").and_then(|h| h.to_str().ok()) == Some("cross-site") { return Ok(response(StatusCode::FORBIDDEN,"Cross-site request refused")); }
        let path = req.uri().path();
        if path == "/" && req.method() == Method::GET { return Ok(page(include_str!("../assets/miaoright.html"),"text/html; charset=utf-8")); }
        if path == "/app.js" && req.method() == Method::GET { return Ok(page(include_str!("../assets/miaoright.js"),"application/javascript")); }
        if path == "/app.css" && req.method() == Method::GET { return Ok(page(include_str!("../assets/miaoright.css"),"text/css")); }
        if path == "/api/login" && req.method() == Method::POST { return self.login(req, remote.ip()).await; }
        if path == "/api/logout" && req.method() == Method::POST {
            if let Some(token) = session_cookie(&req) { self.sessions.lock().await.remove(&token); }
            let mut res = response(StatusCode::OK,"{}"); res.headers_mut().insert(SET_COOKIE,HeaderValue::from_static("miaoright=; Path=/; HttpOnly; SameSite=Strict; Max-Age=0")); return Ok(res);
        }
        let token = session_cookie(&req).unwrap_or_default();
        let authenticated = {
            let mut sessions = self.sessions.lock().await;
            sessions.retain(|_,(_,expires)| *expires > Instant::now());
            sessions.get(&token).map(|(user,_)| user.clone())
        };
        let is_anonymous = authenticated.is_none();
        // Anonymous browsing is allowed only on items that explicitly grant it.
        let guest_readable = self.mounts.iter().any(|m| m.share.grants.iter().any(|g| g.user_id == ANONYMOUS && g.read));
        let user_id = authenticated.unwrap_or_else(|| ANONYMOUS.to_owned());
        let has_accounts = self.config.users.iter().any(|user| user.enabled);
        if path == "/api/shares" && req.method() == Method::GET {
            if is_anonymous && !guest_readable && has_accounts && !self.mounts.is_empty() {
                return Ok(response(StatusCode::UNAUTHORIZED,"Please sign in. / 请登录。"));
            }
            let shares: Vec<_> = self.mounts.iter().filter_map(|m| {
                let grant = m.share.grants.iter().find(|g| g.user_id == user_id && g.read)?;
                Some(serde_json::json!({"id":m.share.id,"name":m.share.name,"directory":m.directory.is_some(),"maxUploadBytes":self.config.max_upload_bytes,"permissions":grant}))
            }).collect();
            let mut res = page(&serde_json::to_string(&shares)?,"application/json");
            res.headers_mut().insert("x-miaoright-user",HeaderValue::from_static(if is_anonymous && guest_readable { "anonymous" } else if is_anonymous { "public-empty" } else { "account" }));
            res.headers_mut().insert("x-miaoright-anonymous-enabled",HeaderValue::from_static(if guest_readable { "true" } else { "false" }));
            res.headers_mut().insert("x-miaoright-accounts-enabled",HeaderValue::from_static(if has_accounts { "true" } else { "false" }));
            return Ok(res);
        }
        let Some(rest) = path.strip_prefix("/s/") else { return Ok(response(StatusCode::NOT_FOUND,"Not found")); };
        let (id, relative) = rest.split_once('/').unwrap_or((rest,""));
        let Some(mount) = self.mounts.iter().find(|m| m.share.id == id) else { return Ok(response(StatusCode::NOT_FOUND,"Not found")); };
        let Some(grant) = mount.share.grants.iter().find(|g| g.user_id == user_id && g.read) else { return Ok(response(StatusCode::NOT_FOUND,"Not found")); };
        let Some(relative) = safe_relative(relative) else { return Ok(response(StatusCode::BAD_REQUEST,"Invalid path")); };
        if std::fs::metadata(&mount.share.path).map(|m| identity(&m)).ok() != Some(mount.identity) { return Ok(response(StatusCode::GONE,"Shared item moved or unavailable")); }
        if matches!(*req.method(),Method::GET | Method::HEAD) {
            let target = if mount.directory.is_some() { mount.root.join(&relative) } else { if !relative.is_empty() { return Ok(response(StatusCode::NOT_FOUND,"Not found")); } mount.root.clone() };
            let canonical = match std::fs::canonicalize(&target) { Ok(p) if p.starts_with(&mount.root) => p, _ => return Ok(response(StatusCode::NOT_FOUND,"Not found")) };
            // Only expose the JSON directory API, never render user-supplied HTML.
            if canonical.is_dir() && req.uri().query() != Some("json") { return Ok(response(StatusCode::BAD_REQUEST,"Use the file browser")); }
            let file = canonical.is_file();
            let mut res = mount.server.clone().handle(req).await?;
            secure_headers(&mut res);
            if file {
                let name = canonical.file_name().unwrap_or_default().to_str().unwrap_or("file");
                let inline = inline_viewable(name);
                let disposition = if inline { "inline" } else { "attachment" };
                res.headers_mut().insert("content-disposition", HeaderValue::from_str(&format!("{}; filename*=UTF-8''{}", disposition, percent_encoding::utf8_percent_encode(name, percent_encoding::NON_ALPHANUMERIC)))?);
                if inline && text_preview(name) { res.headers_mut().insert("content-security-policy", HeaderValue::from_static("sandbox")); }
            }
            return Ok(res);
        }
        let Some(dir) = mount.directory.clone() else { return Ok(response(StatusCode::FORBIDDEN,"Single files are read-only")); };
        if relative.is_empty() { return Ok(response(StatusCode::FORBIDDEN,"Cannot change the shared root")); }
        let _permit = self.writes.clone().acquire_owned().await?;
        match req.method().as_str() {
            "PUT" if grant.upload => self.upload(req, dir, relative, grant.overwrite).await,
            "MKCOL" if grant.upload => {
                let result = tokio::task::spawn_blocking(move || dir.create_dir_all(&relative)).await?;
                Ok(if result.is_ok() { response(StatusCode::CREATED,"") } else { response(StatusCode::FORBIDDEN,"Cannot create folder") })
            },
            "DELETE" if grant.delete => {
                let result = tokio::task::spawn_blocking(move || {
                    let meta = dir.symlink_metadata(&relative)?;
                    if meta.is_dir() { dir.remove_dir_all(&relative) } else { dir.remove_file(&relative) }
                }).await?;
                Ok(if result.is_ok() { response(StatusCode::NO_CONTENT,"") } else { response(StatusCode::FORBIDDEN,"Cannot delete item") })
            },
            _ => Ok(response(StatusCode::FORBIDDEN,"Permission denied. / 没有此操作权限。")),
        }
    }

    async fn login(&self, req: Request, ip: IpAddr) -> Result<Response> {
        {
            let mut attempts = self.attempts.lock().await;
            attempts.retain(|_,(_,at)| at.elapsed() < Duration::from_secs(60));
            if attempts.len() >= 1024 || attempts.get(&ip).map(|(n,_)| *n >= 10).unwrap_or(false) { return Ok(response(StatusCode::TOO_MANY_REQUESTS,"Try again in one minute. / 请一分钟后重试。")); }
            attempts.entry(ip).or_insert((0,Instant::now())).0 += 1;
        }
        #[derive(Deserialize)] struct Login { username: String, password: String }
        let bytes = match Limited::new(req.into_body(),4096).collect().await { Ok(b) => b.to_bytes(), Err(_) => return Ok(response(StatusCode::PAYLOAD_TOO_LARGE,"Request too large")) };
        let login: Login = match serde_json::from_slice(&bytes) { Ok(v) => v, Err(_) => return Ok(response(StatusCode::BAD_REQUEST,"Invalid login")) };
        let user = self.config.users.iter().find(|u| u.enabled && u.name == login.username).cloned();
        let _permit = self.logins.clone().acquire_owned().await?;
        let verified = tokio::task::spawn_blocking(move || {
            let (salt, expected) = user.as_ref().and_then(|u| Some((STANDARD.decode(&u.salt).ok()?,STANDARD.decode(&u.password_hash).ok()?))).unwrap_or((vec![0;16],vec![0;32]));
            let mut actual = [0u8;32];
            pbkdf2::pbkdf2_hmac::<sha2_compat::Sha256>(login.password.as_bytes(),&salt,600_000,&mut actual);
            if actual.as_slice().ct_eq(expected.as_slice()).into() { user.map(|u| u.id) } else { None }
        }).await?;
        let Some(user) = verified else { return Ok(response(StatusCode::UNAUTHORIZED,"Incorrect username or password. / 用户名或密码错误。")); };
        self.attempts.lock().await.remove(&ip);
        let token = format!("{}{}",Uuid::new_v4().simple(),Uuid::new_v4().simple());
        let mut sessions = self.sessions.lock().await;
        sessions.retain(|_,(_,expires)| *expires > Instant::now());
        if sessions.len() >= 128 { return Ok(response(StatusCode::TOO_MANY_REQUESTS,"Too many sessions")); }
        sessions.insert(token.clone(),(user,Instant::now()+Duration::from_secs(7200)));
        let mut res = response(StatusCode::OK,"{}");
        res.headers_mut().insert(SET_COOKIE,HeaderValue::from_str(&format!("miaoright={token}; Path=/; HttpOnly; SameSite=Strict; Max-Age=7200"))?);
        Ok(res)
    }

    async fn upload(&self, req: Request, dir: Arc<Dir>, relative: String, overwrite: bool) -> Result<Response> {
        if req.headers().get("content-length").and_then(|v| v.to_str().ok()).and_then(|v| v.parse::<u64>().ok()).map(|v| v>self.config.max_upload_bytes).unwrap_or(false) { return Ok(response(StatusCode::PAYLOAD_TOO_LARGE,"File exceeds upload limit")); }
        let path = Path::new(&relative);
        let parent = path.parent().unwrap_or(Path::new(""));
        // Browser directory uploads preserve relative paths, but stay within this capability.
        dir.create_dir_all(parent)?;
        if !overwrite && dir.symlink_metadata(path).is_ok() { return Ok(response(StatusCode::CONFLICT,"Name exists. / 名称已存在。")); }
        if dir.symlink_metadata(path).map(|m| m.is_dir() || m.file_type().is_symlink()).unwrap_or(false) { return Ok(response(StatusCode::CONFLICT,"Cannot replace a folder or link")); }
        let temp = parent.join(format!(".miaoright-upload-{}",Uuid::new_v4()));
        let file = dir.open_with(&temp, OpenOptions::new().write(true).create_new(true))?;
        struct Cleanup { dir: Arc<Dir>, path: PathBuf }
        impl Drop for Cleanup { fn drop(&mut self) { let _ = self.dir.remove_file(&self.path); } }
        let _cleanup = Cleanup { dir:dir.clone(),path:temp.clone() };
        let mut output = tokio::fs::File::from_std(file.into_std());
        let mut body = req.into_body(); let mut size = 0u64;
        while let Some(frame) = body.frame().await {
            let frame = frame?;
            if let Ok(data) = frame.into_data() {
                size = size.saturating_add(data.len() as u64);
                if size > self.config.max_upload_bytes { return Ok(response(StatusCode::PAYLOAD_TOO_LARGE,"File exceeds upload limit")); }
                output.write_all(&data).await?;
            }
        }
        output.sync_all().await?; drop(output);
        let result = if overwrite { dir.rename(&temp,&dir,path) } else { dir.hard_link(&temp,&dir,path) };
        if result.is_err() { return Ok(response(StatusCode::CONFLICT,"Cannot publish file; destination may have changed")); }
        Ok(response(StatusCode::CREATED,""))
    }
}

fn identity(m: &std::fs::Metadata) -> (u64,u64) { use std::os::unix::fs::MetadataExt; (m.dev(),m.ino()) }
fn safe_relative(path: &str) -> Option<String> {
    let decoded = percent_encoding::percent_decode_str(path).decode_utf8().ok()?;
    if decoded.contains(['\\','\0']) { return None; }
    for component in Path::new(decoded.as_ref()).components() {
        match component { Component::Normal(name) if !name.to_string_lossy().starts_with(".miaoright-") => {}, _ => return None }
    }
    Some(decoded.trim_end_matches('/').to_owned())
}
fn session_cookie(req: &Request) -> Option<String> { req.headers().get("cookie")?.to_str().ok()?.split(';').find_map(|v| v.trim().strip_prefix("miaoright=").map(str::to_owned)) }
fn response(status: StatusCode, text: &str) -> Response { let mut r = page(text,"text/plain; charset=utf-8"); *r.status_mut()=status; r }
fn page(text: &str, content_type: &'static str) -> Response { let mut r=Response::new(body_full(text.to_owned())); r.headers_mut().insert(CONTENT_TYPE,HeaderValue::from_static(content_type)); secure_headers(&mut r);r }
/// Types a browser can render safely without scripts. Everything else stays a download.
fn text_preview(name: &str) -> bool {
    let extension = name.rsplit('.').next().unwrap_or_default().to_ascii_lowercase();
    matches!(extension.as_str(), "txt" | "log" | "md" | "markdown" | "csv" | "json" | "xml")
}

fn inline_viewable(name: &str) -> bool {
    let extension = name.rsplit('.').next().unwrap_or_default().to_ascii_lowercase();
    matches!(extension.as_str(),
        "png" | "jpg" | "jpeg" | "gif" | "webp" | "bmp" | "ico" | "avif" |
        "pdf" | "txt" | "log" | "md" | "markdown" | "csv" | "json" | "xml" |
        "mp4" | "m4v" | "webm" | "mov" | "ogv" |
        "mp3" | "m4a" | "aac" | "wav" | "ogg" | "oga" | "flac")
}

fn secure_headers(r: &mut Response) {
    for (key,value) in [("cache-control","no-store"),("x-content-type-options","nosniff"),("referrer-policy","no-referrer"),("content-security-policy","default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; object-src 'none'; frame-ancestors 'none'; base-uri 'none'")] { r.headers_mut().insert(key,HeaderValue::from_static(value)); }
}
