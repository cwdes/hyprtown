//! What the address field opens (the rules of the Agora server's browser, `browser.py`'s
//! `address()`, DECISIONS 55, kept for the native one): a web address opens as typed (https://
//! is added to a bare name like example.com, http:// to localhost and numbers), `about:blank`
//! opens, any other scheme (file:, javascript:, chrome:, data: ...) is refused with a reason,
//! and other words become a DuckDuckGo search.

pub const SEARCH_URL: &str = "https://duckduckgo.com/?q=";
pub const MAX_ADDRESS: usize = 2048;

/// `Ok(url)` to open, or `Err(why not)` in the words the address bar shows.
pub fn address(typed: &str) -> Result<String, String> {
    let text: String = typed.chars().map(|c| if c.is_control() { ' ' } else { c }).collect();
    let text = text.trim();
    if text.is_empty() {
        return Err("Type an address or words to search for.".into());
    }
    if text.len() > MAX_ADDRESS {
        return Err("That address is too long.".into());
    }
    if text.eq_ignore_ascii_case("about:blank") {
        return Ok("about:blank".into());
    }
    if let Some(scheme) = scheme_of(text) {
        if !is_host_port(text) {
            let lower = scheme.to_ascii_lowercase();
            if lower == "http" || lower == "https" {
                return if allowed(text) { Ok(text.to_string()) } else { Err("That web address has no site in it.".into()) };
            }
            return Err(format!("Only web addresses (http and https) open here, so “{scheme}:” addresses are refused."));
        }
    }
    if !text.contains(' ') {
        let host = text.split(['/', '?', '#']).next().unwrap_or("");
        let name = match host.rsplit_once(':') {
            Some((name, port)) if !port.is_empty() && port.len() <= 5 && port.bytes().all(|b| b.is_ascii_digit()) => name,
            _ => host,
        };
        let local = name.eq_ignore_ascii_case("localhost") || is_ipv4(name) || name.starts_with('[');
        if local || is_domain(name) {
            let url = format!("{}{}", if local { "http://" } else { "https://" }, text);
            if allowed(&url) {
                return Ok(url);
            }
        }
    }
    Ok(format!("{SEARCH_URL}{}", quote_plus(text)))
}

/// Whether a page may be opened at the top level by the game: http or https with a host, or about:blank.
pub fn allowed(url: &str) -> bool {
    if url.len() > MAX_ADDRESS || url.chars().any(|c| c.is_control()) {
        return false;
    }
    if url == "about:blank" {
        return true;
    }
    let Some(scheme) = scheme_of(url) else { return false };
    let scheme = scheme.to_ascii_lowercase();
    if scheme != "http" && scheme != "https" {
        return false;
    }
    let rest = &url[scheme.len() + 1..];
    let Some(rest) = rest.strip_prefix("//") else { return false };
    let authority = rest.split(['/', '?', '#']).next().unwrap_or("");
    let host = authority.rsplit_once('@').map(|(_, h)| h).unwrap_or(authority);
    let host = if host.starts_with('[') { host } else { host.rsplit_once(':').map(|(h, _)| h).unwrap_or(host) };
    !host.is_empty()
}

fn scheme_of(text: &str) -> Option<&str> {
    let colon = text.find(':')?;
    let scheme = &text[..colon];
    let mut chars = scheme.chars();
    let first = chars.next()?;
    if !first.is_ascii_alphabetic() {
        return None;
    }
    if chars.all(|c| c.is_ascii_alphanumeric() || c == '+' || c == '.' || c == '-') { Some(scheme) } else { None }
}

/// `name:1234` followed by nothing or a path: a host and port, not a scheme.
fn is_host_port(text: &str) -> bool {
    let Some(colon) = text.find(':') else { return false };
    let host = &text[..colon];
    if host.is_empty() || !host.chars().all(|c| c.is_ascii_alphanumeric() || c == '.' || c == '-') {
        return false;
    }
    let rest = &text[colon + 1..];
    let digits = rest.chars().take_while(|c| c.is_ascii_digit()).count();
    (1..=5).contains(&digits) && rest[digits..].chars().next().is_none_or(|c| matches!(c, '/' | '?' | '#'))
}

