//! Compares two responses: their headers, their bodies line by line and,
//! when both are JSON, value by value, so that keys in another order or a
//! different indent do not count as changes.

use serde::Serialize;
use serde_json::Value;

use crate::{Indent, Response};

/// How many JSON changes are listed; the rest are only counted.
const CHANGES: usize = 1000;
/// A value in a JSON change is shown up to this many characters.
const PREVIEW: usize = 200;
/// The line diff does at most about this much work before it settles for
/// a rougher answer, so that two unrelated large bodies stay quick.
const WORK: usize = 50_000_000;
/// Keys that name an element of an array, tried in this order, to match
/// elements up when an array was reordered or had something inserted.
const IDENTITIES: &[&str] = &["id", "_id", "uuid", "key"];

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum DiffKind {
    Same,
    /// Only in the left response.
    Removed,
    /// Only in the right response.
    Added,
    /// In both, with different values.
    Changed,
}

/// A header in either response, or both.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct HeaderDiff {
    /// As the right response writes it, or the left when only it has it.
    pub name: String,
    pub kind: DiffKind,
    /// Every value of the header, one per line; empty when it is missing.
    pub left: String,
    pub right: String,
}

/// A value that differs between two JSON bodies.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct JsonChange {
    /// Where it is, written as tests and captures write it, such as
    /// `body.items[2].price`.
    pub path: String,
    pub kind: DiffKind,
    /// The value on each side, as compact JSON, cut short when long; empty
    /// on the side that does not have it.
    pub left: String,
    pub right: String,
}

/// One line of the two bodies side by side.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct DiffLine {
    /// `Same`, `Removed` or `Added`; lines are never `Changed`.
    pub kind: DiffKind,
    /// Line numbers, from 1, on the side or sides the line is on.
    pub left: Option<u32>,
    pub right: Option<u32>,
    pub text: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct Comparison {
    /// Every header of either response, in the order the right one has
    /// them and then the left one's that it lacks.
    pub headers: Vec<HeaderDiff>,
    /// Whether both bodies are JSON, compared value by value in `changes`.
    pub json: bool,
    /// The values that differ, in the order they appear.
    pub changes: Vec<JsonChange>,
    /// How many further changes `changes` leaves out.
    pub more_changes: u32,
    /// Both bodies, line by line. JSON is indented, with keys sorted.
    pub lines: Vec<DiffLine>,
    /// Whether the line diff gave up on finding the fewest changes, which
    /// happens only when the bodies have little in common.
    pub rough: bool,
    /// Whether the bodies are the same. For JSON, the same values.
    pub same_body: bool,
}

/// Compares `left`, usually the earlier response, with `right`.
pub fn compare_responses(left: &Response, right: &Response, indent: Indent) -> Comparison {
    let headers = compare_headers(left, right);
    // Binary bodies are compared only as a whole.
    if left.bytes.is_some() || right.bytes.is_some() {
        return Comparison {
            headers,
            json: false,
            changes: Vec::new(),
            more_changes: 0,
            lines: Vec::new(),
            rough: false,
            same_body: left.bytes == right.bytes && left.body == right.body,
        };
    }
    let parse = |body: &str| -> Option<Value> {
        let trimmed = body.trim_start();
        if !trimmed.starts_with(['{', '[']) {
            return None;
        }
        serde_json::from_str(trimmed).ok()
    };
    let (json, changes, more_changes, same_body, texts) =
        match (parse(&left.body), parse(&right.body)) {
            (Some(a), Some(b)) => {
                let mut found = Changes::default();
                found.compare("body".into(), &a, &b);
                let texts = (indented(&sorted(a), indent), indented(&sorted(b), indent));
                let same = found.list.is_empty() && found.more == 0;
                (true, found.list, found.more, same, texts)
            }
            _ => (
                false,
                Vec::new(),
                0,
                left.body == right.body,
                (left.body.clone(), right.body.clone()),
            ),
        };
    let (lines, rough) = diff_lines(&texts.0, &texts.1);
    Comparison {
        headers,
        json,
        changes,
        more_changes,
        lines,
        rough,
        same_body,
    }
}

