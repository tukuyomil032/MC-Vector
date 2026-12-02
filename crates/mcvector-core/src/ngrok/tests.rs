//! Runtime tests. A tunnel test installs a shell script as the managed `ngrok`
//! binary. The script prints ngrok-style log lines and then sleeps, so the
//! supervisor has a real child to start, read, kill and reap.

use super::*;
use crate::secret_store::testing::MemorySecretStore;
use crate::test_http::{LoopbackServer, Route};
use sha2::{Digest, Sha256};
use std::io::{Cursor, Write};
use std::process::Stdio;
use std::sync::Mutex as StdMutex;
use std::time::Duration;

const TOKEN: &str = "test-only-token-7f3a";

#[derive(Default)]
struct Recorder {
    statuses: StdMutex<Vec<NgrokStatusEvent>>,
    logs: StdMutex<Vec<NgrokLogEvent>>,
}

impl NgrokObserver for Recorder {
    fn on_status(&self, event: NgrokStatusEvent) {
        self.statuses.lock().unwrap().push(event);
    }

    fn on_log(&self, event: NgrokLogEvent) {
        self.logs.lock().unwrap().push(event);
    }
}

impl Recorder {
    fn statuses(&self) -> Vec<NgrokStatusEvent> {
        self.statuses.lock().unwrap().clone()
    }

    /// Everything the observer received, as text, for leak checks.
    fn everything(&self) -> String {
        format!(
            "{:?} {:?}",
            self.statuses.lock().unwrap(),
            self.logs.lock().unwrap()
        )
    }
}

fn observed(runtime: &NgrokRuntime) -> Arc<Recorder> {
    let recorder = Arc::new(Recorder::default());
    let observer: Arc<dyn NgrokObserver> = recorder.clone();
    runtime.set_observer(Some(observer));
    recorder
}

struct Fixture {
    _dir: tempfile::TempDir,
    context: NgrokContext,
}

fn fixture(secrets: Arc<dyn SecretStore>) -> Fixture {
    let dir = tempfile::tempdir().unwrap();
    let data_dir = dir.path().canonicalize().unwrap();
    Fixture {
        _dir: dir,
        context: NgrokContext { data_dir, secrets },
    }
}

fn token_fixture() -> Fixture {
    fixture(Arc::new(MemorySecretStore::with_value(Some(TOKEN))))
}

#[cfg(unix)]
fn install_script(context: &NgrokContext, body: &str) {
    use std::os::unix::fs::PermissionsExt;
    let dir = managed_dir(&context.data_dir);
    std::fs::create_dir_all(&dir).unwrap();
    let path = dir.join("ngrok");
    std::fs::write(&path, body).unwrap();
    std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o755)).unwrap();
}

/// Logs its pid and the token (which must come out redacted), announces a
/// tunnel on the port it was given, then stays alive until it is killed.
#[cfg(unix)]
const HEALTHY: &str = r#"#!/bin/sh
echo "lvl=info msg=starting pid=$$ token=$NGROK_AUTHTOKEN"
echo "lvl=info msg=\"tunnel session started\" obj=tunnels url=tcp://0.tcp.ngrok.io:$2"
exec sleep 30
"#;

/// Reports an authentication failure and keeps running.
#[cfg(unix)]
const FAILING: &str = r#"#!/bin/sh
echo "lvl=eror msg=\"failed to start tunnel\" err=\"authentication failed for $NGROK_AUTHTOKEN\""
exec sleep 30
"#;

