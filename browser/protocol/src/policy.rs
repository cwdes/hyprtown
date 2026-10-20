//! Which profile may load what (DECISIONS 100, 123, 205). Three kinds of profile share the one host:
//!
//! - **The owner's** (`owner`, and any other name that isn't an agent's): the owner's own web, as
//!   any browser. It never loads anything from the Agora server's port, where the agent pages are
//!   served (what a contractor made never loads into the owner's browser), whatever host name a
//!   page uses to reach it.
//! - **An agent screen's** (`agents`, or `agents-<name>`): only the agent pages, from the one
//!   origin and path the game named at start (`http://127.0.0.1:<port>/screen/`, the Agora
//!   server on this computer), and `about:blank`. Nothing else: no other site, no other local
//!   server, no data:, blob: or file: page. Until the game names the pages, it loads nothing.
//! - **A project's live preview** (`preview-<project id>`, DECISIONS 205): only that project's preview,
//!   `http://<project id>-<16 hex>.preview.localhost:<the same port>/…`, the Agora server serving the
//!   project's built site under a host name of its own (an origin apart from the agent pages' and from
//!   every other project's), the `data:` and `blob:` URLs its own scripts make, and `about:blank`.
//!   Nothing else: no other site, no other project's preview, no agent page, no WebSocket. Its scripts
//!   run (a site needs them); like an agent screen it keeps nothing, downloads nothing and opens no
//!   file chooser or new window (the host's `confined`).
//!
//! Pure functions, unit-tested here; the host applies them to every request a page makes (the
//! profile's own request handler) and to every top-level navigation.

/// The agent screens' profile (a folder beside `owner` under the profiles' root).
pub const AGENTS: &str = "agents";

/// Whether `profile` is an agent screen's (never the owner's).
pub fn is_agent_profile(profile: &str) -> bool {
    profile == AGENTS || profile.strip_prefix("agents-").is_some_and(|rest| !rest.is_empty())
}

/// The project a preview profile (`preview-<project id>`) shows, if `profile` is one.
pub fn preview_project(profile: &str) -> Option<&str> {
    let id = profile.strip_prefix("preview-")?;
    let mut bytes = id.bytes();
    let first_ok = bytes.next().is_some_and(|b| b.is_ascii_lowercase());
    let rest_ok = bytes.all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-');
    (first_ok && rest_ok && (2..=41).contains(&id.len())).then_some(id)
}

/// Whether `profile` is confined as the agent screens are (nothing kept, no downloads, no file
/// chooser, no new window): an agent screen's or a project preview's.
pub fn confined(profile: &str) -> bool {
    is_agent_profile(profile) || preview_project(profile).is_some()
}

/// A URL's parts as far as these rules need them: scheme, host (lowercased, brackets kept for
/// IPv6), port (the scheme's default when absent) and path (from its first `/`, without the
/// query or fragment).
#[derive(Debug, PartialEq, Eq)]
struct Parts {
    scheme: String,
    host: String,
    port: u16,
    path: String,
}

fn parts(url: &str) -> Option<Parts> {
    if url.chars().any(|c| c.is_control() || c == '\\') {
        return None;
    }
    let (scheme, rest) = url.split_once("://")?;
    let scheme = scheme.to_ascii_lowercase();
    let default_port = match scheme.as_str() {
        "http" | "ws" => 80,
        "https" | "wss" => 443,
        _ => return None,
    };
    let end = rest.find(['/', '?', '#']).unwrap_or(rest.len());
    let (authority, tail) = rest.split_at(end);
    // user:password@ never names the host.
    let authority = authority.rsplit_once('@').map(|(_, h)| h).unwrap_or(authority);
    let (host, port) = if let Some(after) = authority.strip_prefix('[') {
        let (inside, after) = after.split_once(']')?;
        let port = if after.is_empty() || after == ":" { default_port } else { after.strip_prefix(':')?.parse().ok()? };
        (format!("[{}]", inside.to_ascii_lowercase()), port)
    } else {
        match authority.rsplit_once(':') {
            Some((h, p)) if !p.is_empty() => (h.to_ascii_lowercase(), p.parse().ok()?),
            Some((h, _)) => (h.to_ascii_lowercase(), default_port),
            None => (authority.to_ascii_lowercase(), default_port),
        }
    };
    if host.is_empty() {
        return None;
    }
    let path = tail.split(['?', '#']).next().unwrap_or("");
    let path = if path.is_empty() { "/".to_string() } else { path.to_string() };
    Some(Parts { scheme, host, port, path })
}

/// Whether `host` is this computer (any spelling a page could use to reach a local server).
fn loopback(host: &str) -> bool {
    host == "localhost"
        || host.ends_with(".localhost")
        || host == "[::1]"
        || host == "0.0.0.0"
        || host == "[::]"
        || host.starts_with("[::ffff:127.")
        || host.starts_with("[::ffff:7f")
        || host.split('.').next().is_some_and(|first| first == "127")
        || host.parse::<u32>().is_ok_and(|n| n >> 24 == 127)
        || host.starts_with("0x7f")
}

