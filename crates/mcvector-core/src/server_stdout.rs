use crate::metric_history::{extract_tps_from_log_line, MetricHistory, MetricHistorySnapshot};

/// The metrics and Console routing result for a line read from server stdout.
pub struct StdoutLineRoute {
    pub metric_snapshot: Option<MetricHistorySnapshot>,
    pub console_line: Option<String>,
}

/// Record recognized TPS responses when history is available and keep them out of Console.
///
/// `history` is absent when the stdout reader belongs to a stale server generation. The
/// response is still recognized and filtered, but cannot update the current generation's
/// metric history.
pub fn route_stdout_line(history: Option<&mut MetricHistory>, line: String) -> StdoutLineRoute {
    let tps = extract_tps_from_log_line(&line);
    let metric_snapshot = match (history, tps) {
        (Some(history), Some(tps)) => history.record_tps(tps),
        _ => None,
    };

    StdoutLineRoute {
        metric_snapshot,
        console_line: tps.is_none().then_some(line),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn recognized_tps_updates_history_and_is_hidden() {
        let mut history = MetricHistory::new("s".into(), 4, std::time::Instant::now());
        let route = route_stdout_line(Some(&mut history), "TPS: 19.5".into());
        let snapshot = route.metric_snapshot.unwrap();
        assert_eq!(snapshot.generation, 4);
        assert_eq!(snapshot.sequence, 1);
        assert_eq!(snapshot.tps[0].tps, 19.5);
        assert!(route.console_line.is_none());
    }

    #[test]
    fn stale_tps_is_filtered_without_snapshot() {
        let route = route_stdout_line(None, "TPS: 20".into());
        assert!(route.metric_snapshot.is_none());
        assert!(route.console_line.is_none());
    }

    #[test]
    fn ordinary_and_invalid_lines_are_preserved_exactly() {
        for line in ["", "日本語 log ", "TPS: NaN", "TPS: -1", "https: 20"] {
            let mut history = MetricHistory::new("s".into(), 1, std::time::Instant::now());
            for route in [
                route_stdout_line(None, line.into()),
                route_stdout_line(Some(&mut history), line.into()),
            ] {
                assert_eq!(route.console_line.as_deref(), Some(line));
                assert!(route.metric_snapshot.is_none());
            }
            assert_eq!(history.snapshot().sequence, 0);
        }
    }
}
