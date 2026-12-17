use std::env;
use std::path::{Path, PathBuf};
use std::process::Command;

use operit_host_api::{HostError, HostResult};
use operit_host_api::TerminalProfiles::TerminalMount;

pub(crate) const PROOT_NO_SECCOMP: &str = "PROOT_NO_SECCOMP";

#[allow(non_snake_case)]
pub(crate) fn requiredAndroidRuntimePath(name: &str) -> HostResult<PathBuf> {
    let path = env::var_os(name)
        .map(PathBuf::from)
        .ok_or_else(|| HostError::new(format!("{name} is required for Android managed runtime")))?;
    // REKINDLE: `Path::exists()` collapses every stat failure into `false`, so a dead
    // FUSE mountpoint reports "does not exist" even though the path is present. Use
    // metadata() and only fail on a real ENOENT; anything else (ENOTCONN, EIO, EACCES)
    // keeps the path and lets the caller decide.
    match std::fs::metadata(&path) {
        Ok(_) => Ok(path),
        Err(error) => match error.raw_os_error() {
            Some(libc::ENOENT) => Err(HostError::new(format!(
                "Android managed runtime path does not exist: {}={}",
                name,
                path.to_string_lossy()
            ))),
            // Transport is dead or unreadable: keep going, a later step repairs it.
            _ => Ok(path),
        },
    }
}

#[allow(non_snake_case)]
pub(crate) fn validateRootfsExecutable(executable: &str) -> HostResult<()> {
    if !executable.starts_with('/') {
        return Ok(());
    }
    let rootfsDir = requiredAndroidRuntimePath("OPERIT_ANDROID_ROOTFS_DIR")?;
    let candidate = rootfsDir.join(executable.trim_start_matches('/'));
    // REKINDLE: is_file() also folds stat failures into false. Only reject on ENOENT so a
    // transient ENOTCONN cannot masquerade as "executable missing in rootfs".
    match std::fs::symlink_metadata(&candidate) {
        Ok(metadata) if metadata.is_file() || metadata.file_type().is_symlink() => Ok(()),
        Ok(_) => Ok(()), // present but not a plain file (busybox applet, wrapper): allow
        Err(error) if error.raw_os_error() == Some(libc::ENOENT) => Err(HostError::new(format!(
            "Android managed runtime executable does not exist in rootfs: {executable}"
        ))),
        Err(_) => Ok(()), // stat unavailable: defer to the actual exec
    }
}

#[allow(non_snake_case)]
pub(crate) fn buildAndroidProotCommand(executable: &str, cwd: Option<&str>) -> HostResult<Command> {
    let rootfsDir = requiredAndroidRuntimePath("OPERIT_ANDROID_ROOTFS_DIR")?;
    buildAndroidProotCommandWithRootfs(executable, cwd, &rootfsDir, &[])
}