/// The agent pages' prefix as the game gives it at start: exactly `http://127.0.0.1:<port>/screen/`
/// (the Agora server on this computer). Anything else is not accepted, and then the agent
/// profile loads nothing.
pub fn agent_pages_ok(prefix: &str) -> bool {
    let Some(rest) = prefix.strip_prefix("http://127.0.0.1:") else { return false };
    let Some(port) = rest.strip_suffix("/screen/") else { return false };
    !port.is_empty() && port.len() <= 5 && port.bytes().all(|b| b.is_ascii_digit()) && port.parse::<u16>().is_ok_and(|p| p > 0)
}

fn pages_port(prefix: &str) -> Option<u16> {
    if !agent_pages_ok(prefix) {
        return None;
    }
    prefix.strip_prefix("http://127.0.0.1:")?.strip_suffix("/screen/")?.parse().ok()
}

/// Whether a page of `profile` may load `url` (a navigation or any resource), given the agent
/// pages' `prefix` ("" when the game named none).
pub fn may_load(profile: &str, url: &str, prefix: &str) -> bool {
    if is_agent_profile(profile) {
        agent_may_load(url, prefix)
    } else if let Some(project) = preview_project(profile) {
        preview_may_load(project, url, prefix)
    } else if profile.starts_with("preview-") {
        false // a preview profile with a name that isn't a project's loads nothing
    } else {
        !is_agent_page(url, prefix)
    }
}

/// An agent screen loads only the agent pages (and the blank page).
pub fn agent_may_load(url: &str, prefix: &str) -> bool {
    if url == "about:blank" {
        return true;
    }
    let Some(port) = pages_port(prefix) else { return false };
    let Some(p) = parts(url) else { return false };
    p.scheme == "http" && p.host == "127.0.0.1" && p.port == port && p.path.starts_with("/screen/")
        && !p.path.contains("/../") && !p.path.contains("/./")
}

/// A project's preview loads only its own origin, `http://<project>-<16 hex>.preview.localhost:<port>`
/// at the agent pages' port (the Agora server), what its own scripts make of it (`blob:` of that
/// origin, `data:`), and the blank page. Not https, not ws: the server answers a preview's host
/// name only with its files.
pub fn preview_may_load(project: &str, url: &str, prefix: &str) -> bool {
    if url == "about:blank" || url.starts_with("data:") {
        return true;
    }
    let Some(port) = pages_port(prefix) else { return false };
    let target = url.strip_prefix("blob:").unwrap_or(url);
    let Some(p) = parts(target) else { return false };
    let Some(label) = p.host.strip_suffix(".preview.localhost") else { return false };
    let Some((id, key)) = label.rsplit_once('-') else { return false };
    p.scheme == "http" && p.port == port && id == project && key.len() == 16
        && key.bytes().all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
}

/// Whether `url` reaches the Agora server that serves the agent pages, however it is spelled (any
/// loopback name, its port, any path, http or ws): what the owner's profile never loads. The
/// owner's browser has no business at that port at all (it is the world's own connection).
pub fn is_agent_page(url: &str, prefix: &str) -> bool {
    let Some(port) = pages_port(prefix) else { return false };
    let Some(p) = parts(url) else { return false };
    loopback(&p.host) && p.port == port
}

#[cfg(test)]
mod tests {
    use super::*;

    const PAGES: &str = "http://127.0.0.1:8765/screen/";

    #[test]
    fn agent_profiles_are_named_so() {
        assert!(is_agent_profile("agents"));
        assert!(is_agent_profile("agents-builder"));
        assert!(!is_agent_profile("owner"));
        assert!(!is_agent_profile("agents-"));
        assert!(!is_agent_profile("agentsx"));
        assert!(!is_agent_profile(""));
    }

    #[test]
    fn the_pages_prefix_is_the_local_server_only() {
        assert!(agent_pages_ok(PAGES));
        assert!(agent_pages_ok("http://127.0.0.1:1/screen/"));
        for bad in ["", "http://127.0.0.1:0/screen/", "http://127.0.0.1:99999/screen/", "https://127.0.0.1:8765/screen/",
            "http://localhost:8765/screen/", "http://example.com:8765/screen/", "http://127.0.0.1:8765/", "http://127.0.0.1:8765/screen",
            "http://127.0.0.1:/screen/", "http://127.0.0.1:87a5/screen/", "http://127.0.0.1:8765/screen/x/"] {
            assert!(!agent_pages_ok(bad), "{bad}");
        }
    }

