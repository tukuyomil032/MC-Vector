//! Helpers for the ngrok child process: redaction, reading its log output, and
//! the supervisor that owns the child and reaps it.

use std::process::ExitStatus;

use tokio::process::Child;
use tokio::sync::{mpsc, watch};

use crate::shutdown::PROCESS_KILL_REAP_TIMEOUT;

/// Longest tunnel address accepted from ngrok output, in characters.
const MAX_URL_CHARS: usize = 2048;
/// Longest error text kept for the status, in characters.
const MAX_ERROR_CHARS: usize = 300;

/// Asks the supervisor to stop the child.
#[derive(Clone, Copy, Debug)]
pub(super) enum Control {
    Kill,
}

/// Replaces `secret` in `line` so it can be stored, emitted or parsed safely.
pub(super) fn redact(line: &str, secret: &str) -> String {
    if secret.is_empty() {
        return line.to_string();
    }
    line.replace(secret, "[REDACTED]")
}

/// The value of `key` in an ngrok logfmt line such as `lvl=info url=tcp://...`.
/// Quoted values may contain spaces. The key must start a field.
pub(super) fn logfmt_value<'a>(line: &'a str, key: &str) -> Option<&'a str> {
    let marker = format!("{key}=");
    let mut search = 0;
    while let Some(offset) = line[search..].find(&marker) {
        let start = search + offset;
        let value_start = start + marker.len();
        if start == 0 || line[..start].ends_with(' ') {
            let rest = &line[value_start..];
            return Some(match rest.strip_prefix('"') {
                Some(quoted) => quoted.split('"').next().unwrap_or_default(),
                None => rest.split_whitespace().next().unwrap_or_default(),
            });
        }
        search = value_start;
    }
    None
}

/// The tunnel address from a line that reports one (`url=tcp://host:port`).
pub(super) fn tunnel_url(line: &str) -> Option<String> {
    let value = logfmt_value(line, "url")?;
    if !value.starts_with("tcp://") || value.chars().count() > MAX_URL_CHARS {
        return None;
    }
    Some(value.to_string())
}

/// The short error text for a line that reports a failure: an `err=` field
/// with a real value, or a `lvl=eror` / `lvl=crit` level. `err=<nil>` is not
/// a failure. The input must already be redacted.
pub(super) fn error_message(line: &str) -> Option<String> {
    let error_field =
        logfmt_value(line, "err").filter(|value| !value.is_empty() && *value != "<nil>");
    let severe = matches!(logfmt_value(line, "lvl"), Some("eror" | "crit"));
    if error_field.is_none() && !severe {
        return None;
    }
    let text = error_field
        .or_else(|| logfmt_value(line, "msg"))
        .unwrap_or(line)
        .trim();
    Some(text.chars().take(MAX_ERROR_CHARS).collect())
}

/// Waits for the child to exit, or kills it when the runtime asks, and reaps
/// it either way. Returns only once the OS has collected the process.
pub(super) async fn supervise(
    mut child: Child,
    mut control: mpsc::Receiver<Control>,
) -> ExitStatus {
    tokio::select! {
        status = child.wait() => match status {
            Ok(status) => status,
            Err(error) => {
                log::error!(target: "process", "Failed to wait for ngrok process; terminating and retrying reap: {error}");
                kill_and_reap(&mut child).await
            }
        },
        _ = control.recv() => kill_and_reap(&mut child).await,
    }
}

async fn kill_and_reap(child: &mut Child) -> ExitStatus {
    loop {
        if let Err(error) = child.start_kill() {
            log::warn!(target: "process", "Failed to force-kill ngrok process; will retry: {error}");
        }
        match tokio::time::timeout(PROCESS_KILL_REAP_TIMEOUT, child.wait()).await {
            Ok(Ok(status)) => return status,
            Ok(Err(error)) => {
                log::error!(target: "process", "Failed to reap killed ngrok process; will retry: {error}");
            }
            Err(_) => {
                log::error!(target: "process", "Timed out while reaping killed ngrok process; retrying");
            }
        }
        tokio::time::sleep(std::time::Duration::from_millis(100)).await;
    }
}

/// Resolves once the supervisor has reported the child gone. Fails only if the
/// supervisor dropped its sender without reporting.
pub(super) async fn wait_for_exit(mut exited: watch::Receiver<bool>) -> Result<(), ()> {
    loop {
        if *exited.borrow() {
            return Ok(());
        }
        exited.changed().await.map_err(|_| ())?;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn logfmt_reads_plain_and_quoted_values_at_field_boundaries() {
        let line =
            r#"lvl=info msg="tunnel session started" url=tcp://0.tcp.ngrok.io:12345 err=<nil>"#;
        assert_eq!(logfmt_value(line, "lvl"), Some("info"));
        assert_eq!(logfmt_value(line, "msg"), Some("tunnel session started"));
        assert_eq!(
            logfmt_value(line, "url"),
            Some("tcp://0.tcp.ngrok.io:12345")
        );
        assert_eq!(logfmt_value(line, "err"), Some("<nil>"));
        // `err` must not match inside a longer key.
        assert_eq!(logfmt_value("myerr=1", "err"), None);
        assert_eq!(logfmt_value("lvl=info", "missing"), None);
    }

    #[test]
    fn tunnel_url_requires_a_tcp_address_within_the_length_limit() {
        assert_eq!(
            tunnel_url("lvl=info msg=tunnel url=tcp://1.tcp.ngrok.io:12345").as_deref(),
            Some("tcp://1.tcp.ngrok.io:12345")
        );
        assert_eq!(
            tunnel_url(r#"url="tcp://1.tcp.ngrok.io:12345""#).as_deref(),
            Some("tcp://1.tcp.ngrok.io:12345")
        );
        assert!(tunnel_url("url=https://example.ngrok.io").is_none());
        assert!(tunnel_url(&format!("url=tcp://{}", "a".repeat(2050))).is_none());
        assert!(tunnel_url("lvl=info no address here").is_none());
    }

    #[test]
    fn error_message_flags_err_values_and_severe_levels_but_not_nil() {
        assert_eq!(
            error_message(r#"lvl=eror msg="failed" err="authentication failed""#).as_deref(),
            Some("authentication failed")
        );
        assert_eq!(
            error_message(r#"lvl=crit msg="tunnel crashed""#).as_deref(),
            Some("tunnel crashed")
        );
        assert_eq!(
            error_message("lvl=info msg=session err=boom").as_deref(),
            Some("boom")
        );
        assert!(error_message("lvl=info msg=session err=<nil>").is_none());
        assert!(error_message("lvl=info msg=session url=tcp://0.tcp.ngrok.io:1").is_none());
    }

    #[test]
    fn redact_removes_the_secret_and_leaves_other_text() {
        assert_eq!(
            redact("token=secret-value", "secret-value"),
            "token=[REDACTED]"
        );
        assert_eq!(redact("no-secret", ""), "no-secret");
    }
}
