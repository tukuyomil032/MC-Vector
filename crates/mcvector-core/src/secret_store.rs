//! Credential storage for secrets the user types in, such as the ngrok auth token (ADR-004).
//!
//! Values live in the operating-system credential store: the macOS Keychain,
//! Windows Credential Manager or the Linux Secret Service. The service name is
//! derived from the app identifier, so release, debug and test builds never
//! share an item. Values never appear in errors, logs, events or config files.
//!
//! Debug builds started with `MC_VECTOR_E2E=1` use a process-local memory
//! backend instead, so deterministic end-to-end runs never read or change a
//! developer's credential store.

use keyring::{Entry, Error as KeyringError};
#[cfg(debug_assertions)]
use std::collections::HashMap;
#[cfg(debug_assertions)]
use std::sync::{Mutex, OnceLock};

const LEGACY_SERVICE_NAME: &str = "com.mcvector.desktop";
const SERVICE_NAME_PREFIX: &str = "com.mcvector.desktop.";
/// Bundle identifier of the release app. Its service name is the legacy one,
/// so an item written by the Tauri edition stays readable by the Native edition.
pub const PRODUCTION_APP_IDENTIFIER: &str = "com.tukuyomi032.mcvector";
/// Account name of the ngrok auth token item.
pub const NGROK_TOKEN_KEY: &str = "ngrok-auth-token";
/// Longest accepted credential, in characters.
pub const MAX_CREDENTIAL_CHARS: usize = 4096;

#[cfg(debug_assertions)]
static E2E_SECRETS: OnceLock<Mutex<HashMap<String, String>>> = OnceLock::new();

/// Whether a stored secret can be used right now. Neither variant carries the value.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TokenStatus {
    /// No item exists.
    Missing,
    /// An item exists and can be read.
    Present,
    /// The store refused access (a denied prompt or a locked keychain). The item may still exist.
    AccessDenied,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SecretStoreError {
    /// The store refused access: a denied prompt, or a locked keychain.
    AccessDenied,
    /// The store is missing or failed for another reason.
    BackendUnavailable,
    /// The value is blank, longer than [`MAX_CREDENTIAL_CHARS`], or has control characters.
    InvalidValue,
    /// The value that was written could not be read back unchanged.
    VerificationFailed,
    /// The debug memory backend's lock was poisoned.
    LockPoisoned,
}

impl std::fmt::Display for SecretStoreError {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        let message = match self {
            Self::AccessDenied => "Operating-system credential store access denied",
            Self::BackendUnavailable => "Operating-system credential store unavailable",
            Self::InvalidValue => "Credential value is invalid",
            Self::VerificationFailed => "Credential store verification failed",
            Self::LockPoisoned => "E2E credential backend lock was poisoned",
        };
        formatter.write_str(message)
    }
}

impl std::error::Error for SecretStoreError {}

impl SecretStoreError {
    fn from_keyring(error: KeyringError) -> Self {
        match error {
            KeyringError::NoStorageAccess(_) => Self::AccessDenied,
            KeyringError::PlatformFailure(inner) if platform_access_denied(inner.as_ref()) => {
                Self::AccessDenied
            }
            _ => Self::BackendUnavailable,
        }
    }
}