fn compare_headers(left: &Response, right: &Response) -> Vec<HeaderDiff> {
    // Names in first appearance order, values gathered under each.
    fn gather(response: &Response) -> Vec<(String, Vec<&str>)> {
        let mut out: Vec<(String, Vec<&str>)> = Vec::new();
        for header in &response.headers {
            match out
                .iter_mut()
                .find(|(name, _)| name.eq_ignore_ascii_case(&header.name))
            {
                Some((_, values)) => values.push(&header.value),
                None => out.push((header.name.clone(), vec![&header.value])),
            }
        }
        out
    }
    let (old, new) = (gather(left), gather(right));
    let find = |list: &[(String, Vec<&str>)], name: &str| -> Option<String> {
        list.iter()
            .find(|(n, _)| n.eq_ignore_ascii_case(name))
            .map(|(_, values)| values.join("\n"))
    };
    let mut out: Vec<HeaderDiff> = new
        .iter()
        .map(|(name, values)| {
            let right = values.join("\n");
            match find(&old, name) {
                Some(left) => HeaderDiff {
                    name: name.clone(),
                    kind: if left == right {
                        DiffKind::Same
                    } else {
                        DiffKind::Changed
                    },
                    left,
                    right,
                },
                None => HeaderDiff {
                    name: name.clone(),
                    kind: DiffKind::Added,
                    left: String::new(),
                    right,
                },
            }
        })
        .collect();
    for (name, values) in &old {
        if find(&new, name).is_none() {
            out.push(HeaderDiff {
                name: name.clone(),
                kind: DiffKind::Removed,
                left: values.join("\n"),
                right: String::new(),
            });
        }
    }
    out
}

#[derive(Default)]
struct Changes {
    list: Vec<JsonChange>,
    more: u32,
}

impl Changes {
    fn push(&mut self, path: String, kind: DiffKind, left: Option<&Value>, right: Option<&Value>) {
        if self.list.len() == CHANGES {
            self.more += 1;
            return;
        }
        self.list.push(JsonChange {
            path,
            kind,
            left: left.map_or_else(String::new, preview),
            right: right.map_or_else(String::new, preview),
        });
    }

    fn compare(&mut self, path: String, left: &Value, right: &Value) {
        match (left, right) {
            (Value::Object(a), Value::Object(b)) => {
                for (key, value) in a {
                    let at = key_path(&path, key);
                    match b.get(key) {
                        Some(other) => self.compare(at, value, other),
                        None => self.push(at, DiffKind::Removed, Some(value), None),
                    }
                }
                for (key, value) in b {
                    if !a.contains_key(key) {
                        self.push(key_path(&path, key), DiffKind::Added, None, Some(value));
                    }
                }
            }
            (Value::Array(a), Value::Array(b)) => match identity(a, b) {
                Some(key) => self.compare_by(&path, key, a, b),
                None => {
                    for (i, (x, y)) in a.iter().zip(b).enumerate() {
                        self.compare(format!("{path}[{i}]"), x, y);
                    }
                    for (i, x) in a.iter().enumerate().skip(b.len()) {
                        self.push(format!("{path}[{i}]"), DiffKind::Removed, Some(x), None);
                    }
                    for (i, y) in b.iter().enumerate().skip(a.len()) {
                        self.push(format!("{path}[{i}]"), DiffKind::Added, None, Some(y));
                    }
                }
            },
            (a, b) if same(a, b) => {}
            (a, b) => self.push(path, DiffKind::Changed, Some(a), Some(b)),
        }
    }

    /// Compares two arrays whose elements are objects named by `key`,
    /// pairing elements by name rather than by position. A change is
    /// placed where the element is in the right array, or in the left one
    /// for an element that went.
    fn compare_by(&mut self, path: &str, key: &str, a: &[Value], b: &[Value]) {
        let name = |v: &Value| v[key].clone();
        for (i, y) in b.iter().enumerate() {
            let at = format!("{path}[{i}]");
            match a.iter().find(|x| same(&name(x), &name(y))) {
                Some(x) => self.compare(at, x, y),
                None => self.push(at, DiffKind::Added, None, Some(y)),
            }
        }
        for (i, x) in a.iter().enumerate() {
            if !b.iter().any(|y| same(&name(x), &name(y))) {
                self.push(format!("{path}[{i}]"), DiffKind::Removed, Some(x), None);
            }
        }
    }
}