    #[test]
    fn an_agent_screen_loads_only_the_agent_pages() {
        assert!(may_load("agents", "http://127.0.0.1:8765/screen/k3y/run/run_ab12", PAGES));
        assert!(may_load("agents", "http://127.0.0.1:8765/screen/k3y/run/run_ab12/picture/review/after-1.jpg", PAGES));
        assert!(may_load("agents", "about:blank", PAGES));
        for url in ["https://duckduckgo.com/", "http://127.0.0.1:8766/screen/k3y/none", "http://127.0.0.1:8765/other",
            "http://localhost:8765/screen/k3y/none", "http://127.0.0.1:8765/screen/../sidecar.token", "data:text/html,hi",
            "blob:http://127.0.0.1:8765/x", "file:///etc/passwd", "javascript:alert(1)", "chrome://settings",
            "ws://127.0.0.1:8765/screen/k3y", "http://evil@127.0.0.1:8765.evil.com/screen/", "http://127.0.0.1:8765@evil.com/screen/",
            "about:srcdoc", ""] {
            assert!(!may_load("agents", url, PAGES), "{url}");
        }
        // With no pages named, nothing but the blank page.
        assert!(!may_load("agents", "http://127.0.0.1:8765/screen/k3y/none", ""));
        assert!(may_load("agents", "about:blank", ""));
    }

    #[test]
    fn the_owner_never_loads_the_agent_pages() {
        assert!(may_load("owner", "https://duckduckgo.com/", PAGES));
        assert!(may_load("owner", "http://127.0.0.1:3000/screen/", PAGES));
        assert!(!may_load("owner", "http://127.0.0.1:8765/", PAGES));
        assert!(may_load("owner", "http://localhost:5173/", PAGES));
        for url in ["http://127.0.0.1:8765/screen/k3y/run/run_ab12", "http://localhost:8765/screen/k3y/none",
            "http://LOCALHOST:8765/Screen/k3y", "http://[::1]:8765/screen/x", "http://0.0.0.0:8765/screen/x",
            "http://127.1.2.3:8765/screen/x", "http://2130706433:8765/screen/x", "http://0x7f000001:8765/screen/x",
            "http://u:p@127.0.0.1:8765/screen/x", "ws://127.0.0.1:8765/screen/x", "http://a.localhost:8765/screen/x",
            "http://127.0.0.1:8765/%73creen/x", "http://127.0.0.1:8765//screen/x", "http://[::ffff:127.0.0.1]:8765/screen/x"] {
            assert!(!may_load("owner", url, PAGES), "{url}");
        }
        // No pages named: nothing to keep from the owner.
        assert!(may_load("owner", "http://127.0.0.1:8765/screen/x", ""));
    }

    #[test]
    fn a_preview_loads_only_its_own_project_s_preview() {
        const SITE: &str = "http://rain-map-0123456789abcdef.preview.localhost:8765";
        assert_eq!(preview_project("preview-rain-map"), Some("rain-map"));
        for bad in ["preview-", "preview-x", "preview-Rain", "preview-9map", "owner", "agents"] {
            assert_eq!(preview_project(bad), None, "{bad}");
        }
        assert!(confined("preview-rain-map") && confined("agents") && !confined("owner"));
        for url in [format!("{SITE}/"), format!("{SITE}/assets/index.js?v=1"), format!("blob:{SITE}/4f1c"),
            "data:image/png;base64,AAAA".to_string(), "about:blank".to_string()] {
            assert!(may_load("preview-rain-map", &url, PAGES), "{url}");
        }
        for url in ["https://rain-map-0123456789abcdef.preview.localhost:8765/", "ws://rain-map-0123456789abcdef.preview.localhost:8765/",
            "http://rain-map-0123456789abcdef.preview.localhost:8766/", "http://other-0123456789abcdef.preview.localhost:8765/",
            "http://rain-map-0123456789abcdeg.preview.localhost:8765/", "http://rain-map-0123.preview.localhost:8765/",
            "http://rain-map-0123456789abcdef.preview.localhost.evil.com:8765/", "http://127.0.0.1:8765/screen/k3y/none",
            "http://localhost:8765/", "https://tiles.example.com/0/0/0.pbf", "blob:https://evil.com/x", "file:///etc/passwd",
            "http://rain-map-0123456789abcdef.preview.localhost@evil.com:8765/"] {
            assert!(!may_load("preview-rain-map", url, PAGES), "{url}");
        }
        // Another project's profile, a malformed one, the owner's and the agents' never load it.
        for profile in ["preview-other", "preview-X", "owner", "agents"] {
            assert!(!may_load(profile, &format!("{SITE}/"), PAGES), "{profile}");
        }
        // With no pages named (no port), a preview loads nothing but the blank page.
        assert!(!may_load("preview-rain-map", &format!("{SITE}/"), ""));
    }

    #[test]
    fn urls_split_as_chromium_writes_them() {
        assert_eq!(parts("http://127.0.0.1:8765/screen/a?b#c"), Some(Parts { scheme: "http".into(), host: "127.0.0.1".into(), port: 8765, path: "/screen/a".into() }));
        assert_eq!(parts("https://Example.com").map(|p| (p.host, p.port, p.path)), Some(("example.com".into(), 443, "/".into())));
        assert_eq!(parts("http://[::1]:80/x").map(|p| (p.host, p.port)), Some(("[::1]".into(), 80)));
        assert_eq!(parts("http://h:99999/"), None);
        assert_eq!(parts("about:blank"), None);
    }
}
