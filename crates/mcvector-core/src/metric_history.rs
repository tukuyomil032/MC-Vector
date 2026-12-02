use std::collections::VecDeque;
use std::time::Instant;

pub const METRIC_WINDOW_MS: u64 = 60_000;

pub fn should_poll_tps(software: &str) -> bool {
    matches!(software, "Paper" | "LeafMC")
}

#[derive(Clone, Debug, PartialEq, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ResourceMetricPoint {
    pub elapsed_ms: u64,
    pub cpu: f32,
    /// Process memory in bytes, matching the existing `server-stats` event.
    pub memory: u64,
}

#[derive(Clone, Debug, PartialEq, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct TpsMetricPoint {
    pub elapsed_ms: u64,
    pub tps: f32,
}

#[derive(Clone, Debug, PartialEq, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct MetricHistorySnapshot {
    pub server_id: String,
    pub generation: u64,
    pub sequence: u64,
    pub elapsed_ms: u64,
    pub resource: Vec<ResourceMetricPoint>,
    pub tps: Vec<TpsMetricPoint>,
}

#[derive(Debug)]
pub struct MetricHistory {
    server_id: String,
    generation: u64,
    started_at: Instant,
    sequence: u64,
    resource: VecDeque<ResourceMetricPoint>,
    tps: VecDeque<TpsMetricPoint>,
}

impl MetricHistory {
    pub fn new(server_id: String, generation: u64, started_at: Instant) -> Self {
        Self {
            server_id,
            generation,
            started_at,
            sequence: 0,
            resource: VecDeque::new(),
            tps: VecDeque::new(),
        }
    }

    pub fn elapsed_ms(&self) -> u64 {
        self.started_at
            .elapsed()
            .as_millis()
            .min(u128::from(u64::MAX)) as u64
    }

    pub fn record_resource(&mut self, cpu: f32, memory: u64) -> MetricHistorySnapshot {
        self.record_resource_at(self.elapsed_ms(), cpu, memory)
    }

    pub fn record_resource_at(
        &mut self,
        elapsed_ms: u64,
        cpu: f32,
        memory: u64,
    ) -> MetricHistorySnapshot {
        self.resource.push_back(ResourceMetricPoint {
            elapsed_ms,
            cpu: if cpu.is_finite() {
                cpu.clamp(0.0, 100.0)
            } else {
                0.0
            },
            memory,
        });
        self.prune_at(elapsed_ms);
        self.advance_sequence();
        self.snapshot_at(elapsed_ms)
    }

    pub fn record_tps(&mut self, tps: f32) -> Option<MetricHistorySnapshot> {
        if !tps.is_finite() || tps < 0.0 {
            return None;
        }
        let elapsed_ms = self.elapsed_ms();
        Some(self.record_tps_at(elapsed_ms, tps))
    }

    pub fn record_tps_at(&mut self, elapsed_ms: u64, tps: f32) -> MetricHistorySnapshot {
        self.tps.push_back(TpsMetricPoint {
            elapsed_ms,
            tps: tps.clamp(0.0, 25.0),
        });
        self.prune_at(elapsed_ms);
        self.advance_sequence();
        self.snapshot_at(elapsed_ms)
    }

    pub fn record_tps_from_log(&mut self, line: &str) -> Option<MetricHistorySnapshot> {
        self.record_tps(extract_tps_from_log_line(line)?)
    }

    pub fn latest_resource(&self) -> Option<&ResourceMetricPoint> {
        self.resource.back()
    }

    pub fn snapshot(&mut self) -> MetricHistorySnapshot {
        let elapsed_ms = self.elapsed_ms();
        self.prune_at(elapsed_ms);
        self.snapshot_at(elapsed_ms)
    }

    fn snapshot_at(&self, elapsed_ms: u64) -> MetricHistorySnapshot {
        MetricHistorySnapshot {
            server_id: self.server_id.clone(),
            generation: self.generation,
            sequence: self.sequence,
            elapsed_ms,
            resource: self.resource.iter().cloned().collect(),
            tps: self.tps.iter().cloned().collect(),
        }
    }

    fn advance_sequence(&mut self) {
        self.sequence = self.sequence.saturating_add(1);
    }

    fn prune_at(&mut self, elapsed_ms: u64) {
        let cutoff = elapsed_ms.saturating_sub(METRIC_WINDOW_MS);
        while self.resource.len() > 1
            && self
                .resource
                .get(1)
                .is_some_and(|point| point.elapsed_ms < cutoff)
        {
            self.resource.pop_front();
        }
        while self.tps.len() > 1
            && self
                .tps
                .get(1)
                .is_some_and(|point| point.elapsed_ms < cutoff)
        {
            self.tps.pop_front();
        }
    }
}

pub fn extract_tps_from_log_line(line: &str) -> Option<f32> {
    let normalized = strip_log_formatting(line);
    let lowercase = normalized.to_ascii_lowercase();
    let tps_index = lowercase.match_indices("tps").find_map(|(index, _)| {
        let preceding = lowercase[..index].chars().next_back();
        let following = lowercase[index + 3..].chars().next();
        let is_token_boundary = |character: Option<char>| {
            !character.is_some_and(|character| character.is_alphanumeric() || character == '_')
        };

        (is_token_boundary(preceding) && is_token_boundary(following)).then_some(index)
    })?;
    let after_tps = normalized[tps_index + 3..].trim_start();
    let value_text = if let Some(value) = after_tps.strip_prefix(':') {
        value
    } else if let Some(value) = after_tps.strip_prefix('=') {
        value
    } else {
        const PAPER_TPS_PREFIX: &str = "from last 1m, 5m, 15m:";
        let lowercase = after_tps.to_ascii_lowercase();
        if !lowercase.starts_with(PAPER_TPS_PREFIX) {
            return None;
        }
        &after_tps[PAPER_TPS_PREFIX.len()..]
    };

    let first_value = value_text.split(',').next()?.trim();
    let value = first_value.parse::<f32>().ok()?;
    if !value.is_finite() || value < 0.0 {
        return None;
    }
    Some(value.clamp(0.0, 25.0))
}