async fn until(description: &str, mut ready: impl FnMut() -> bool) {
    for _ in 0..500 {
        if ready() {
            return;
        }
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    panic!("timed out waiting for {description}");
}

fn zip_bytes(entries: &[(&str, &[u8])]) -> Vec<u8> {
    let mut writer = zip::ZipWriter::new(Cursor::new(Vec::new()));
    for (name, body) in entries {
        writer
            .start_file(*name, zip::write::SimpleFileOptions::default())
            .unwrap();
        writer.write_all(body).unwrap();
    }
    writer.finish().unwrap().into_inner()
}

#[cfg(unix)]
fn pid_from_log(log: &[String]) -> u32 {
    log.iter()
        .find_map(|line| {
            line.split_whitespace()
                .find_map(|field| field.strip_prefix("pid="))
        })
        .and_then(|pid| pid.parse().ok())
        .expect("the fake ngrok logs its pid")
}

#[cfg(unix)]
fn process_alive(pid: u32) -> bool {
    std::process::Command::new("kill")
        .args(["-0", &pid.to_string()])
        .stderr(Stdio::null())
        .status()
        .map(|status| status.success())
        .unwrap_or(false)
}

#[test]
fn tunnel_requests_normalize_the_protocol_and_keep_the_server_id() {
    let request = TunnelRequest::new(" TCP ", 25565, "server-1").unwrap();
    assert_eq!(request.protocol, "tcp");
    assert_eq!(request.port, 25565);
    assert_eq!(request.server_id, "server-1");
}

#[tokio::test]
async fn invalid_protocol_port_or_server_are_rejected_before_anything_runs() {
    let fixture = token_fixture();
    let runtime = NgrokRuntime::new();
    for (protocol, port, server) in [
        ("udp", 12345, "server-1"),
        ("tcp", 0, "server-1"),
        ("tcp", 12345, "  "),
    ] {
        let error = runtime
            .start(&fixture.context, protocol, port, server)
            .await
            .unwrap_err();
        assert_eq!(
            error.code,
            CoreErrorCode::NgrokInvalidRequest,
            "{protocol} {port}"
        );
    }
    let stopped = runtime.stop().await.unwrap_err();
    assert_eq!(stopped.code, CoreErrorCode::NgrokNotRunning);
}

#[tokio::test]
async fn starting_without_an_installed_binary_fails_with_not_installed() {
    let fixture = token_fixture();
    let runtime = NgrokRuntime::new();
    let error = runtime
        .start(&fixture.context, "tcp", 12345, "server-1")
        .await
        .unwrap_err();
    assert_eq!(error.code, CoreErrorCode::NgrokNotInstalled);
    assert_eq!(runtime.snapshot().status, NgrokStatus::Stopped);
}

#[cfg(unix)]
#[test]
fn installed_binary_accepts_only_a_real_executable_named_ngrok() {
    use std::os::unix::fs::PermissionsExt;
    let fixture = token_fixture();
    let data_dir = &fixture.context.data_dir;
    let dir = managed_dir(data_dir);
    std::fs::create_dir_all(&dir).unwrap();
    let binary = dir.join("ngrok");

    assert_eq!(
        installed_binary(data_dir).unwrap_err().code,
        CoreErrorCode::NgrokNotInstalled
    );

    std::fs::write(&binary, "not executable").unwrap();
    std::fs::set_permissions(&binary, std::fs::Permissions::from_mode(0o644)).unwrap();
    assert_eq!(
        installed_binary(data_dir).unwrap_err().code,
        CoreErrorCode::NgrokBinaryInvalid
    );

    std::fs::set_permissions(&binary, std::fs::Permissions::from_mode(0o755)).unwrap();
    assert_eq!(
        installed_binary(data_dir).unwrap(),
        binary.canonicalize().unwrap()
    );
    assert!(is_installed(data_dir));

    // A non-canonical spelling of the managed folder is still accepted.
    std::fs::create_dir_all(data_dir.join("outside")).unwrap();
    let spelled = data_dir.join("outside").join("..");
    assert_eq!(
        installed_binary(&spelled).unwrap(),
        binary.canonicalize().unwrap()
    );

    std::fs::remove_file(&binary).unwrap();
    let target = data_dir.join("target-binary");
    std::fs::write(&target, "#!/bin/sh\n").unwrap();
    std::fs::set_permissions(&target, std::fs::Permissions::from_mode(0o755)).unwrap();
    std::os::unix::fs::symlink(&target, &binary).unwrap();
    assert_eq!(
        installed_binary(data_dir).unwrap_err().code,
        CoreErrorCode::NgrokBinaryInvalid,
        "a symbolic link is never run"
    );
}

#[cfg(unix)]
#[tokio::test]
async fn start_connects_publishes_the_url_and_keeps_the_token_out_of_every_surface() {
    let fixture = token_fixture();
    install_script(&fixture.context, HEALTHY);
    let runtime = NgrokRuntime::new();
    let recorder = observed(&runtime);

    runtime
        .start(&fixture.context, "tcp", 12345, "server-1")
        .await
        .unwrap();
    until("the tunnel to connect", || {
        runtime.snapshot().status == NgrokStatus::Connected
    })
    .await;

    let snapshot = runtime.snapshot();
    assert_eq!(snapshot.url.as_deref(), Some("tcp://0.tcp.ngrok.io:12345"));
    assert_eq!(snapshot.server_id.as_deref(), Some("server-1"));
    assert!(snapshot
        .recent_log
        .iter()
        .any(|line| line.contains("[REDACTED]")));
    assert!(!format!("{snapshot:?}").contains(TOKEN));
    assert!(!recorder.everything().contains(TOKEN));
    let statuses: Vec<NgrokStatus> = recorder
        .statuses()
        .into_iter()
        .map(|event| event.status)
        .collect();
    assert!(statuses.contains(&NgrokStatus::Connecting));
    assert!(statuses.contains(&NgrokStatus::Connected));
    assert!(recorder
        .logs
        .lock()
        .unwrap()
        .iter()
        .all(|log| log.server_id.as_deref() == Some("server-1")));

    runtime.stop().await.unwrap();
    let stopped = runtime.snapshot();
    assert_eq!(stopped.status, NgrokStatus::Stopped);
    assert_eq!(stopped.url, None);
    assert_eq!(stopped.server_id, None);
    let last = recorder.statuses().last().cloned().unwrap();
    assert_eq!(last.status, NgrokStatus::Stopped);
    assert_eq!(
        last.server_id.as_deref(),
        Some("server-1"),
        "the stop event names the server it stopped, so listeners can match it"
    );
}

#[cfg(unix)]
#[tokio::test]
async fn an_error_line_marks_the_tunnel_while_the_process_keeps_running() {
    let fixture = token_fixture();
    install_script(&fixture.context, FAILING);
    let runtime = NgrokRuntime::new();
    runtime
        .start(&fixture.context, "tcp", 12345, "server-1")
        .await
        .unwrap();
    until("the error status", || {
        matches!(runtime.snapshot().status, NgrokStatus::Error { .. })
    })
    .await;

    let snapshot = runtime.snapshot();
    let NgrokStatus::Error { message } = &snapshot.status else {
        panic!("expected an error status");
    };
    assert!(message.contains("authentication failed"), "{message}");
    assert!(!message.contains(TOKEN));
    assert_eq!(snapshot.url, None);
    assert!(!format!("{snapshot:?}").contains(TOKEN));

    // The process is still registered, so a stop reaches it and succeeds.
    runtime.stop().await.unwrap();
    assert_eq!(runtime.snapshot().status, NgrokStatus::Stopped);
}

#[cfg(unix)]
#[tokio::test]
async fn starting_again_replaces_the_running_tunnel_and_reaps_its_child() {
    let fixture = token_fixture();
    install_script(&fixture.context, HEALTHY);
    let runtime = NgrokRuntime::new();
    runtime
        .start(&fixture.context, "tcp", 12345, "server-1")
        .await
        .unwrap();
    until("the first tunnel", || runtime.snapshot().url.is_some()).await;
    let old_pid = pid_from_log(&runtime.snapshot().recent_log);

    runtime
        .start(&fixture.context, "tcp", 23456, "server-2")
        .await
        .unwrap();
    until("the replacement tunnel", || {
        runtime.snapshot().url.as_deref() == Some("tcp://0.tcp.ngrok.io:23456")
    })
    .await;

    let snapshot = runtime.snapshot();
    assert_eq!(snapshot.server_id.as_deref(), Some("server-2"));
    assert!(!process_alive(old_pid), "the replaced child must be reaped");
    runtime.stop().await.unwrap();
}

#[cfg(unix)]
#[tokio::test]
async fn a_missing_or_refused_token_stops_the_start_before_any_process_runs() {
    let cases: [(Arc<dyn SecretStore>, CoreErrorCode); 2] = [
        (
            Arc::new(MemorySecretStore::with_value(None)),
            CoreErrorCode::NgrokTokenMissing,
        ),
        (
            Arc::new(MemorySecretStore::denied()),
            CoreErrorCode::NgrokTokenAccessDenied,
        ),
    ];
    for (secrets, code) in cases {
        let fixture = fixture(secrets);
        install_script(&fixture.context, HEALTHY);
        let runtime = NgrokRuntime::new();
        let error = runtime
            .start(&fixture.context, "tcp", 12345, "server-1")
            .await
            .unwrap_err();
        assert_eq!(error.code, code);
        assert_eq!(runtime.snapshot().status, NgrokStatus::Stopped);
        assert_eq!(runtime.snapshot().url, None);
    }
}

#[cfg(unix)]
#[tokio::test]
async fn ensure_and_start_uses_an_installed_binary_without_downloading() {
    let fixture = token_fixture();
    install_script(&fixture.context, HEALTHY);
    let runtime = NgrokRuntime::new();
    runtime
        .ensure_and_start(&fixture.context, "tcp", 12345, "server-1")
        .await
        .unwrap();
    until("the tunnel to connect", || {
        runtime.snapshot().status == NgrokStatus::Connected
    })
    .await;
    assert_eq!(
        runtime.snapshot().url.as_deref(),
        Some("tcp://0.tcp.ngrok.io:12345")
    );
    runtime.stop().await.unwrap();
}

#[cfg(unix)]
#[tokio::test]
async fn ensure_and_start_downloads_a_missing_binary_then_connects() {
    let platform = download::platform().expect("the test host has a published platform");
    let archive = zip_bytes(&[("ngrok", HEALTHY.as_bytes())]);
    let checksum = format!("{:x}", Sha256::digest(&archive));
    let index = format!(
        r#"<a href="{{base}}/ngrok-v3-stable-{platform}.zip">download</a><input readonly value="{checksum}">"#
    );
    let server = LoopbackServer::start(
        vec![
            Route {
                path: "/index".to_string(),
                content_type: "application/json",
                body: index.into_bytes(),
            },
            Route::bytes(&format!("/ngrok-v3-stable-{platform}.zip"), archive),
        ],
        2,
    );
    let source = download::InstallSource {
        index_url: server.url("/index").to_string(),
        enforce_archive_policy: false,
        limits: download::PRODUCTION_LIMITS,
    };
    let fixture = token_fixture();
    let runtime = NgrokRuntime::new();
    let recorder = observed(&runtime);

    runtime
        .ensure_and_start_from(&fixture.context, "tcp", 12345, "server-1", &source)
        .await
        .unwrap();
    until("the tunnel to connect", || {
        runtime.snapshot().status == NgrokStatus::Connected
    })
    .await;

    assert!(managed_dir(&fixture.context.data_dir)
        .join("ngrok")
        .is_file());
    assert!(recorder.statuses().iter().any(|event| {
        matches!(event.status, NgrokStatus::Downloading { .. })
            && event.server_id.as_deref() == Some("server-1")
    }));
    assert!(!recorder.everything().contains(TOKEN));
    runtime.stop().await.unwrap();
    server.finish();
}

#[tokio::test]
async fn a_failed_download_ends_the_download_state_and_names_no_server() {
    // The index answers 404, so the download fails before anything is written.
    let server = LoopbackServer::start(Vec::new(), 1);
    let source = download::InstallSource {
        index_url: server.url("/index").to_string(),
        enforce_archive_policy: false,
        limits: download::PRODUCTION_LIMITS,
    };
    let fixture = token_fixture();
    let runtime = NgrokRuntime::new();
    let recorder = observed(&runtime);

    let error = runtime
        .ensure_and_start_from(&fixture.context, "tcp", 12345, "server-1", &source)
        .await
        .unwrap_err();

    assert_eq!(error.code, CoreErrorCode::DownloadNetworkFailed);
    let snapshot = runtime.snapshot();
    assert_eq!(snapshot.status, NgrokStatus::Stopped);
    assert_eq!(snapshot.server_id, None);
    let last = recorder.statuses().last().cloned().unwrap();
    assert_eq!(last.status, NgrokStatus::Stopped);
    server.finish();
}

#[cfg(unix)]
#[tokio::test]
async fn shutdown_stops_the_tunnel_and_refuses_later_starts() {
    let fixture = token_fixture();
    install_script(&fixture.context, HEALTHY);
    let runtime = NgrokRuntime::new();
    runtime
        .start(&fixture.context, "tcp", 12345, "server-1")
        .await
        .unwrap();
    until("the tunnel to connect", || runtime.snapshot().url.is_some()).await;

    runtime.shutdown().await.unwrap();
    assert_eq!(runtime.snapshot().status, NgrokStatus::Stopped);
    let refused = runtime
        .start(&fixture.context, "tcp", 12345, "server-1")
        .await
        .unwrap_err();
    assert_eq!(refused.code, CoreErrorCode::NgrokShuttingDown);
    runtime.shutdown().await.unwrap();
}
