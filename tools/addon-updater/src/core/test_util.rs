//! Helpers shared by the unit tests: unique temporary folders and small zips.

use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicUsize, Ordering};

static COUNTER: AtomicUsize = AtomicUsize::new(0);

/// A fresh empty folder under the system temp dir, removed on drop.
pub struct TempDir(PathBuf);

impl TempDir {
    pub fn new() -> Self {
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        let n = COUNTER.fetch_add(1, Ordering::Relaxed);
        let dir = std::env::temp_dir().join(format!(
            "addon-updater-tests-{}-{nanos}-{n}",
            std::process::id()
        ));
        fs::create_dir_all(&dir).expect("create temp dir");
        TempDir(dir)
    }

    pub fn path(&self) -> &Path {
        &self.0
    }
}

impl Drop for TempDir {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

/// Writes a zip with the given entries (`None` content: directory entry, kept
/// verbatim like C#'s `CreateEntry`) and returns its path inside `dir`.
pub fn make_zip(dir: &Path, entries: &[(&str, Option<&str>)]) -> PathBuf {
    let path = dir.join(format!("a{}.zip", COUNTER.fetch_add(1, Ordering::Relaxed)));
    let file = fs::File::create(&path).expect("create zip");
    let mut zip = zip::ZipWriter::new(file);
    let options = zip::write::SimpleFileOptions::default()
        .compression_method(zip::CompressionMethod::Deflated);
    for (name, content) in entries {
        match content {
            None => zip.add_directory(*name, options).expect("zip dir"),
            Some(text) => {
                zip.start_file(*name, options).expect("zip file");
                zip.write_all(text.as_bytes()).expect("zip write");
            }
        }
    }
    zip.finish().expect("zip finish");
    path
}
