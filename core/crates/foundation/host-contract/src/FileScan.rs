//! Shared isolation of inaccessible sources during non-destructive file enumeration.

use crate::{HostError, HostErrorKind, HostResult};

/// Classifies source access failures that file scans isolate from their readable siblings.
pub fn isSkippable(error: &HostError) -> bool {
    matches!(
        error.kind,
        // REKINDLE: also isolate dead transports (zombie FUSE mountpoints). Without this a
        // single ENOTCONN sibling emptied entire directory listings and searches.
        HostErrorKind::PermissionDenied | HostErrorKind::NotFound | HostErrorKind::Unavailable
    )
}

/// Preserves typed access failures for callers that track skipped paths or prior inventory.
pub fn read<T>(
    result: HostResult<T>,
    mut skipped: impl FnMut(&HostError),
) -> HostResult<Option<T>> {
    match result {
        Ok(value) => Ok(Some(value)),
        Err(error) if isSkippable(&error) => {
            skipped(&error);
            Ok(None)
        }
        Err(error) => Err(error),
    }
}

/// Isolates a stateless source read and adds its path to fatal diagnostics.
pub fn readPath<T>(path: &str, result: HostResult<T>) -> HostResult<Option<T>> {
    read(result, |_| {}).map_err(|error| HostError {
        kind: error.kind,
        message: format!("Scan path {path}: {error}"),
    })
}
