// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
#![forbid(unsafe_code)]
//! Safe file-transfer rules (docs/v2/09, docs/v2/12 T-12 to T-14).
//!
//! Pure logic: no file system, no network, no cryptography. The platform layer
//! reads and writes files and supplies the final hash. Anything suspicious is
//! rejected, never "fixed up silently".

use std::collections::BTreeSet;

pub const MAX_NAME_BYTES: usize = 255;
pub const MAX_PATH_BYTES: usize = 1024;
pub const MAX_DEPTH: usize = 16;
pub const DEFAULT_SPACE_RESERVE: u64 = 64 * 1024 * 1024;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TransferError {
    Empty,
    DotName,
    Separator,
    BadChar,
    TooLong,
    TrailingDotOrSpace,
    Reserved,
    Absolute,
    PathTooLong,
    TooDeep,
    TooManyFiles,
    TotalTooLarge,
    FileTooLarge(usize),
    DuplicatePath(usize),
    PrefixConflict(usize),
    BadChunkSize,
    OutOfRange,
    BadLength,
    StrayBits,
    NotComplete,
    HashMismatch,
    RatioTooHigh,
    NoSpace,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FileRisk {
    Normal,
    Archive,
    Executable,
}

fn is_bidi_control(c: char) -> bool {
    matches!(
        c,
        '\u{200E}' | '\u{200F}' | '\u{202A}'..='\u{202E}' | '\u{2066}'..='\u{2069}'
    )
}

fn is_bad_char(c: char) -> bool {
    c.is_control() || is_bidi_control(c) || "<>:\"|?*/\\".contains(c)
}

fn is_reserved_stem(stem: &str) -> bool {
    let u = stem.to_ascii_uppercase();
    if u == "CON" || u == "PRN" || u == "AUX" || u == "NUL" {
        return true;
    }
    if u.len() == 4 && (u.starts_with("COM") || u.starts_with("LPT")) {
        let last = u.as_bytes()[3];
        return last >= b'1' && last <= b'9';
    }
    false
}

/// Check one file or folder name. Returns the same name if it is safe.
pub fn sanitize_name(name: &str) -> Result<String, TransferError> {
    if name.is_empty() {
        return Err(TransferError::Empty);
    }
    if name == "." || name == ".." {
        return Err(TransferError::DotName);
    }
    if name.contains('/') || name.contains('\\') {
        return Err(TransferError::Separator);
    }
    if name.chars().any(is_bad_char) {
        return Err(TransferError::BadChar);
    }
    if name.len() > MAX_NAME_BYTES {
        return Err(TransferError::TooLong);
    }
    if name.ends_with('.') || name.ends_with(' ') {
        return Err(TransferError::TrailingDotOrSpace);
    }
    let stem = name.split('.').next().unwrap_or("").trim_end_matches(' ');
    if is_reserved_stem(stem) {
        return Err(TransferError::Reserved);
    }
    Ok(name.to_string())
}

/// Check a relative path written with `/`. Absolute paths and `..` are refused.
pub fn sanitize_path(path: &str) -> Result<Vec<String>, TransferError> {
    if path.starts_with('/') || path.starts_with('\\') {
        return Err(TransferError::Absolute);
    }
    if path.len() > MAX_PATH_BYTES {
        return Err(TransferError::PathTooLong);
    }
    let parts: Vec<&str> = path.split('/').collect();
    if parts.len() > MAX_DEPTH {
        return Err(TransferError::TooDeep);
    }
    let mut out: Vec<String> = Vec::new();
    for p in parts {
        out.push(sanitize_name(p)?);
    }
    Ok(out)
}

const EXEC_EXT: &[&str] = &[
    "exe", "msi", "bat", "cmd", "com", "scr", "ps1", "vbs", "vbe", "js", "jse", "jar", "apk", "sh", "app",
    "dmg", "pkg", "deb", "rpm", "appimage", "lnk", "reg", "hta", "dll", "msix", "cpl", "wsf",
];
const ARCHIVE_EXT: &[&str] = &["zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz", "iso"];

/// Executables need a second tap; archives are never extracted automatically.
/// "invoice.pdf.exe" is judged by its LAST extension.
pub fn file_risk(name: &str) -> FileRisk {
    let ext = match name.rfind('.') {
        Some(pos) => name[pos + 1..].to_ascii_lowercase(),
        None => return FileRisk::Normal,
    };
    if EXEC_EXT.contains(&ext.as_str()) {
        FileRisk::Executable
    } else if ARCHIVE_EXT.contains(&ext.as_str()) {
        FileRisk::Archive
    } else {
        FileRisk::Normal
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ManifestEntry {
    pub path: Vec<String>,
    pub size: u64,
}

/// Limits come from the plan (for example 2 GB per file on Free).
pub fn validate_manifest(
    entries: &[ManifestEntry],
    max_files: usize,
    max_total_bytes: u64,
    max_file_bytes: u64,
) -> Result<(), TransferError> {
    if entries.len() > max_files {
        return Err(TransferError::TooManyFiles);
    }
    let mut total: u64 = 0;
    let mut keys: BTreeSet<String> = BTreeSet::new();
    for (idx, e) in entries.iter().enumerate() {
        if e.size > max_file_bytes {
            return Err(TransferError::FileTooLarge(idx));
        }
        total = total.saturating_add(e.size);
        if total > max_total_bytes {
            return Err(TransferError::TotalTooLarge);
        }
        // case-insensitive so "A.txt" and "a.TXT" cannot overwrite each other
        let key = e.path.join("/").to_lowercase();
        if !keys.insert(key) {
            return Err(TransferError::DuplicatePath(idx));
        }
    }
    for (idx, e) in entries.iter().enumerate() {
        for n in 1..e.path.len() {
            let prefix = e.path[..n].join("/").to_lowercase();
            if keys.contains(&prefix) {
                return Err(TransferError::PrefixConflict(idx));
            }
        }
    }
    Ok(())
}

pub fn chunk_count(size: u64, chunk_size: u64) -> Result<u64, TransferError> {
    if chunk_size == 0 {
        return Err(TransferError::BadChunkSize);
    }
    let whole = size / chunk_size;
    Ok(if size % chunk_size > 0 { whole + 1 } else { whole })
}

/// Which chunks have arrived. Used for exact resume after a crash or network change.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ChunkMap {
    total: usize,
    bits: Vec<bool>,
}

impl ChunkMap {
    pub fn new(total: usize) -> Self {
        ChunkMap { total, bits: vec![false; total] }
    }

    /// Returns true if the chunk is newly recorded.
    pub fn mark(&mut self, index: usize) -> Result<bool, TransferError> {
        if index >= self.total {
            return Err(TransferError::OutOfRange);
        }
        let newly = !self.bits[index];
        self.bits[index] = true;
        Ok(newly)
    }

    pub fn missing(&self) -> Vec<usize> {
        let mut v: Vec<usize> = Vec::new();
        for (i, b) in self.bits.iter().enumerate() {
            if !*b {
                v.push(i);
            }
        }
        v
    }

    pub fn is_complete(&self) -> bool {
        self.bits.iter().all(|b| *b)
    }

    /// Bits packed least-significant first.
    pub fn to_bytes(&self) -> Vec<u8> {
        let mut out = vec![0u8; (self.total + 7) / 8];
        for (i, b) in self.bits.iter().enumerate() {
            if *b {
                out[i / 8] |= 1u8 << ((i % 8) as u32);
            }
        }
        out
    }

    pub fn from_bytes(total: usize, data: &[u8]) -> Result<ChunkMap, TransferError> {
        if data.len() != (total + 7) / 8 {
            return Err(TransferError::BadLength);
        }
        let mut m = ChunkMap::new(total);
        for i in 0..data.len() * 8 {
            let bit = (data[i / 8] >> ((i % 8) as u32)) & 1;
            if i >= total {
                if bit != 0 {
                    return Err(TransferError::StrayBits);
                }
            } else if bit != 0 {
                m.bits[i] = true;
            }
        }
        Ok(m)
    }
}

/// Files are written under this name and renamed only when verified.
pub fn partial_name(name: &str) -> String {
    format!("{}.rldpart", name)
}

/// A file is "complete" only when every chunk is present AND the final hash matches.
pub fn finish(map: &ChunkMap, expected_hash: &[u8; 32], actual_hash: &[u8; 32]) -> Result<(), TransferError> {
    if !map.is_complete() {
        return Err(TransferError::NotComplete);
    }
    if expected_hash != actual_hash {
        return Err(TransferError::HashMismatch);
    }
    Ok(())
}

/// Decompression-bomb guard.
pub fn check_ratio(compressed: u64, uncompressed: u64, max_ratio: u64) -> Result<(), TransferError> {
    if compressed == 0 {
        if uncompressed != 0 {
            return Err(TransferError::RatioTooHigh);
        }
        return Ok(());
    }
    if uncompressed > compressed.saturating_mul(max_ratio) {
        return Err(TransferError::RatioTooHigh);
    }
    Ok(())
}

pub fn check_space(free_bytes: u64, needed_bytes: u64, reserve_bytes: u64) -> Result<(), TransferError> {
    if needed_bytes.saturating_add(reserve_bytes) > free_bytes {
        return Err(TransferError::NoSpace);
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn entry(path: &[&str], size: u64) -> ManifestEntry {
        ManifestEntry { path: path.iter().map(|s| s.to_string()).collect(), size }
    }

    #[test]
    fn good_names_pass() {
        let long_ok = "x".repeat(255);
        let names = [
            "report.pdf",
            "photo (1).jpg",
            "\u{0AA6}\u{0AB8}\u{0ACD}\u{0AA4}\u{0ABE}\u{0AB5}\u{0AC7}\u{0A9C}.txt",
            "a.b.c",
            ".hidden",
            "CONSOLE.txt",
            long_ok.as_str(),
        ];
        for n in names {
            assert_eq!(sanitize_name(n), Ok(n.to_string()));
        }
    }

    #[test]
    fn bad_names_are_rejected() {
        let long = "x".repeat(256);
        let gujarati_long = "\u{0AA6}".repeat(86); // 3 bytes each, 258 bytes
        let cases: Vec<(&str, TransferError)> = vec![
            ("", TransferError::Empty),
            (".", TransferError::DotName),
            ("..", TransferError::DotName),
            ("a/b", TransferError::Separator),
            ("a\\b", TransferError::Separator),
            ("a\u{0}b", TransferError::BadChar),
            ("a\nb", TransferError::BadChar),
            ("a\u{7f}b", TransferError::BadChar),
            ("evil\u{202E}gpj.exe", TransferError::BadChar),
            ("a:b", TransferError::BadChar),
            ("file.txt:stream", TransferError::BadChar),
            ("a|b", TransferError::BadChar),
            ("a?b", TransferError::BadChar),
            ("name.", TransferError::TrailingDotOrSpace),
            ("name ", TransferError::TrailingDotOrSpace),
            ("CON", TransferError::Reserved),
            ("con.txt", TransferError::Reserved),
            ("Nul.tar.gz", TransferError::Reserved),
            ("COM1", TransferError::Reserved),
            ("LPT9.log", TransferError::Reserved),
            ("CON .txt", TransferError::Reserved),
            (long.as_str(), TransferError::TooLong),
            (gujarati_long.as_str(), TransferError::TooLong),
        ];
        for (name, expected) in cases {
            assert_eq!(sanitize_name(name), Err(expected), "name {:?}", name);
        }
    }

    #[test]
    fn risk_levels() {
        assert_eq!(file_risk("setup.EXE"), FileRisk::Executable);
        assert_eq!(file_risk("invoice.pdf.exe"), FileRisk::Executable);
        assert_eq!(file_risk("notes.txt"), FileRisk::Normal);
        assert_eq!(file_risk("noext"), FileRisk::Normal);
        assert_eq!(file_risk("pack.zip"), FileRisk::Archive);
        assert_eq!(file_risk("run.sh"), FileRisk::Executable);
        assert_eq!(file_risk("app.apk"), FileRisk::Executable);
    }

    #[test]
    fn paths() {
        assert_eq!(sanitize_path("a/b/c.txt"), Ok(vec!["a".to_string(), "b".to_string(), "c.txt".to_string()]));
        let cases = [
            ("/etc/passwd", TransferError::Absolute),
            ("\\x", TransferError::Absolute),
            ("../x", TransferError::DotName),
            ("a/../b", TransferError::DotName),
            ("a//b", TransferError::Empty),
            ("C:/x", TransferError::BadChar),
            ("a/./b", TransferError::DotName),
            ("a/b/", TransferError::Empty),
        ];
        for (p, e) in cases {
            assert_eq!(sanitize_path(p), Err(e), "path {:?}", p);
        }
        assert_eq!(sanitize_path(&vec!["d"; 17].join("/")), Err(TransferError::TooDeep));
        assert!(sanitize_path(&vec!["d"; 16].join("/")).is_ok());
        let too_long = vec!["x".repeat(200); 6].join("/");
        assert_eq!(sanitize_path(&too_long), Err(TransferError::PathTooLong));
    }

    #[test]
    fn manifest_limits_and_conflicts() {
        let ok = vec![entry(&["a", "x.txt"], 10), entry(&["a", "y.txt"], 20), entry(&["b.txt"], 5)];
        assert_eq!(validate_manifest(&ok, 10, 1000, 100), Ok(()));
        assert_eq!(validate_manifest(&ok, 2, 1000, 100), Err(TransferError::TooManyFiles));
        assert_eq!(validate_manifest(&ok, 10, 30, 100), Err(TransferError::TotalTooLarge));
        assert_eq!(validate_manifest(&ok, 10, 1000, 15), Err(TransferError::FileTooLarge(1)));
        let dup = vec![entry(&["A.txt"], 1), entry(&["a.TXT"], 1)];
        assert_eq!(validate_manifest(&dup, 10, 100, 100), Err(TransferError::DuplicatePath(1)));
        let clash = vec![entry(&["a"], 1), entry(&["a", "b.txt"], 1)];
        assert_eq!(validate_manifest(&clash, 10, 100, 100), Err(TransferError::PrefixConflict(1)));
        assert_eq!(validate_manifest(&[], 10, 100, 100), Ok(()));
    }

    #[test]
    fn chunk_math() {
        assert_eq!(chunk_count(0, 1024), Ok(0));
        assert_eq!(chunk_count(1, 1024), Ok(1));
        assert_eq!(chunk_count(1024, 1024), Ok(1));
        assert_eq!(chunk_count(1025, 1024), Ok(2));
        assert_eq!(chunk_count(5, 0), Err(TransferError::BadChunkSize));
        assert_eq!(chunk_count(u64::MAX, 1), Ok(u64::MAX));
    }

    #[test]
    fn map_resume_and_serialisation() {
        let mut m = ChunkMap::new(10);
        assert_eq!(m.mark(0), Ok(true));
        assert_eq!(m.mark(0), Ok(false));
        for i in [1usize, 2, 3, 5, 9] {
            m.mark(i).unwrap();
        }
        assert_eq!(m.missing(), vec![4, 6, 7, 8]);
        assert_eq!(m.mark(10), Err(TransferError::OutOfRange));
        let data = m.to_bytes();
        assert_eq!(data.len(), 2);
        assert_eq!(ChunkMap::from_bytes(10, &data).unwrap().missing(), vec![4, 6, 7, 8]);
        assert_eq!(ChunkMap::from_bytes(10, &[0u8]), Err(TransferError::BadLength));
        assert_eq!(ChunkMap::from_bytes(10, &[0u8, 0xffu8]), Err(TransferError::StrayBits));
        assert!(ChunkMap::new(0).is_complete());
    }

    #[test]
    fn complete_only_with_all_chunks_and_matching_hash() {
        let mut m = ChunkMap::new(3);
        m.mark(0).unwrap();
        m.mark(1).unwrap();
        let h = [7u8; 32];
        let other = [8u8; 32];
        assert_eq!(finish(&m, &h, &h), Err(TransferError::NotComplete));
        m.mark(2).unwrap();
        assert_eq!(finish(&m, &h, &other), Err(TransferError::HashMismatch));
        assert_eq!(finish(&m, &h, &h), Ok(()));
        assert_eq!(partial_name("a.zip"), "a.zip.rldpart");
    }

    #[test]
    fn ratio_and_space() {
        assert_eq!(check_ratio(100, 1000, 10), Ok(()));
        assert_eq!(check_ratio(100, 1001, 10), Err(TransferError::RatioTooHigh));
        assert_eq!(check_ratio(0, 5, 10), Err(TransferError::RatioTooHigh));
        assert_eq!(check_ratio(0, 0, 10), Ok(()));
        let mb: u64 = 1024 * 1024;
        assert_eq!(check_space(200 * mb, 100 * mb, DEFAULT_SPACE_RESERVE), Ok(()));
        assert_eq!(check_space(150 * mb, 100 * mb, DEFAULT_SPACE_RESERVE), Err(TransferError::NoSpace));
    }
}