/// The key that names every element of both arrays, each name once, if
/// there is one.
fn identity(a: &[Value], b: &[Value]) -> Option<&'static str> {
    if a.is_empty() || b.is_empty() {
        return None;
    }
    IDENTITIES.iter().copied().find(|key| {
        [a, b].iter().all(|list| {
            let mut seen: Vec<&Value> = Vec::with_capacity(list.len());
            list.iter().all(|element| match element.get(key) {
                Some(name @ (Value::String(_) | Value::Number(_)))
                    if !seen.iter().any(|s| same(s, name)) =>
                {
                    seen.push(name);
                    true
                }
                _ => false,
            })
        })
    })
}

/// Whether two values are equal, with `1` and `1.0` counting as the same.
fn same(a: &Value, b: &Value) -> bool {
    match (a, b) {
        (Value::Number(x), Value::Number(y)) => {
            x == y || x.as_f64().is_some_and(|x| y.as_f64() == Some(x))
        }
        (Value::Array(x), Value::Array(y)) => {
            x.len() == y.len() && x.iter().zip(y).all(|(x, y)| same(x, y))
        }
        (Value::Object(x), Value::Object(y)) => {
            x.len() == y.len() && x.iter().all(|(k, v)| y.get(k).is_some_and(|w| same(v, w)))
        }
        _ => a == b,
    }
}

/// `path.key`, or `path["key"]` for a key a dot cannot reach.
fn key_path(path: &str, key: &str) -> String {
    let plain = !key.is_empty()
        && key
            .chars()
            .all(|c| c.is_alphanumeric() || c == '_' || c == '-' || c == '$');
    if plain {
        format!("{path}.{key}")
    } else {
        format!("{path}[{}]", serde_json::to_string(key).unwrap_or_default())
    }
}

fn preview(value: &Value) -> String {
    let text = value.to_string();
    if text.chars().count() <= PREVIEW {
        return text;
    }
    let cut: String = text.chars().take(PREVIEW).collect();
    format!("{cut}…")
}

/// `value` with the keys of every object in sorted order.
fn sorted(value: Value) -> Value {
    match value {
        Value::Object(map) => {
            let mut entries: Vec<(String, Value)> = map.into_iter().collect();
            entries.sort_by(|a, b| a.0.cmp(&b.0));
            Value::Object(entries.into_iter().map(|(k, v)| (k, sorted(v))).collect())
        }
        Value::Array(list) => Value::Array(list.into_iter().map(sorted).collect()),
        other => other,
    }
}

fn indented(value: &Value, indent: Indent) -> String {
    let indent: &[u8] = match indent {
        Indent::TwoSpaces => b"  ",
        Indent::FourSpaces => b"    ",
        Indent::Tab => b"\t",
    };
    let mut out = Vec::new();
    let formatter = serde_json::ser::PrettyFormatter::with_indent(indent);
    let mut serializer = serde_json::Serializer::with_formatter(&mut out, formatter);
    if value.serialize(&mut serializer).is_err() {
        return value.to_string();
    }
    String::from_utf8(out).unwrap_or_default()
}