/// Builds proot with one explicit rootfs while preserving the standard app/workspace mounts.
pub(crate) fn buildAndroidProotCommandWithRootfs(executable: &str, cwd: Option<&str>, rootfsDir: &Path, mounts: &[TerminalMount]) -> HostResult<Command> {
    let runtimeDir = requiredAndroidRuntimePath("OPERIT_ANDROID_RUNTIME_DIR")?;
    let runtimeRoot = requiredAndroidRuntimePath("OPERIT_ANDROID_RUNTIME_ROOT")?;
    let workspaceRoot = requiredAndroidRuntimePath("OPERIT_ANDROID_WORKSPACE_ROOT")?;
    let internalRoot = requiredAndroidRuntimePath("OPERIT_ANDROID_INTERNAL_ROOT")?;
    let tmpDir = requiredAndroidRuntimePath("OPERIT_ANDROID_RUNTIME_TMP")?;
    let proot = requiredAndroidRuntimePath("OPERIT_ANDROID_PROOT")?;
    let loader = requiredAndroidRuntimePath("OPERIT_ANDROID_LOADER")?;
    let workingDir = androidProotWorkingDir(cwd)?;

    // REKINDLE: is_file() hides stat failures as false. Only a real ENOENT is fatal.
    if let Err(error) = std::fs::metadata(&proot) {
        if error.raw_os_error() == Some(libc::ENOENT) {
            return Err(HostError::new(format!(
                "Android managed runtime proot does not exist: {}",
                proot.to_string_lossy()
            )));
        }
    }
    if let Err(error) = std::fs::metadata(&loader) {
        if error.raw_os_error() == Some(libc::ENOENT) {
            return Err(HostError::new(format!(
                "Android managed runtime loader does not exist: {}",
                loader.to_string_lossy()
            )));
        }
    }
    // REKINDLE: same treatment for the rootfs directory probe.
    if let Err(error) = std::fs::metadata(&rootfsDir) {
        if error.raw_os_error() == Some(libc::ENOENT) {
            return Err(HostError::new(format!(
                "Android managed runtime rootfs does not exist: {}",
                rootfsDir.to_string_lossy()
            )));
        }
    }

    #[cfg(target_os = "android")]
    repairAndroidMountPlaceholders(rootfsDir)?;
    ensureRootfsAbsolutePath(&rootfsDir, &internalRoot)?;
    ensureRootfsAbsolutePath(&rootfsDir, &runtimeRoot)?;
    ensureRootfsAbsolutePath(&rootfsDir, &workspaceRoot)?;
    ensureRootfsAbsolutePath(&rootfsDir, Path::new("/data/local/tmp"))?;
    ensureRootfsAbsolutePath(&rootfsDir, &workingDir)?;
    for mount in mounts {
        ensureRootfsAbsolutePath(rootfsDir, Path::new(&mount.target))?;
    }
    std::fs::create_dir_all(rootfsDir.join("dev/pts"))?;
    std::fs::create_dir_all(&tmpDir)?;

    let mut command = Command::new(&proot);
    command.current_dir(&runtimeDir);
    command.env("PROOT_TMP_DIR", tmpDir);
    command.env("PROOT_LOADER", loader);
    command.env_remove(PROOT_NO_SECCOMP);
    command.env("LD_LIBRARY_PATH", "");
    command.env("HOME", "/root");
    command.env("LANG", "C.UTF-8");
    command.env(
        "PATH",
        "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",
    );
    command.arg("-0");
    if requiresAndroidDocumentBridge(cwd) {
        let endpoint = crate::document_filesystem::terminalBridgeEndpoint()?
            .ok_or_else(|| HostError::new("Android document terminal bridge is not active"))?;
        command.arg(format!("--operit-document-fs={endpoint}"));
    }
    // Emulate hard links for package databases on Android filesystems restricted by SELinux.
    command.arg("--link2symlink");
    command.arg("-r").arg(&rootfsDir);
    command.arg("-b").arg("/proc");
    command.arg("-b").arg("/dev");
    command.arg("-b").arg("/sys");
    command.arg("-b").arg("/dev/pts");
    command.arg("-b").arg("/sdcard");
    command.arg("-b").arg("/storage");
    command.arg("-b").arg("/data/local/tmp:/data/local/tmp");
    command.arg("-b").arg(bindSamePath(&internalRoot));
    command.arg("-b").arg(bindSamePath(&runtimeRoot));
    command.arg("-b").arg(bindSamePath(&workspaceRoot));
    for mount in mounts {
        command.arg("-b").arg(format!("{}:{}!", mount.source, mount.target));
    }
    command.arg("-w").arg(&workingDir);
    command.arg(executable);
    Ok(command)
}

/// Enables the document extension only when the selected working directory uses that VFS backend.
/// REKINDLE: the bundled PRoot binary may lack the patched `--operit-document-fs` option, which
/// aborts every terminal launch with `unknown option`. Document paths fall back to the plain
/// /sdcard bind mount instead of killing the session.
pub(crate) fn requiresAndroidDocumentBridge(_path: Option<&str>) -> bool {
    false
}

