//! Proxy network setup for the Native edition (OP-SRV-023).
use super::java_runtimes::redacted_error;
use super::*;
use mcvector_core::proxy_network::{self as core_proxy, ProxyBackendPort as CoreProxyBackendPort};

/// A backend server and the `server-port` it was given behind the proxy.
#[derive(Clone, Debug, PartialEq, Eq, uniffi::Record)]
pub struct ProxyBackendPort {
    pub server_id: String,
    pub port: u16,
}

impl From<CoreProxyBackendPort> for ProxyBackendPort {
    fn from(value: CoreProxyBackendPort) -> Self {
        Self {
            server_id: value.server_id,
            port: value.port,
        }
    }
}

/// Points the backend servers at a Velocity, Waterfall or BungeeCord proxy
/// listening on `port`. Each backend gets `online-mode=false` and a unique
/// `server-port`, from 25566 upward and skipping `port`. All or nothing: a
/// failure leaves every backend and the registry unchanged.
#[uniffi::export(async_runtime = "tokio")]
pub async fn configure_proxy_network(
    software: String,
    port: u16,
    backend_server_ids: Vec<String>,
) -> Result<Vec<ProxyBackendPort>, FfiError> {
    let (data, registry, operations) = session_handles()?;
    core_proxy::configure_proxy_network(
        &operations,
        data.clone(),
        registry,
        software,
        port,
        backend_server_ids,
    )
    .await
    .map(|ports| ports.into_iter().map(Into::into).collect())
    .map_err(|error| redacted_error(error, &data))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn proxy_errors_keep_their_code_and_lose_the_data_root() {
        let data = Path::new("/private/ffi-proxy-data");
        let error = redacted_error(
            CoreError::new(
                CoreErrorCode::ProxyPortExhausted,
                format!("Failed below {}/servers", data.display()),
            ),
            data,
        );

        let FfiError::Core {
            code,
            message,
            retryable,
        } = error;
        assert_eq!(code, CoreErrorCode::ProxyPortExhausted.as_str());
        assert!(!message.contains("/private/ffi-proxy-data"));
        assert!(!retryable);
    }

    #[test]
    fn configure_validates_arguments_and_maps_core_codes() {
        let fixture = crate::test_support::CoreSession::start();
        fixture.add_server("lobby", "Paper");
        fixture.add_server("proxy-box", "Velocity");
        let runtime = crate::test_support::runtime();

        crate::test_support::assert_error_code(
            runtime.block_on(configure_proxy_network(
                "Velocity".into(),
                0,
                vec!["lobby".into()],
            )),
            CoreErrorCode::ProxyInvalidPort,
        );
        crate::test_support::assert_error_code(
            runtime.block_on(configure_proxy_network(
                "Paper".into(),
                25577,
                vec!["lobby".into()],
            )),
            CoreErrorCode::ProxyInvalidRequest,
        );
        crate::test_support::assert_error_code(
            runtime.block_on(configure_proxy_network(
                "Velocity".into(),
                25577,
                vec!["lobby".into(), "lobby".into()],
            )),
            CoreErrorCode::ProxyInvalidRequest,
        );
        crate::test_support::assert_error_code(
            runtime.block_on(configure_proxy_network(
                "Velocity".into(),
                25577,
                vec!["missing".into()],
            )),
            CoreErrorCode::ServerNotFound,
        );
        crate::test_support::assert_error_code(
            runtime.block_on(configure_proxy_network(
                "Velocity".into(),
                25577,
                vec!["proxy-box".into()],
            )),
            CoreErrorCode::ProxyBackendIsProxy,
        );
    }

    #[test]
    fn configure_assigns_ports_and_updates_the_session_registry() {
        let fixture = crate::test_support::CoreSession::start();
        let lobby = fixture.add_server("lobby", "Paper");
        fixture.add_server("survival", "Paper");
        let runtime = crate::test_support::runtime();

        let ports = runtime
            .block_on(configure_proxy_network(
                "velocity".into(),
                25577,
                vec!["lobby".into(), "survival".into()],
            ))
            .unwrap();
        assert_eq!(
            ports,
            vec![
                ProxyBackendPort {
                    server_id: "lobby".into(),
                    port: 25566,
                },
                ProxyBackendPort {
                    server_id: "survival".into(),
                    port: 25567,
                },
            ]
        );
        assert_eq!(
            std::fs::read_to_string(lobby.join("server.properties")).unwrap(),
            "online-mode=false\nserver-port=25566\n"
        );

        let (_, registry, _) = session_handles().unwrap();
        let lobby_profile = registry
            .get_servers()
            .unwrap()
            .into_iter()
            .find(|server| server.id == "lobby")
            .unwrap();
        assert_eq!(lobby_profile.port, 25566.into());
    }
}