/// The lines of `left` and `right` side by side, and whether the answer is
/// rough: when the bodies differ too much for the search to finish
/// quickly, what remains between the lines they share at either end is
/// shown as all removed and then all added.
fn diff_lines(left: &str, right: &str) -> (Vec<DiffLine>, bool) {
    let a: Vec<&str> = if left.is_empty() {
        Vec::new()
    } else {
        left.lines().collect()
    };
    let b: Vec<&str> = if right.is_empty() {
        Vec::new()
    } else {
        right.lines().collect()
    };
    // Lines both share at the start and the end need no search.
    let start = a.iter().zip(&b).take_while(|(x, y)| x == y).count();
    let end = a[start..]
        .iter()
        .rev()
        .zip(b[start..].iter().rev())
        .take_while(|(x, y)| x == y)
        .count();
    let (middle_a, middle_b) = (&a[start..a.len() - end], &b[start..b.len() - end]);

    let mut out = Vec::with_capacity(a.len().max(b.len()));
    let line = |kind, left: Option<usize>, right: Option<usize>, text: &str| DiffLine {
        kind,
        left: left.map(|i| i as u32 + 1),
        right: right.map(|j| j as u32 + 1),
        text: text.to_string(),
    };
    for (i, text) in a[..start].iter().enumerate() {
        out.push(line(DiffKind::Same, Some(i), Some(i), text));
    }
    let (steps, rough) = match myers(middle_a, middle_b) {
        Some(steps) => (steps, false),
        None => {
            let mut steps: Vec<Step> = (0..middle_a.len()).map(Step::Removed).collect();
            steps.extend((0..middle_b.len()).map(Step::Added));
            (steps, true)
        }
    };
    for step in steps {
        match step {
            Step::Same(i, j) => out.push(line(
                DiffKind::Same,
                Some(start + i),
                Some(start + j),
                middle_a[i],
            )),
            Step::Removed(i) => {
                out.push(line(DiffKind::Removed, Some(start + i), None, middle_a[i]))
            }
            Step::Added(j) => out.push(line(DiffKind::Added, None, Some(start + j), middle_b[j])),
        }
    }
    for k in 0..end {
        let (i, j) = (a.len() - end + k, b.len() - end + k);
        out.push(line(DiffKind::Same, Some(i), Some(j), a[i]));
    }
    (out, rough)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Step {
    Same(usize, usize),
    Removed(usize),
    Added(usize),
}

/// The fewest removals and additions that turn `a` into `b` (Myers, 1986),
/// or `None` when finding them would take too long.
fn myers(a: &[&str], b: &[&str]) -> Option<Vec<Step>> {
    let (n, m) = (a.len() as isize, b.len() as isize);
    let max = (n + m) as usize;
    let limit = (WORK / (max + 1)).max(100).min(max);
    // `v[k]` is the furthest x reached on diagonal k = x - y; `trace[d]`
    // keeps it as it was before step d, for diagonals -d-1 to d+1.
    let offset = max as isize + 1;
    let mut v = vec![0isize; 2 * max + 3];
    let mut trace: Vec<Vec<isize>> = Vec::new();
    for d in 0..=limit as isize {
        trace.push(v[(offset - d - 1) as usize..=(offset + d + 1) as usize].to_vec());
        let mut k = -d;
        while k <= d {
            let at = (offset + k) as usize;
            let mut x = if k == -d || (k != d && v[at - 1] < v[at + 1]) {
                v[at + 1]
            } else {
                v[at - 1] + 1
            };
            let mut y = x - k;
            while x < n && y < m && a[x as usize] == b[y as usize] {
                x += 1;
                y += 1;
            }
            v[at] = x;
            if x >= n && y >= m {
                return Some(backtrack(&trace, n, m));
            }
            k += 2;
        }
    }
    None
}

fn backtrack(trace: &[Vec<isize>], n: isize, m: isize) -> Vec<Step> {
    let (mut x, mut y) = (n, m);
    let mut steps = Vec::new();
    for (d, v) in trace.iter().enumerate().rev() {
        let d = d as isize;
        // The trace for step d covers diagonals -d-1 to d+1.
        let get = |k: isize| v[(k + d + 1) as usize];
        let k = x - y;
        let previous = if k == -d || (k != d && get(k - 1) < get(k + 1)) {
            k + 1
        } else {
            k - 1
        };
        let px = get(previous);
        let py = px - previous;
        while x > px && y > py {
            steps.push(Step::Same((x - 1) as usize, (y - 1) as usize));
            x -= 1;
            y -= 1;
        }
        if d > 0 {
            if x == px {
                steps.push(Step::Added((y - 1) as usize));
            } else {
                steps.push(Step::Removed((x - 1) as usize));
            }
        }
        x = px;
        y = py;
    }
    steps.reverse();
    steps
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::Header;

    fn response(headers: &[(&str, &str)], body: &str) -> Response {
        Response {
            status: 200,
            status_text: "OK".into(),
            http_version: "HTTP/1.1".into(),
            headers: headers
                .iter()
                .map(|(name, value)| Header {
                    name: (*name).into(),
                    value: (*value).into(),
                })
                .collect(),
            body: body.into(),
            size_bytes: body.len() as u64,
            ..Response::default()
        }
    }

    fn compare(left: &Response, right: &Response) -> Comparison {
        compare_responses(left, right, Indent::TwoSpaces)
    }

    fn changes(c: &Comparison) -> Vec<(DiffKind, &str, &str, &str)> {
        c.changes
            .iter()
            .map(|x| (x.kind, x.path.as_str(), x.left.as_str(), x.right.as_str()))
            .collect()
    }

    #[test]
    fn compares_headers_by_name_whatever_their_case() {
        let left = response(
            &[
                ("Content-Type", "text/plain"),
                ("Set-Cookie", "a=1"),
                ("Set-Cookie", "b=2"),
                ("X-Old", "1"),
            ],
            "",
        );
        let right = response(
            &[
                ("content-type", "text/plain"),
                ("set-cookie", "a=1"),
                ("X-New", "2"),
            ],
            "",
        );
        let c = compare(&left, &right);
        let seen: Vec<(&str, DiffKind, &str, &str)> = c
            .headers
            .iter()
            .map(|h| (h.name.as_str(), h.kind, h.left.as_str(), h.right.as_str()))
            .collect();
        assert_eq!(
            seen,
            [
                ("content-type", DiffKind::Same, "text/plain", "text/plain"),
                ("set-cookie", DiffKind::Changed, "a=1\nb=2", "a=1"),
                ("X-New", DiffKind::Added, "", "2"),
                ("X-Old", DiffKind::Removed, "1", ""),
            ]
        );
    }

    #[test]
    fn compares_json_by_value() {
        let left = response(
            &[],
            r#"{"id":7,"name":"Ada","tags":["a","b"],"price":1,"odd key":true,"gone":null}"#,
        );
        // Other key order, other spacing, 1.0 for 1.
        let right = response(
            &[],
            r#"{ "price": 1.0, "tags": ["a", "c", "d"], "name": "Ada L", "id": 7, "odd key": false, "new": {"x": 1} }"#,
        );
        let c = compare(&left, &right);
        assert!(c.json && !c.same_body);
        use DiffKind::*;
        assert_eq!(
            changes(&c),
            [
                (Changed, "body.name", "\"Ada\"", "\"Ada L\""),
                (Changed, "body.tags[1]", "\"b\"", "\"c\""),
                (Added, "body.tags[2]", "", "\"d\""),
                (Changed, r#"body["odd key"]"#, "true", "false"),
                (Removed, "body.gone", "null", ""),
                (Added, "body.new", "", "{\"x\":1}"),
            ]
        );
        // Sorted keys make the line view line up too.
        let text: Vec<&str> = c.lines.iter().map(|l| l.text.as_str()).collect();
        assert!(
            text.iter().position(|l| l.contains("\"gone\""))
                < text.iter().position(|l| l.contains("\"id\""))
        );

        let reordered = response(&[], r#"{"b":[1,2],"a":{"y":2,"x":1}}"#);
        let again = response(&[], "{\n  \"a\": {\"x\": 1, \"y\": 2},\n  \"b\": [1, 2]\n}");
        let c = compare(&reordered, &again);
        assert!(c.same_body && c.changes.is_empty());
        assert!(c.lines.iter().all(|l| l.kind == DiffKind::Same));
    }

    #[test]
    fn matches_array_elements_by_id() {
        let left = response(
            &[],
            r#"{"items":[{"id":1,"n":"a"},{"id":2,"n":"b"},{"id":3,"n":"c"}]}"#,
        );
        let right = response(
            &[],
            r#"{"items":[{"id":4,"n":"d"},{"id":3,"n":"c"},{"id":1,"n":"A"}]}"#,
        );
        use DiffKind::*;
        assert_eq!(
            changes(&compare(&left, &right)),
            [
                (Added, "body.items[0]", "", r#"{"id":4,"n":"d"}"#),
                (Changed, "body.items[2].n", "\"a\"", "\"A\""),
                (Removed, "body.items[1]", r#"{"id":2,"n":"b"}"#, ""),
            ]
        );
        // Without a name for each element, position decides.
        let left = response(&[], r#"[{"n":1},{"n":2}]"#);
        let right = response(&[], r#"[{"n":2},{"n":1}]"#);
        assert_eq!(changes(&compare(&left, &right)).len(), 2);
    }

    #[test]
    fn diffs_text_line_by_line() {
        let left = response(&[], "one\ntwo\nthree\nfour\n");
        let right = response(&[], "zero\none\nthree\nfour\nfive");
        let c = compare(&left, &right);
        assert!(!c.json && !c.same_body && !c.rough);
        let seen: Vec<(DiffKind, Option<u32>, Option<u32>, &str)> = c
            .lines
            .iter()
            .map(|l| (l.kind, l.left, l.right, l.text.as_str()))
            .collect();
        use DiffKind::*;
        assert_eq!(
            seen,
            [
                (Added, None, Some(1), "zero"),
                (Same, Some(1), Some(2), "one"),
                (Removed, Some(2), None, "two"),
                (Same, Some(3), Some(3), "three"),
                (Same, Some(4), Some(4), "four"),
                (Added, None, Some(5), "five"),
            ]
        );
        let empty = compare(&response(&[], ""), &response(&[], "a"));
        assert_eq!(empty.lines.len(), 1);
        assert!(compare(&left, &left).same_body);
    }

    #[test]
    fn finds_the_fewest_changes_on_random_text() {
        // A small seeded generator, to need no dependency.
        let mut seed: u64 = 0x2545_f491_4f6c_dd1d;
        let mut next = |below: u64| {
            seed ^= seed << 13;
            seed ^= seed >> 7;
            seed ^= seed << 17;
            seed % below
        };
        for _ in 0..300 {
            let a: Vec<String> = (0..next(30)).map(|_| next(5).to_string()).collect();
            let b: Vec<String> = (0..next(30)).map(|_| next(5).to_string()).collect();
            let (left, right) = (a.join("\n"), b.join("\n"));
            let (lines, rough) = diff_lines(&left, &right);
            assert!(!rough);
            // Both sides come back whole and in order.
            let side = |keep: DiffKind| -> Vec<&str> {
                lines
                    .iter()
                    .filter(|l| l.kind == DiffKind::Same || l.kind == keep)
                    .map(|l| l.text.as_str())
                    .collect()
            };
            assert_eq!(side(DiffKind::Removed), a);
            assert_eq!(side(DiffKind::Added), b);
            // As few changes as the longest common subsequence allows.
            let mut lcs = vec![vec![0usize; b.len() + 1]; a.len() + 1];
            for i in (0..a.len()).rev() {
                for j in (0..b.len()).rev() {
                    lcs[i][j] = if a[i] == b[j] {
                        lcs[i + 1][j + 1] + 1
                    } else {
                        lcs[i + 1][j].max(lcs[i][j + 1])
                    };
                }
            }
            let kept = lines.iter().filter(|l| l.kind == DiffKind::Same).count();
            assert_eq!(kept, lcs[0][0]);
        }
    }

    #[test]
    fn stays_quick_on_large_unrelated_bodies() {
        let left: String = (0..60_000).map(|i| format!("left {i}\n")).collect();
        let right: String = (0..60_000).map(|i| format!("right {i}\n")).collect();
        let started = std::time::Instant::now();
        let (lines, rough) = diff_lines(&left, &right);
        assert!(rough);
        assert_eq!(lines.len(), 120_000);
        assert!(started.elapsed().as_secs() < 5, "{:?}", started.elapsed());

        // Large bodies that share most lines still get an exact answer.
        let edited = left.replacen("left 30000\n", "changed\n", 1);
        let (lines, rough) = diff_lines(&left, &edited);
        assert!(!rough);
        assert_eq!(lines.iter().filter(|l| l.kind != DiffKind::Same).count(), 2);
    }

    #[test]
    fn compares_binary_bodies_whole() {
        let mut left = response(&[], "");
        left.bytes = Some(vec![1, 2, 3]);
        let mut right = left.clone();
        assert!(compare(&left, &right).same_body);
        right.bytes = Some(vec![1, 2, 4]);
        let c = compare(&left, &right);
        assert!(!c.same_body && c.lines.is_empty() && !c.json);
    }

    #[test]
    fn counts_the_changes_it_leaves_out() {
        let left: Vec<u32> = (0..1500).collect();
        let right: Vec<u32> = (1..1501).collect();
        let c = compare(
            &response(&[], &serde_json::to_string(&left).unwrap()),
            &response(&[], &serde_json::to_string(&right).unwrap()),
        );
        assert_eq!((c.changes.len(), c.more_changes), (CHANGES, 500));
    }
}