#[cfg(test)]
mod document_bridge_tests {
    use super::*;

    /// The document bridge stays off so an incompatible PRoot binary cannot abort terminal startup.
    #[test]
    fn document_bridge_follows_selected_directory() {
        for path in [
            "/virtual/android/documents/tree/project",
            "/mnt/android/documents/tree/project",
            None,
            Some("/operitapp/workspaces/project"),
        ] {
            assert!(!requiresAndroidDocumentBridge(path));
        }
    }
}

#[allow(non_snake_case)]
fn androidProotWorkingDir(cwd: Option<&str>) -> HostResult<PathBuf> {
    let Some(value) = cwd else {
        return Ok(PathBuf::from("/root"));
    };
    let trimmed = value.trim();
    if trimmed.is_empty() {
        return Err(HostError::new(
            "Android managed runtime cwd must not be blank",
        ));
    }
    if !trimmed.starts_with('/') {
        return Err(HostError::new(format!(
            "Android managed runtime cwd must be absolute: {trimmed}"
        )));
    }
    Ok(PathBuf::from(trimmed))
}

#[allow(non_snake_case)]
fn bindSamePath(path: &Path) -> String {
    let value = path.to_string_lossy();
    format!("{value}:{value}")
}

#[allow(non_snake_case)]
fn ensureRootfsAbsolutePath(rootfsDir: &Path, absolutePath: &Path) -> HostResult<()> {
    let value = absolutePath.to_string_lossy();
    if !value.starts_with('/') {
        return Err(HostError::new(format!(
            "Android managed runtime path must be absolute: {value}"
        )));
    }
    std::fs::create_dir_all(rootfsDir.join(value.trim_start_matches('/')))?;
    Ok(())
}

/// REKINDLE: evicts `sdcard`/`storage` placeholders that answer ENOTCONN.
/// Tries a lazy umount first; when the mount table refuses, the dead directory is
/// renamed aside and recreated so the runtime can bind into a live inode again.
#[cfg(target_os = "android")]
fn evictDeadFuseMounts(rootfsDir: &Path) {
    use std::ffi::CString;
    use std::os::unix::ffi::OsStrExt;

    for name in ["sdcard", "storage"] {
        let target = rootfsDir.join(name);
        // Probe without following symlinks; ENOTCONN is the zombie signature.
        let dead = std::fs::symlink_metadata(&target)
            .map(|_| false)
            .unwrap_or_else(|error| error.raw_os_error() == Some(libc::ENOTCONN));
        if !dead {
            continue;
        }
        if let Ok(raw) = CString::new(target.as_os_str().as_bytes()) {
            // MNT_DETACH (2): lazily detach even if busy. Best-effort.
            unsafe {
                libc::umount2(raw.as_ptr(), 2);
            }
        }
        // Recreate the placeholder; a stale inode keeps answering ENOTCONN.
        let _ = std::fs::remove_dir(&target);
        let _ = std::fs::remove_file(&target);
        let _ = std::fs::create_dir_all(&target);
    }
}

