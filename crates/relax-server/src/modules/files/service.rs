//! 文件服务（C3.6）：文件 CRUD + 行映射助手（供 `upload.rs` 复用）。
//! 分片上传生命周期拆在 `upload.rs`（init/put_chunk/complete/abort）。

use rusqlite::{params, Connection, OptionalExtension};

use super::{FileError, FileRecord, Upload};

pub const UPLOAD_TTL_SECONDS: i64 = 24 * 3600;

/// uploads 表列（顺序即 SELECT 绑定顺序，upload 生命周期与续传查询共用）。
pub const SELECT_UPLOAD: &str =
    "id, member_id, name, size, sha256, mime, chunk_size, received_chunks_json, \
     folder_id, source, captured_at, device_id, status, created_at, expires_at";

/// files 表列（顺序即 SELECT 绑定顺序，file CRUD 与照片去重共用）。
pub const SELECT_FILE: &str =
    "id, folder_id, name, rel_path, mime, size, sha256, storage_path, thumbnail_path, \
     source, captured_at, device_id, uploaded_by, version, created_at, updated_at, \
     deleted_at, recycled_at";

pub fn row_to_upload(r: &rusqlite::Row<'_>) -> rusqlite::Result<Upload> {
    let rc: String = r.get(7)?;
    Ok(Upload {
        id: r.get(0)?,
        member_id: r.get(1)?,
        name: r.get(2)?,
        size: r.get(3)?,
        sha256: r.get(4)?,
        mime: r.get(5)?,
        chunk_size: r.get(6)?,
        received_chunks: serde_json::from_str(&rc).unwrap_or_default(),
        folder_id: r.get(8)?,
        source: r.get(9)?,
        captured_at: r.get(10)?,
        device_id: r.get(11)?,
        status: r.get(12)?,
        created_at: r.get(13)?,
        expires_at: r.get(14)?,
    })
}

pub fn row_to_file(r: &rusqlite::Row<'_>) -> rusqlite::Result<FileRecord> {
    Ok(FileRecord {
        id: r.get(0)?,
        folder_id: r.get(1)?,
        name: r.get(2)?,
        rel_path: r.get(3)?,
        mime: r.get(4)?,
        size: r.get(5)?,
        sha256: r.get(6)?,
        storage_path: r.get(7)?,
        thumbnail_path: r.get(8)?,
        source: r.get(9)?,
        captured_at: r.get(10)?,
        device_id: r.get(11)?,
        uploaded_by: r.get(12)?,
        version: r.get(13)?,
        created_at: r.get(14)?,
        updated_at: r.get(15)?,
        deleted_at: r.get(16)?,
        recycled_at: r.get(17)?,
    })
}

pub fn upload_by_id(conn: &Connection, id: &str) -> Result<Option<Upload>, FileError> {
    conn.query_row(
        &format!("SELECT {SELECT_UPLOAD} FROM uploads WHERE id = ?1"),
        params![id],
        row_to_upload,
    )
    .optional()
    .map_err(|_| FileError::DbError)
}

pub fn file_by_id(conn: &Connection, id: &str) -> Result<Option<FileRecord>, FileError> {
    conn.query_row(
        &format!("SELECT {SELECT_FILE} FROM files WHERE id = ?1"),
        params![id],
        row_to_file,
    )
    .optional()
    .map_err(|_| FileError::DbError)
}

pub fn safe_id(id: &str) -> bool {
    !id.is_empty()
        && id
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
}

/// 把 Unix 秒转成 RFC3339 UTC（测试用固定时间，避免依赖当前时钟）。
pub fn epoch_to_rfc3339(secs: i64) -> String {
    let dt = chrono::DateTime::from_timestamp(secs, 0).unwrap_or_default();
    dt.format("%Y-%m-%dT%H:%M:%SZ").to_string()
}

/// 文件列表（可按 folder/source/since 过滤；不含已删）。
pub fn list_files(
    conn: &Connection,
    folder_id: Option<&str>,
    source: Option<&str>,
    since: Option<&str>,
) -> Result<Vec<FileRecord>, FileError> {
    let mut sql = format!("SELECT {SELECT_FILE} FROM files WHERE deleted_at IS NULL");
    let mut args: Vec<String> = Vec::new();
    if let Some(f) = folder_id {
        args.push(f.to_string());
        sql.push_str(&format!(" AND folder_id IS ?{}", args.len()));
    }
    if let Some(s) = source {
        args.push(s.to_string());
        sql.push_str(&format!(" AND source = ?{}", args.len()));
    }
    if let Some(t) = since {
        args.push(t.to_string());
        sql.push_str(&format!(" AND updated_at > ?{}", args.len()));
    }
    sql.push_str(" ORDER BY updated_at");
    let mut stmt = conn.prepare(&sql).map_err(|_| FileError::DbError)?;
    let params: Vec<&dyn rusqlite::ToSql> =
        args.iter().map(|s| s as &dyn rusqlite::ToSql).collect();
    let rows = stmt
        .query_map(params.as_slice(), row_to_file)
        .map_err(|_| FileError::DbError)?;
    rows.collect::<Result<Vec<_>, _>>()
        .map_err(|_| FileError::DbError)
}

/// 重命名/移动（version 乐观锁，不匹配 2004）。
pub fn rename_file(
    conn: &mut Connection,
    id: &str,
    version: i64,
    new_name: &str,
    folder_id: Option<&str>,
    now_epoch: i64,
) -> Result<FileRecord, FileError> {
    let cur = file_by_id(conn, id)?.ok_or(FileError::NotFound)?;
    if cur.deleted_at.is_some() {
        return Err(FileError::AlreadyDeleted);
    }
    if cur.version != version {
        return Err(FileError::VersionConflict);
    }
    if new_name.trim().is_empty() {
        return Err(FileError::MissingParam);
    }
    let now = epoch_to_rfc3339(now_epoch);
    conn.execute(
        "UPDATE files SET name = ?2, folder_id = ?3, version = version + 1, updated_at = ?4 \
         WHERE id = ?1 AND version = ?5 AND deleted_at IS NULL",
        params![id, new_name, folder_id, now, version],
    )
    .map_err(|_| FileError::DbError)?;
    file_by_id(conn, id)?.ok_or(FileError::DbError)
}