fn strip_log_formatting(line: &str) -> String {
    let mut characters = line.chars().peekable();
    let mut result = String::with_capacity(line.len());

    while let Some(character) = characters.next() {
        if character == '\u{1b}' && characters.peek() == Some(&'[') {
            characters.next();
            for escape_character in characters.by_ref() {
                if escape_character.is_ascii_alphabetic() {
                    break;
                }
            }
            continue;
        }

        if character == '§' {
            characters.next();
            continue;
        }

        if character == '&'
            && characters.peek().is_some_and(|next| {
                next.is_ascii_hexdigit()
                    || matches!(next.to_ascii_uppercase(), 'K'..='O' | 'R' | 'X')
            })
        {
            characters.next();
            continue;
        }

        result.push(character);
    }

    result
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn software_polling_is_exact() {
        for software in ["Paper", "LeafMC"] {
            assert!(should_poll_tps(software));
        }
        for software in ["paper", "Vanilla", "", "Paper "] {
            assert!(!should_poll_tps(software));
        }
    }

    #[test]
    fn resource_values_are_sanitized_and_memory_preserved() {
        let mut history = MetricHistory::new("server".into(), 7, Instant::now());
        assert!(history.latest_resource().is_none());
        for (input, expected) in [
            (-1.0, 0.0),
            (101.0, 100.0),
            (f32::NAN, 0.0),
            (f32::INFINITY, 0.0),
            (42.0, 42.0),
        ] {
            let snapshot = history.record_resource_at(0, input, u64::MAX);
            assert_eq!(snapshot.resource.last().unwrap().cpu, expected);
            assert_eq!(history.latest_resource().unwrap().memory, u64::MAX);
            assert_eq!(snapshot.server_id, "server");
            assert_eq!(snapshot.generation, 7);
        }
        assert_eq!(history.snapshot().sequence, 5);
    }

    #[test]
    fn pruning_keeps_boundary_and_one_preceding_sample() {
        let mut history = MetricHistory::new("s".into(), 1, Instant::now());
        for time in [0, 1, 2, 60_001] {
            history.record_resource_at(time, 10.0, 1);
            history.record_tps_at(time, 20.0);
        }
        assert_eq!(
            history
                .snapshot_at(60_001)
                .resource
                .iter()
                .map(|p| p.elapsed_ms)
                .collect::<Vec<_>>(),
            vec![0, 1, 2, 60_001]
        );
        history.prune_at(60_003);
        assert_eq!(history.resource.front().unwrap().elapsed_ms, 2);
        assert_eq!(history.tps.front().unwrap().elapsed_ms, 2);
        history.prune_at(u64::MAX);
        assert_eq!(history.resource.len(), 1);
        assert_eq!(history.tps.len(), 1);
    }

    #[test]
    fn tps_validation_and_sequence_saturation() {
        let mut history = MetricHistory::new("s".into(), 1, Instant::now());
        for value in [-1.0, f32::NAN, f32::INFINITY] {
            assert!(history.record_tps(value).is_none());
        }
        assert_eq!(history.sequence, 0);
        assert_eq!(history.record_tps_at(0, 100.0).tps[0].tps, 25.0);
        history.sequence = u64::MAX;
        assert_eq!(history.record_resource(1.0, 2).sequence, u64::MAX);
        assert!(history.record_tps_from_log("TPS: 20").is_some());
        assert!(history.record_tps_from_log("hello").is_none());
    }

    #[test]
    fn log_parser_accepts_formats_and_rejects_invalid_tokens() {
        for line in [
            "TPS: 20",
            "TPS=20",
            "TPS from last 1m, 5m, 15m: 20, 19, 18",
            "\u{1b}[32mTPS: §a20\u{1b}[0m",
            "&aTPS: &b20",
        ] {
            assert_eq!(extract_tps_from_log_line(line), Some(20.0), "{line}");
        }
        assert_eq!(extract_tps_from_log_line("TPS: 30"), Some(25.0));
        for line in [
            "",
            "https: 20",
            "my_tps: 20",
            "TPSx: 20",
            "TPS 20",
            "TPS: -1",
            "TPS: NaN",
            "TPS: inf",
            "TPS:",
        ] {
            assert_eq!(extract_tps_from_log_line(line), None, "{line}");
        }
    }
    #[test]
    fn snapshot_prunes_without_advancing_sequence_and_serializes_camel_case() {
        let mut history = MetricHistory::new(
            "s".into(),
            9,
            Instant::now() - std::time::Duration::from_millis(120_000),
        );
        history.record_resource_at(0, 1.0, 2);
        history.record_resource_at(1, 3.0, 4);
        history.record_tps_at(0, 20.0);
        let snapshot = history.snapshot();
        assert!(snapshot.elapsed_ms >= 120_000);
        assert_eq!(snapshot.sequence, 3);
        assert_eq!(snapshot.resource.len(), 1);
        assert_eq!(snapshot.resource[0].memory, 4);
        assert_eq!(snapshot.tps.len(), 1);
        let json = serde_json::to_value(snapshot).unwrap();
        assert_eq!(json["serverId"], "s");
        assert_eq!(json["generation"], 9);
        assert_eq!(json["resource"][0]["elapsedMs"], 1);
    }
}