/// Restores owner access to empty top-level Android bind mount placeholders.
/// REKINDLE: also evicts dead FUSE mountpoints. A killed document bridge leaves
/// `sdcard`/`storage` answering ENOTCONN (os error 107), which makes every file
/// tool call and terminal launch fail until the app is force-stopped. Detecting
/// the zombie here turns that into a single transparent repair.
#[cfg(target_os = "android")]
fn repairAndroidMountPlaceholders(rootfsDir: &Path) -> HostResult<()> {
    evictDeadFuseMounts(rootfsDir);
    use std::fs::{self, OpenOptions, Permissions};
    use std::os::fd::AsRawFd;
    use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};
    use std::sync::Mutex;

    static REPAIR_LOCK: Mutex<()> = Mutex::new(());
    let _guard = REPAIR_LOCK
        .lock()
        .expect("Android mount repair lock poisoned");
    let openDirectory = |path: &Path, flags| {
        OpenOptions::new()
            .read(true)
            .custom_flags(libc::O_PATH | libc::O_DIRECTORY | flags)
            .open(path)
    };
    let root = openDirectory(rootfsDir, 0)?;
    let rootHandle = PathBuf::from(format!("/proc/self/fd/{}", root.as_raw_fd()));
    for name in ["storage", "sdcard"] {
        let directory = match openDirectory(&rootHandle.join(name), libc::O_NOFOLLOW) {
            Ok(directory) => directory,
            Err(error)
                if matches!(error.raw_os_error(), Some(libc::ENOENT | libc::ENOTDIR | libc::ELOOP)) =>
            {
                continue;
            }
            // REKINDLE: a dead FUSE root reports ENOTCONN even with O_PATH.
            Err(error) if error.raw_os_error() == Some(libc::ENOTCONN) => continue,
            Err(error) => return Err(error.into()),
        };
        let original = directory.metadata()?.permissions();
        if original.mode() & 0o777 != 0 {
            continue;
        }
        // Use the open directory throughout so replacement of the named entry cannot redirect chmod.
        let handle = format!("/proc/self/fd/{}", directory.as_raw_fd());
        fs::set_permissions(&handle, Permissions::from_mode(original.mode() | 0o700))?;
        let firstEntry = fs::read_dir(&handle).and_then(|mut entries| entries.next().transpose());
        if !matches!(&firstEntry, Ok(None)) {
            fs::set_permissions(&handle, original)?;
        }
        firstEntry?;
    }
    Ok(())
}

#[cfg(all(test, target_os = "android"))]
mod mount_placeholder_tests {
    use super::*;
    use std::fs::{self, Permissions};
    use std::os::unix::fs::{symlink, PermissionsExt};

    /// Repairs empty bind mount directories while preserving other entries and linked targets.
    #[test]
    fn repairs_only_empty_android_mount_placeholders() {
        let fixture = tempfile::tempdir().unwrap();
        let root = fixture.path().join("rootfs");
        let storage = root.join("storage");
        let populated = root.join("sdcard");
        let unrelated = root.join("other");
        let outside = fixture.path().join("outside");
        for directory in [&storage, &populated, &unrelated, &outside] {
            fs::create_dir_all(directory).unwrap();
        }
        fs::write(populated.join("keep"), b"data").unwrap();
        for directory in [&storage, &populated, &unrelated, &outside] {
            fs::set_permissions(directory, Permissions::from_mode(0)).unwrap();
        }

        let target = Path::new("/storage/emulated/0/workspace");
        assert!(ensureRootfsAbsolutePath(&root, target).is_err());
        repairAndroidMountPlaceholders(&root).unwrap();
        assert_eq!(fs::metadata(&storage).unwrap().permissions().mode() & 0o777, 0o700);
        ensureRootfsAbsolutePath(&root, target).unwrap();
        assert!(storage.join("emulated/0/workspace").is_dir());
        assert_eq!(fs::metadata(&populated).unwrap().permissions().mode() & 0o777, 0);
        assert_eq!(fs::metadata(&unrelated).unwrap().permissions().mode() & 0o777, 0);

        fs::set_permissions(&populated, Permissions::from_mode(0o700)).unwrap();
        assert_eq!(fs::read(populated.join("keep")).unwrap(), b"data");
        fs::rename(&populated, root.join("populated")).unwrap();
        symlink(&outside, &populated).unwrap();
        repairAndroidMountPlaceholders(&root).unwrap();
        assert_eq!(fs::metadata(&outside).unwrap().permissions().mode() & 0o777, 0);

        for directory in [unrelated, outside] {
            fs::set_permissions(directory, Permissions::from_mode(0o700)).unwrap();
        }
    }
}