fn is_ipv4(name: &str) -> bool {
    let parts: Vec<&str> = name.split('.').collect();
    parts.len() == 4 && parts.iter().all(|p| (1..=3).contains(&p.len()) && p.bytes().all(|b| b.is_ascii_digit()))
}

fn is_domain(name: &str) -> bool {
    let labels: Vec<&str> = name.split('.').collect();
    if labels.len() < 2 {
        return false;
    }
    let (tld, rest) = labels.split_last().unwrap();
    let tld_ok = ((2..=63).contains(&tld.len()) && tld.chars().all(|c| c.is_ascii_alphabetic()))
        || (tld.len() > 4 && tld.len() <= 63 && tld[..4].eq_ignore_ascii_case("xn--") && tld[4..].chars().all(|c| c.is_ascii_alphanumeric() || c == '-'));
    tld_ok
        && rest.iter().all(|l| {
            !l.is_empty()
                && l.len() <= 63
                && l.chars().all(|c| c.is_ascii_alphanumeric() || c == '-')
                && !l.starts_with('-')
                && !l.ends_with('-')
        })
}

fn quote_plus(text: &str) -> String {
    let mut out = String::new();
    for b in text.bytes() {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'_' | b'.' | b'-' | b'~' => out.push(b as char),
            b' ' => out.push('+'),
            _ => out.push_str(&format!("%{b:02X}")),
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn web_addresses_open_as_typed_or_with_a_scheme_added() {
        assert_eq!(address("https://www.youtube.com/watch?v=x").unwrap(), "https://www.youtube.com/watch?v=x");
        assert_eq!(address("example.com").unwrap(), "https://example.com");
        assert_eq!(address("  example.com/path?q=1 ").unwrap(), "https://example.com/path?q=1");
        assert_eq!(address("localhost:8000").unwrap(), "http://localhost:8000");
        assert_eq!(address("192.168.1.2/admin").unwrap(), "http://192.168.1.2/admin");
        assert_eq!(address("about:blank").unwrap(), "about:blank");
        assert_eq!(address("HTTP://Example.com").unwrap(), "HTTP://Example.com");
    }

    #[test]
    fn other_schemes_are_refused_with_a_reason() {
        for typed in ["file:///etc/passwd", "javascript:alert(1)", "chrome://settings", "data:text/html,hi", "devtools://x"] {
            let why = address(typed).unwrap_err();
            assert!(why.contains("Only web addresses"), "{typed}: {why}");
        }
        assert!(address("https://").is_err());
        assert!(address("").is_err());
        assert!(address(&"a".repeat(3000)).is_err());
    }

    #[test]
    fn words_search() {
        assert_eq!(address("lofi hip hop").unwrap(), "https://duckduckgo.com/?q=lofi+hip+hop");
        assert_eq!(address("rust").unwrap(), "https://duckduckgo.com/?q=rust");
        assert_eq!(address("c++ & godot").unwrap(), "https://duckduckgo.com/?q=c%2B%2B+%26+godot");
        assert_eq!(address("what is 2:30").unwrap(), "https://duckduckgo.com/?q=what+is+2%3A30");
    }

    #[test]
    fn allowed_needs_a_web_page_with_a_host() {
        assert!(allowed("https://a.b/c"));
        assert!(allowed("http://localhost:3000/"));
        assert!(allowed("https://user@host.example/"));
        assert!(allowed("http://[::1]:8080/"));
        assert!(!allowed("https:///nohost"));
        assert!(!allowed("file:///x"));
        assert!(!allowed("https://a.b/\u{7}"));
    }
}
