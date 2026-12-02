//! The ngrok auth token in the credential store (OP-NGROK-003..005).
//!
//! The token is kept under [`NGROK_TOKEN_KEY`]. Only the tunnel reads it, when
//! it starts. Results and errors from this module never carry the value.

use crate::error::{CoreError, CoreErrorCode};
use crate::secret_store::{
    validate_credential, SecretStore, SecretStoreError, TokenStatus, NGROK_TOKEN_KEY,
};

/// Whether a token is saved, and whether the store can tell.
pub fn status(secrets: &dyn SecretStore) -> Result<TokenStatus, CoreError> {
    secrets.status(NGROK_TOKEN_KEY).map_err(store_error)
}

/// Saves `token` after trimming it. The value must be non-blank, at most
/// 4096 characters, and free of control characters. The store reads it back
/// before reporting success, so a failed write keeps the previous token.
pub fn set(secrets: &dyn SecretStore, token: &str) -> Result<(), CoreError> {
    let normalized = token.trim();
    validate_credential(normalized).map_err(store_error)?;
    secrets
        .set(NGROK_TOKEN_KEY, normalized)
        .map_err(store_error)
}

/// Deletes the saved token. Deleting a missing token succeeds.
pub fn clear(secrets: &dyn SecretStore) -> Result<(), CoreError> {
    secrets.delete(NGROK_TOKEN_KEY).map_err(store_error)
}

/// The trimmed token a tunnel starts with. A missing or blank token is
/// [`CoreErrorCode::NgrokTokenMissing`]; an unreadable one is never treated as missing.
pub(crate) fn for_start(secrets: &dyn SecretStore) -> Result<String, CoreError> {
    let stored = secrets
        .get(NGROK_TOKEN_KEY)
        .map_err(store_error)?
        .unwrap_or_default();
    let trimmed = stored.trim();
    if trimmed.is_empty() {
        return Err(CoreError::new(
            CoreErrorCode::NgrokTokenMissing,
            "Add an ngrok auth token before starting the tunnel.",
        ));
    }
    Ok(trimmed.to_string())
}

fn store_error(error: SecretStoreError) -> CoreError {
    match error {
        SecretStoreError::AccessDenied => CoreError::new(
            CoreErrorCode::NgrokTokenAccessDenied,
            "The system credential store refused access to the ngrok token. Unlock it or allow MC-Vector, then try again.",
        ),
        SecretStoreError::InvalidValue => CoreError::new(
            CoreErrorCode::NgrokTokenInvalid,
            "The ngrok auth token is invalid. Paste the whole token without spaces or line breaks.",
        ),
        SecretStoreError::BackendUnavailable
        | SecretStoreError::VerificationFailed
        | SecretStoreError::LockPoisoned => CoreError::new(
            CoreErrorCode::NgrokTokenStoreFailed,
            "The ngrok token could not be saved or read. Try again.",
        ),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::secret_store::testing::MemorySecretStore;

    #[test]
    fn status_distinguishes_missing_present_and_access_denied() {
        assert_eq!(
            status(&MemorySecretStore::with_value(None)).unwrap(),
            TokenStatus::Missing
        );
        assert_eq!(
            status(&MemorySecretStore::with_value(Some("test-only-secret"))).unwrap(),
            TokenStatus::Present
        );
        assert_eq!(
            status(&MemorySecretStore::denied()).unwrap(),
            TokenStatus::AccessDenied
        );
    }

    #[test]
    fn set_trims_the_token_and_for_start_returns_it() {
        let store = MemorySecretStore::with_value(None);
        set(&store, "  test-only-secret\n").unwrap();
        assert_eq!(for_start(&store).unwrap(), "test-only-secret");
    }

    #[test]
    fn invalid_tokens_are_rejected_and_keep_the_previous_value() {
        let store = MemorySecretStore::with_value(Some("kept-secret"));
        for bad in ["", "   ", "line\nbreak", "tab\tinside", &"a".repeat(4097)] {
            let error = set(&store, bad).unwrap_err();
            assert_eq!(error.code, CoreErrorCode::NgrokTokenInvalid);
            assert!(!error.message.contains("kept-secret"));
        }
        assert_eq!(for_start(&store).unwrap(), "kept-secret");
    }

    #[test]
    fn a_refused_store_is_access_denied_on_every_path() {
        let denied = MemorySecretStore::denied();
        let set_error = set(&denied, "test-only-secret").unwrap_err();
        assert_eq!(set_error.code, CoreErrorCode::NgrokTokenAccessDenied);
        assert!(set_error.retryable);
        assert_eq!(
            for_start(&denied).unwrap_err().code,
            CoreErrorCode::NgrokTokenAccessDenied,
            "a locked store must not read as a missing token"
        );
        assert_eq!(
            clear(&denied).unwrap_err().code,
            CoreErrorCode::NgrokTokenAccessDenied
        );
    }

    #[test]
    fn a_missing_or_blank_token_cannot_start_a_tunnel() {
        let missing = MemorySecretStore::with_value(None);
        assert_eq!(
            for_start(&missing).unwrap_err().code,
            CoreErrorCode::NgrokTokenMissing
        );
        let blank = MemorySecretStore::with_value(Some("   "));
        assert_eq!(
            for_start(&blank).unwrap_err().code,
            CoreErrorCode::NgrokTokenMissing
        );
    }

    #[test]
    fn clear_removes_the_token_and_is_idempotent() {
        let store = MemorySecretStore::with_value(Some("test-only-secret"));
        clear(&store).unwrap();
        assert_eq!(status(&store).unwrap(), TokenStatus::Missing);
        clear(&store).unwrap();
    }
}