/// macOS reports a locked keychain or a refused prompt as a generic platform
/// failure. These Security framework codes mean "the item exists but this
/// process may not use it", which must not look like a missing token.
#[cfg(target_os = "macos")]
fn platform_access_denied(error: &(dyn std::error::Error + Send + Sync + 'static)) -> bool {
    const ERR_SEC_USER_CANCELED: i32 = -128;
    const ERR_SEC_AUTH_FAILED: i32 = -25293;
    const ERR_SEC_INTERACTION_NOT_ALLOWED: i32 = -25308;
    error
        .downcast_ref::<security_framework::base::Error>()
        .is_some_and(|error| {
            matches!(
                error.code(),
                ERR_SEC_USER_CANCELED | ERR_SEC_AUTH_FAILED | ERR_SEC_INTERACTION_NOT_ALLOWED
            )
        })
}

#[cfg(not(target_os = "macos"))]
fn platform_access_denied(_error: &(dyn std::error::Error + Send + Sync + 'static)) -> bool {
    false
}

/// A credential store keyed by account name. Implementations must not log or
/// format values.
pub trait SecretStore: Send + Sync {
    fn get(&self, key: &str) -> Result<Option<String>, SecretStoreError>;
    fn set(&self, key: &str, value: &str) -> Result<(), SecretStoreError>;
    fn delete(&self, key: &str) -> Result<(), SecretStoreError>;

    /// Reports whether `key` is missing, present or refused, without returning the value.
    fn status(&self, key: &str) -> Result<TokenStatus, SecretStoreError> {
        match self.get(key) {
            Ok(Some(_)) => Ok(TokenStatus::Present),
            Ok(None) => Ok(TokenStatus::Missing),
            Err(SecretStoreError::AccessDenied) => Ok(TokenStatus::AccessDenied),
            Err(error) => Err(error),
        }
    }
}

/// Checks a credential before it is written: not blank, at most
/// [`MAX_CREDENTIAL_CHARS`] characters, and free of control characters.
pub fn validate_credential(value: &str) -> Result<(), SecretStoreError> {
    if value.trim().is_empty()
        || value.chars().count() > MAX_CREDENTIAL_CHARS
        || value.chars().any(char::is_control)
    {
        return Err(SecretStoreError::InvalidValue);
    }
    Ok(())
}

#[derive(Debug, Clone)]
enum Backend {
    Keyring,
    #[cfg(debug_assertions)]
    Memory,
}

impl Backend {
    fn select() -> Self {
        // CI real-Tauri tests use a process-local, identifier-scoped backend so
        // deterministic tests do not read or mutate a developer's credential
        // store. Packaged OS QA still exercises Keychain/Credential Manager.
        #[cfg(debug_assertions)]
        if std::env::var("MC_VECTOR_E2E").ok().as_deref() == Some("1") {
            return Self::Memory;
        }
        Self::Keyring
    }
}

/// The operating-system credential store for one app identifier.
#[derive(Debug, Clone)]
pub struct OsSecretStore {
    service_name: String,
    backend: Backend,
}

impl OsSecretStore {
    /// Opens the store for `app_identifier` (the Tauri or native bundle identifier).
    pub fn new(app_identifier: &str) -> Self {
        Self {
            service_name: service_name_for_identifier(app_identifier),
            backend: Backend::select(),
        }
    }

    /// A store that keeps values in this process only. Tests use it so they never
    /// touch the developer's credential store.
    #[cfg(all(test, debug_assertions))]
    fn in_memory(app_identifier: &str) -> Self {
        Self {
            service_name: service_name_for_identifier(app_identifier),
            backend: Backend::Memory,
        }
    }

    fn entry(&self, key: &str) -> Result<Entry, SecretStoreError> {
        Entry::new(&self.service_name, key).map_err(SecretStoreError::from_keyring)
    }

    #[cfg(debug_assertions)]
    fn memory_key(&self, key: &str) -> String {
        format!("{}\0{key}", self.service_name)
    }

    /// Reads the value back after a write; a store that does not keep it is a failure.
    fn verify(&self, key: &str, value: &str) -> Result<(), SecretStoreError> {
        match self.get(key)? {
            Some(stored) if stored == value => Ok(()),
            _ => Err(SecretStoreError::VerificationFailed),
        }
    }
}

#[cfg(debug_assertions)]
fn e2e_secrets() -> &'static Mutex<HashMap<String, String>> {
    E2E_SECRETS.get_or_init(|| Mutex::new(HashMap::new()))
}

impl SecretStore for OsSecretStore {
    fn get(&self, key: &str) -> Result<Option<String>, SecretStoreError> {
        match &self.backend {
            #[cfg(debug_assertions)]
            Backend::Memory => e2e_secrets()
                .lock()
                .map_err(|_| SecretStoreError::LockPoisoned)
                .map(|values| values.get(&self.memory_key(key)).cloned()),
            Backend::Keyring => match self.entry(key)?.get_password() {
                Ok(value) => Ok(Some(value)),
                Err(KeyringError::NoEntry) => Ok(None),
                Err(error) => Err(SecretStoreError::from_keyring(error)),
            },
        }
    }

    fn set(&self, key: &str, value: &str) -> Result<(), SecretStoreError> {
        validate_credential(value)?;
        match &self.backend {
            #[cfg(debug_assertions)]
            Backend::Memory => {
                e2e_secrets()
                    .lock()
                    .map_err(|_| SecretStoreError::LockPoisoned)?
                    .insert(self.memory_key(key), value.to_string());
            }
            Backend::Keyring => {
                self.entry(key)?
                    .set_password(value)
                    .map_err(SecretStoreError::from_keyring)?;
            }
        }
        self.verify(key, value)
    }

    fn delete(&self, key: &str) -> Result<(), SecretStoreError> {
        match &self.backend {
            #[cfg(debug_assertions)]
            Backend::Memory => {
                e2e_secrets()
                    .lock()
                    .map_err(|_| SecretStoreError::LockPoisoned)?
                    .remove(&self.memory_key(key));
                Ok(())
            }
            Backend::Keyring => match self.entry(key)?.delete_credential() {
                Ok(()) | Err(KeyringError::NoEntry) => Ok(()),
                Err(error) => Err(SecretStoreError::from_keyring(error)),
            },
        }
    }
}

fn service_name_for_identifier(app_identifier: &str) -> String {
    if app_identifier == PRODUCTION_APP_IDENTIFIER {
        LEGACY_SERVICE_NAME.to_string()
    } else {
        format!("{SERVICE_NAME_PREFIX}{app_identifier}")
    }
}

/// Test doubles shared by the core's secret-consuming tests.
#[cfg(test)]
pub(crate) mod testing {
    use super::{SecretStore, SecretStoreError};
    use std::sync::Mutex;

    enum State {
        Available(Option<String>),
        AccessDenied,
    }

    /// Keeps one value in memory, or refuses every access like a locked keychain.
    pub(crate) struct MemorySecretStore(Mutex<State>);

    impl MemorySecretStore {
        pub(crate) fn with_value(value: Option<&str>) -> Self {
            Self(Mutex::new(State::Available(value.map(str::to_owned))))
        }

        pub(crate) fn denied() -> Self {
            Self(Mutex::new(State::AccessDenied))
        }
    }

    impl SecretStore for MemorySecretStore {
        fn get(&self, _key: &str) -> Result<Option<String>, SecretStoreError> {
            match &*self.0.lock().unwrap() {
                State::Available(value) => Ok(value.clone()),
                State::AccessDenied => Err(SecretStoreError::AccessDenied),
            }
        }

        fn set(&self, _key: &str, value: &str) -> Result<(), SecretStoreError> {
            match &mut *self.0.lock().unwrap() {
                State::Available(slot) => {
                    *slot = Some(value.to_string());
                    Ok(())
                }
                State::AccessDenied => Err(SecretStoreError::AccessDenied),
            }
        }

        fn delete(&self, _key: &str) -> Result<(), SecretStoreError> {
            match &mut *self.0.lock().unwrap() {
                State::Available(slot) => {
                    *slot = None;
                    Ok(())
                }
                State::AccessDenied => Err(SecretStoreError::AccessDenied),
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::testing::MemorySecretStore;
    use super::{
        service_name_for_identifier, validate_credential, OsSecretStore, SecretStore,
        SecretStoreError, TokenStatus, NGROK_TOKEN_KEY, PRODUCTION_APP_IDENTIFIER,
    };
    use keyring::Error as KeyringError;

    const DEBUG_APP_IDENTIFIER: &str = "com.tukuyomi032.mcvector.debug";
    const E2E_APP_IDENTIFIER: &str = "com.tukuyomi032.mcvector.e2e";

    #[test]
    fn service_name_derivation_is_deterministic() {
        assert_eq!(
            service_name_for_identifier(PRODUCTION_APP_IDENTIFIER),
            "com.mcvector.desktop"
        );
        assert_eq!(
            service_name_for_identifier(DEBUG_APP_IDENTIFIER),
            service_name_for_identifier(DEBUG_APP_IDENTIFIER)
        );
        assert_eq!(
            service_name_for_identifier(DEBUG_APP_IDENTIFIER),
            "com.mcvector.desktop.com.tukuyomi032.mcvector.debug"
        );
    }

    #[test]
    fn app_identifiers_use_isolated_service_names() {
        let production = service_name_for_identifier(PRODUCTION_APP_IDENTIFIER);
        let debug = service_name_for_identifier(DEBUG_APP_IDENTIFIER);
        let e2e = service_name_for_identifier(E2E_APP_IDENTIFIER);

        assert_ne!(production, debug);
        assert_ne!(production, e2e);
        assert_ne!(debug, e2e);
    }

    #[test]
    fn memory_store_reports_missing_present_and_access_denied_without_values() {
        let missing = MemorySecretStore::with_value(None);
        assert_eq!(missing.status(NGROK_TOKEN_KEY), Ok(TokenStatus::Missing));

        let present = MemorySecretStore::with_value(Some("test-only-secret"));
        assert_eq!(present.status(NGROK_TOKEN_KEY), Ok(TokenStatus::Present));
    }

    #[test]
    fn a_refused_store_is_access_denied_and_never_missing() {
        let denied = MemorySecretStore::denied();
        assert_eq!(
            denied.status(NGROK_TOKEN_KEY),
            Ok(TokenStatus::AccessDenied)
        );
        assert_eq!(
            denied.get(NGROK_TOKEN_KEY),
            Err(SecretStoreError::AccessDenied)
        );
        assert_eq!(
            denied.set(NGROK_TOKEN_KEY, "test-only-secret"),
            Err(SecretStoreError::AccessDenied)
        );
        assert_eq!(
            denied.delete(NGROK_TOKEN_KEY),
            Err(SecretStoreError::AccessDenied)
        );
    }

    #[test]
    fn credential_validation_rejects_blank_long_and_control_values() {
        assert_eq!(validate_credential(""), Err(SecretStoreError::InvalidValue));
        assert_eq!(
            validate_credential("   "),
            Err(SecretStoreError::InvalidValue)
        );
        assert_eq!(
            validate_credential(&"a".repeat(4097)),
            Err(SecretStoreError::InvalidValue)
        );
        assert_eq!(
            validate_credential("token\nvalue"),
            Err(SecretStoreError::InvalidValue)
        );
        assert_eq!(
            validate_credential("token\tvalue"),
            Err(SecretStoreError::InvalidValue)
        );
        assert_eq!(validate_credential(&"あ".repeat(4096)), Ok(()));
    }

    #[test]
    fn platform_failures_map_to_access_or_backend_errors_never_to_missing() {
        assert_eq!(
            SecretStoreError::from_keyring(KeyringError::NoStorageAccess(Box::new(
                std::io::Error::other("locked")
            ))),
            SecretStoreError::AccessDenied
        );
        assert_eq!(
            SecretStoreError::from_keyring(KeyringError::PlatformFailure(Box::new(
                std::io::Error::other("failed")
            ))),
            SecretStoreError::BackendUnavailable
        );
        assert_eq!(
            SecretStoreError::from_keyring(KeyringError::BadEncoding(vec![0xff])),
            SecretStoreError::BackendUnavailable
        );
    }

    #[cfg(target_os = "macos")]
    #[test]
    fn macos_locked_or_refused_items_map_to_access_denied() {
        // errSecUserCanceled, errSecAuthFailed, errSecInteractionNotAllowed
        for code in [-128, -25293, -25308] {
            let error = KeyringError::PlatformFailure(Box::new(
                security_framework::base::Error::from(code),
            ));
            assert_eq!(
                SecretStoreError::from_keyring(error),
                SecretStoreError::AccessDenied,
                "OSStatus {code} must not read as a missing token"
            );
        }
        // errSecItemNotFound is not an access problem; keep it a backend failure.
        let unrelated =
            KeyringError::PlatformFailure(Box::new(security_framework::base::Error::from(-25300)));
        assert_eq!(
            SecretStoreError::from_keyring(unrelated),
            SecretStoreError::BackendUnavailable
        );
    }

    #[cfg(debug_assertions)]
    #[test]
    fn memory_backend_round_trips_and_isolates_identifiers() {
        let store = OsSecretStore::in_memory("com.tukuyomi032.mcvector.memory-round-trip");
        let other = OsSecretStore::in_memory("com.tukuyomi032.mcvector.memory-other");

        assert_eq!(store.status(NGROK_TOKEN_KEY), Ok(TokenStatus::Missing));
        store.set(NGROK_TOKEN_KEY, "test-only-secret").unwrap();
        assert_eq!(store.status(NGROK_TOKEN_KEY), Ok(TokenStatus::Present));
        assert_eq!(
            store.get(NGROK_TOKEN_KEY).unwrap().as_deref(),
            Some("test-only-secret")
        );
        assert_eq!(other.status(NGROK_TOKEN_KEY), Ok(TokenStatus::Missing));

        assert_eq!(
            store.set(NGROK_TOKEN_KEY, "bad\nvalue"),
            Err(SecretStoreError::InvalidValue)
        );
        assert_eq!(
            store.get(NGROK_TOKEN_KEY).unwrap().as_deref(),
            Some("test-only-secret"),
            "a rejected write must keep the previous value"
        );

        store.delete(NGROK_TOKEN_KEY).unwrap();
        assert_eq!(store.status(NGROK_TOKEN_KEY), Ok(TokenStatus::Missing));
        store.delete(NGROK_TOKEN_KEY).unwrap();
    }
}
