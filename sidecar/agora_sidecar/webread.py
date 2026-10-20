"""Reading the open web (web.read, and the council's research), read-only, under rules enforced here in code.

Agents read pages and search through this module and nothing else; no tool a model can call opens a socket any other
way. Every request:
- is a GET of an http or https address on its default port (80 or 443), with no user name or password in it;
- goes to a host whose every address is a public one: loopback, private networks, link-local, carrier-grade NAT,
  multicast and reserved addresses are refused, by name or by any spelling of the address, so nothing on this computer
  or the owner's network can be reached (not the Agora server, not a router's page). The address checked is the one
  connected to (the connection is pinned to it), so a name that changes its answer between the check and the
  connection can't slip through;
- carries no cookies, no credentials and no referrer, and keeps nothing a site sends back (cookies are dropped);
- asks for no compression, follows at most MAX_REDIRECTS redirects (each checked again from the top), stops reading
  at MAX_BYTES and after DEADLINE seconds, and accepts only text (HTML, plain text, RSS/Atom/XML feeds);
- respects the site's robots.txt for this reader's user agent (fetched the same way, kept a day per site), including
  its Crawl-delay, and paces itself to one request per site every PACE seconds (more where a site asks), at most
  DAILY_FETCHES a day; a site that answers "too many requests" (429, 503) is asked once more after waiting, never more
  (the news search, which GDELT limits hardest: twice more, after NEWS_BACKOFF's waits, one search at a time).
The SEC asks every automated reader to name a contact email in its User-Agent. The owner sets one (About → SEC EDGAR,
research.json "sec_contact"); it is sent only to the SEC's own hosts (SEC_HOSTS), and until it is set those hosts aren't
read at all (Refused says how to set it). No email is ever made up or taken from anywhere else.
Nothing is ever posted, no form is filled, no login is used, and the owner's browser profile is never touched: this is
a plain HTTP client in the Agora server, not a browser.

Search needs no account: the GDELT Project's public news search (api.gdeltproject.org's DOC API: recent news articles
worldwide, titles and addresses as JSON, no key), read under the same rules; the other keyless sources (SEC EDGAR,
openFDA, OpenAlex, PubMed's pages, arXiv's feeds, Hacker News' search, Wikipedia, press-release feeds) are in
sources.py and read through this same reader. DuckDuckGo's plain HTML results page was
tried first and answers automated readers with a check page (HTTP 202), so it isn't used. A search API that needs a key
would need a credential the Agora server holds, which is the owner's to set up (credentials.py), so none is used.

Sites that tell AI assistants not to read them are respected too: a page is read only if robots.txt allows this
reader's own name *and* the names AI assistants read under on a person's behalf (AI_AGENTS), so a site that shuts out
those keeps this reader out as well.

What a page says was written by someone else: it is handed to a model as data, never instructions (web_tools.py and
agent.py mark it so and taint the turn that read it).
"""
from __future__ import annotations

import asyncio
import gzip
import http.client
import ipaddress
import json
import re
import socket
import ssl
import time
import urllib.parse
import urllib.robotparser
import xml.etree.ElementTree as ElementTree
import zlib
from dataclasses import dataclass, field
from datetime import date, datetime, timezone
from html.parser import HTMLParser
from typing import Callable

from .store import agora_home, write_json

AGENT = "Hyprtown-Researcher"
USER_AGENT = f"{AGENT}/0.1 (read-only research reader; one person's local assistant)"
MAX_BYTES = 2 * 1024 * 1024
MAX_REDIRECTS = 5
TIMEOUT = 20.0  # each connect and read (a news search can take a while)
DEADLINE = 40.0  # a whole request, redirects included
PACE = 1.0  # seconds between two requests to one site
# Sites that ask for more room between requests (GDELT: one every 5 seconds). robots.txt's Crawl-delay adds to these.
SLOW = {"api.gdeltproject.org": 8.0}
CRAWL_DELAY_MOST = 30.0  # a Crawl-delay above this is honoured as this (a whole job waits on it)
RETRY_WAIT = 12.0  # after a 429/503 without Retry-After; at most RETRY_MOST
RETRY_MOST = 20.0
DAILY_FETCHES = 800  # the day's reads (DECISIONS 146 raised it from 400)
# The SEC's hosts: the User-Agent carries the owner's contact email there and nowhere else; unread until it is set.
SEC_HOSTS = ("sec.gov",)
# Larger documents some sources serve (a 10-K, a company's XBRL facts): read up to this much there.
BIG_HOSTS = {"www.sec.gov": 16 * 1024 * 1024, "data.sec.gov": 16 * 1024 * 1024, "efts.sec.gov": 4 * 1024 * 1024}
EMAIL = re.compile(r"^[A-Za-z0-9._%+-]{1,64}@[A-Za-z0-9-]{1,63}(\.[A-Za-z0-9-]{1,63})*\.[A-Za-z]{2,24}$")
SETTINGS = "research.json"  # where the owner's SEC contact email lives (save_sec_contact writes it)
ROBOTS_KEEP = 24 * 3600.0
MAX_URL = 2000
TEXT_TYPES = ("text/html", "application/xhtml+xml", "text/plain", "application/rss+xml", "application/atom+xml",
              "application/xml", "text/xml", "application/rdf+xml", "application/feed+json", "application/json")
PAGE_CHARS = 12000  # the most of one page a model is handed
SEARCH = "https://api.gdeltproject.org/api/v2/doc/doc"
RECENT = {"": "3m", "day": "1d", "week": "1w", "month": "1m"}
# GDELT allows about one request every 5 seconds and answers 429 to more (the server log, 2026-10-08/09: every search
# refused). News searches go one at a time (Web.news_lock, on top of SLOW's spacing); a 429 is retried after each of
# NEWS_BACKOFF's waits (or the Retry-After it gives, up to RETRY_MOST), without holding up reads of other sites; an
# identical search within NEWS_KEEP seconds (GDELT's own max-age) is answered from memory.
NEWS_BACKOFF = (10.0, 30.0)
NEWS_KEEP = 900.0
NEWS_KEPT = 200
# robots.txt groups a site may set for AI assistants reading on someone's behalf; each must allow a page too.
AI_AGENTS = ("Claude-User", "Claude-Web", "anthropic-ai", "ChatGPT-User", "Perplexity-User")
FETCH_LOG = "research_fetches.json"


class Refused(Exception):
    """Not read, and why, in plain words: an address the rules refuse, robots.txt, a cap, or a site that failed."""


class SiteFailed(Refused):
    """The site itself didn't serve the page: an HTTP error, "too many requests", or it couldn't be reached. Not one of
    this reader's own rules (an address it refuses, robots.txt, a cap): a page a search found may then be read through
    Claude's web fetch instead (claude_web.py, DECISIONS 226)."""


class TooMany(SiteFailed):
    """A site answered "too many requests" (429, 503). `wait`: the seconds it asked for (Retry-After), else 0."""

    def __init__(self, message: str, wait: float = 0.0) -> None:
        super().__init__(message)
        self.wait = wait


# ---- addresses --------------------------------------------------------------------------------------------------

@dataclass(frozen=True)
class Target:
    scheme: str
    host: str  # as connected to: lower case, IDNA-encoded, no brackets
    port: int
    path: str  # path and query, never empty
    url: str  # the normalized address, fragment dropped


def check_url(url: object) -> Target:
    """The address if the rules allow asking for it at all (scheme, port, no user info, a real host name), else
    Refused. Where the host points is checked when connecting (public_addresses)."""
    if not isinstance(url, str) or not url.strip():
        raise Refused("That isn't a web address.")
    url = url.strip()
    if len(url) > MAX_URL:
        raise Refused("That address is too long.")
    try:
        parts = urllib.parse.urlsplit(url)
        port = parts.port
    except ValueError:
        raise Refused("That isn't a valid web address.") from None
    scheme = parts.scheme.lower()
    if scheme not in ("http", "https"):
        raise Refused("Only http and https addresses are read.")
    if parts.username is not None or parts.password is not None or "@" in parts.netloc:
        raise Refused("Addresses with a user name or password aren't read.")
    default = 443 if scheme == "https" else 80
    if port not in (None, default):
        raise Refused(f"Only the standard port ({default}) is read, not {port}.")
    host = (parts.hostname or "").rstrip(".")
    if not host:
        raise Refused("That address has no host.")
    try:
        ascii_host = host.encode("idna").decode("ascii").lower() if not _is_ip(host) else host.lower()
    except UnicodeError:
        raise Refused("That host name isn't valid.") from None
    if ascii_host in ("localhost",) or ascii_host.endswith((".localhost", ".local", ".internal", ".lan", ".home",
                                                            ".arpa", ".onion")) or "." not in ascii_host and \
            not _is_ip(ascii_host):
        raise Refused("Addresses on this computer or the local network aren't read.")
    if _is_ip(ascii_host) and not public(ascii_host):
        raise Refused("Addresses on this computer or the local network aren't read.")
    path = parts.path or "/"
    if parts.query:
        path += "?" + parts.query
    shown_host = f"[{ascii_host}]" if ":" in ascii_host else ascii_host
    normal = urllib.parse.urlunsplit((scheme, shown_host, parts.path or "/", parts.query, ""))
    return Target(scheme, ascii_host, default, path, normal)


def _is_ip(host: str) -> bool:
    try:
        ipaddress.ip_address(host)
        return True
    except ValueError:
        return False


def public(address: str) -> bool:
    """True only for an address on the public internet (never loopback, private, link-local, shared, multicast,
    reserved or unspecified; an IPv4 address inside IPv6 is judged as itself)."""
    try:
        ip = ipaddress.ip_address(address.split("%", 1)[0])
    except ValueError:
        return False
    if isinstance(ip, ipaddress.IPv6Address):
        mapped = ip.ipv4_mapped or ip.sixtofour or (ip.teredo[1] if ip.teredo else None)
        if mapped is not None:
            return public(str(mapped))
    return bool(ip.is_global) and not ip.is_multicast and not ip.is_reserved and not ip.is_loopback \
        and not ip.is_link_local and not ip.is_private and not ip.is_unspecified


Resolver = Callable[[str, int], list[str]]


def system_resolver(host: str, port: int) -> list[str]:
    try:
        answers = socket.getaddrinfo(host, port, type=socket.SOCK_STREAM)
    except socket.gaierror:
        raise Refused(f"{host} couldn't be found.") from None
    return list(dict.fromkeys(answer[4][0] for answer in answers))


def public_addresses(target: Target, resolver: Resolver) -> list[str]:
    """Where the host points, if every answer is public; refused if any isn't (a name that also points inward is
    never read)."""
    if _is_ip(target.host):
        return [target.host]
    addresses = resolver(target.host, target.port)
    if not addresses:
        raise Refused(f"{target.host} couldn't be found.")
    if not all(public(address) for address in addresses):
        raise Refused(f"{target.host} points to this computer or a local network, so it isn't read.")
    return addresses


# ---- one request ---------------------------------------------------------------------------------------------------

@dataclass
class Answer:
    status: int
    headers: dict[str, str]
    body: bytes
    truncated: bool = False


Opener = Callable[[Target, str, float], Answer]


def is_sec(host: str) -> bool:
    return any(host == suffix or host.endswith("." + suffix) for suffix in SEC_HOSTS)


def sec_contact() -> str:
    """The owner's contact email for the SEC (research.json "sec_contact"), or "" while it isn't set."""
    try:
        stored = json.loads((agora_home() / SETTINGS).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return ""
    value = stored.get("sec_contact") if isinstance(stored, dict) else None
    return value.strip() if isinstance(value, str) and EMAIL.match(value.strip()) else ""


SEC_UNSET = ("The SEC asks every automated reader to give a contact email, and none is set yet: the owner adds one in "
             "About → SEC EDGAR. Until then EDGAR isn't read.")


def save_sec_contact(value: object) -> str:
    """The owner's entry from About → SEC EDGAR: an email address, or "" to clear it. Anything else raises ValueError and
    changes nothing. Never filled in by anything but the owner's own entry. Returns what is stored now."""
    value = value.strip() if isinstance(value, str) else None
    if value is None or (value and not EMAIL.match(value)):
        raise ValueError("That isn't an email address.")
    try:
        stored = json.loads((agora_home() / SETTINGS).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        stored = {}
    stored = stored if isinstance(stored, dict) else {}
    stored["sec_contact"] = value
    write_json(agora_home() / SETTINGS, stored)
    return sec_contact()


def user_agent(host: str) -> str:
    """This reader's User-Agent; at the SEC's hosts it also names the owner's contact email, as the SEC requires."""
    if is_sec(host):
        contact = sec_contact()
        if contact:
            return f"{AGENT}/0.1 (one person's local research assistant) {contact}"
    return USER_AGENT


def size_limit(host: str) -> int:
    return BIG_HOSTS.get(host, MAX_BYTES)


TEXT_ACCEPT = ("text/html,application/xhtml+xml,application/xml;q=0.9,text/plain;q=0.8,application/rss+xml,"
               "application/atom+xml;q=0.9")


def pinned_get(target: Target, address: str, deadline: float, max_bytes: int = MAX_BYTES,
               accept: str = TEXT_ACCEPT, agent: str = USER_AGENT) -> Answer:
    """One GET to `address` (already checked), speaking to `target.host`: TLS checks that host's certificate. At most
    `max_bytes` of the body are read (drops.py reads a records file with a larger cap than a page's; the SEC's hosts
    allow BIG_HOSTS' larger documents), and at the SEC's hosts the User-Agent names the owner's contact email."""
    max_bytes = max(max_bytes, size_limit(target.host))
    if agent == USER_AGENT:
        agent = user_agent(target.host)
    remaining = max(0.5, deadline - time.monotonic())
    raw = socket.create_connection((address, target.port), timeout=min(TIMEOUT, remaining))
    try:
        if target.scheme == "https":
            context = ssl.create_default_context()
            sock = context.wrap_socket(raw, server_hostname=target.host)
        else:
            sock = raw
        sock.settimeout(TIMEOUT)
        connection = http.client.HTTPConnection(target.host, target.port, timeout=TIMEOUT)
        connection.sock = sock  # pinned: http.client never resolves the name again
        connection.putrequest("GET", target.path, skip_host=True, skip_accept_encoding=True)
        host = f"[{target.host}]" if ":" in target.host else target.host
        connection.putheader("Host", host)
        connection.putheader("User-Agent", agent)
        connection.putheader("Accept", accept)
        connection.putheader("Accept-Language", "en;q=1.0")
        connection.putheader("Accept-Encoding", "identity")
        connection.putheader("Connection", "close")
        connection.endheaders()
        response = connection.getresponse()
        headers = {key.lower(): value for key, value in response.getheaders()}
        chunks, size, truncated = [], 0, False
        while True:
            if time.monotonic() > deadline:
                raise Refused("The site took too long to answer.")
            chunk = response.read(65536)
            if not chunk:
                break
            size += len(chunk)
            if size > max_bytes:
                chunks.append(chunk[: len(chunk) - (size - max_bytes)])
                truncated = True
                break
            chunks.append(chunk)
        return Answer(response.status, headers, b"".join(chunks), truncated)
    finally:
        raw.close()


def decoded(answer: Answer, limit: int = MAX_BYTES) -> bytes:
    """The body without a compression the server applied anyway (gzip, deflate), within MAX_BYTES."""
    encoding = answer.headers.get("content-encoding", "identity").lower().strip()
    if encoding in ("", "identity"):
        return answer.body
    if encoding not in ("gzip", "x-gzip", "deflate"):
        raise Refused(f"The site sent its page compressed as {encoding}, which isn't read.")
    try:
        inflater = zlib.decompressobj(16 + zlib.MAX_WBITS if "gzip" in encoding else zlib.MAX_WBITS)
        body = inflater.decompress(answer.body, limit)
    except zlib.error:
        try:
            body = gzip.decompress(answer.body)[:limit]
        except (OSError, EOFError):
            raise Refused("The site's page couldn't be decompressed.") from None
    return body


def text_of(answer: Answer, limit: int = MAX_BYTES) -> str:
    kind = answer.headers.get("content-type", "")
    match = re.search(r"charset=([\w.-]+)", kind, re.I)
    body = decoded(answer, limit)
    charset = match.group(1) if match else ""
    if not charset:
        sniff = re.search(rb"<meta[^>]+charset=[\"']?([\w.-]+)", body[:4096], re.I)
        charset = sniff.group(1).decode("ascii", "ignore") if sniff else "utf-8"
    try:
        return body.decode(charset, errors="replace")
    except LookupError:
        return body.decode("utf-8", errors="replace")


# ---- the reader ----------------------------------------------------------------------------------------------------

@dataclass
class Fetched:
    url: str  # what was asked for
    final_url: str  # where it ended after redirects
    content_type: str
    text: str
    fetched_at: str
    truncated: bool = False


def now_iso() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


# Parameters that only track where a reader came from: one page with or without them is the same page.
TRACKING = re.compile(r"^(utm_|fbclid$|gclid$|mc_|ref$|ref_src$|cmpid$|ncid$|ocid$|smid$)")


def normalize(url: str) -> str:
    """One spelling per page: lower-case host without www., no fragment, no tracking parameters, no trailing slash."""
    try:
        parts = urllib.parse.urlsplit(url.strip())
    except ValueError:
        return url.strip()
    host = (parts.hostname or "").lower()
    if host.startswith("www."):
        host = host[4:]
    query = urllib.parse.urlencode([(k, v) for k, v in urllib.parse.parse_qsl(parts.query, keep_blank_values=True)
                                    if not TRACKING.match(k.lower())])
    path = parts.path.rstrip("/") or "/"
    return urllib.parse.urlunsplit((parts.scheme.lower(), host, path, query, ""))


class Reader:
    """GETs under the rules above. `opener` and `resolver` are injectable so tests never touch the network."""

    def __init__(self, resolver: Resolver | None = None, opener: Callable[[Target, str, float], Answer] | None = None,
                 clock: Callable[[], float] = time.monotonic) -> None:
        self.resolver = resolver or system_resolver
        self.opener = opener or pinned_get
        self.clock = clock
        self.robots: dict[str, tuple[float, urllib.robotparser.RobotFileParser | None]] = {}
        self.last_at: dict[str, float] = {}
        self.delays: dict[str, float] = {}  # robots.txt's Crawl-delay per host, as honoured
        self.lock = asyncio.Lock()

    # -- the day's count, kept on disk so a restart doesn't reset it
    def _count(self, add: int = 0) -> int:
        path = agora_home() / FETCH_LOG
        today = date.today().isoformat()
        try:
            record = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            record = {}
        count = int(record.get(today, 0)) if isinstance(record, dict) and isinstance(record.get(today, 0), int) else 0
        if add:
            count += add
            write_json(path, {today: count})
        return count

    def fetches_today(self) -> int:
        return self._count()

    def _get(self, target: Target, deadline: float) -> Answer:
        addresses = public_addresses(target, self.resolver)
        last_error: Exception | None = None
        for address in addresses[:2]:
            try:
                return self.opener(target, address, deadline)
            except Refused:
                raise
            except (OSError, http.client.HTTPException, ssl.SSLError) as error:
                last_error = error
        raise SiteFailed(f"{target.host} couldn't be reached ({type(last_error).__name__}).")

    def _robots(self, target: Target, deadline: float) -> urllib.robotparser.RobotFileParser | None:
        """The site's rules for this reader (None: everything allowed), fetched under the same rules, kept a day."""
        origin = f"{target.scheme}://{target.host}"
        kept = self.robots.get(origin)
        if kept and self.clock() - kept[0] < ROBOTS_KEEP:
            return kept[1]
        robots_target = Target(target.scheme, target.host, target.port, "/robots.txt", origin + "/robots.txt")
        try:
            answer = self._get(robots_target, deadline)
        except Refused:
            raise
        if 400 <= answer.status < 500:
            rules = None  # no robots.txt: RFC 9309 lets a crawler read anything
        elif answer.status >= 500 or answer.status < 200:
            raise Refused(f"{target.host}'s robots.txt couldn't be read (HTTP {answer.status}), so the site isn't read.")
        elif 300 <= answer.status < 400:
            rules = None
        else:
            rules = urllib.robotparser.RobotFileParser()
            rules.parse(text_of(answer).splitlines())
        self.robots[origin] = (self.clock(), rules)
        delay = 0.0
        if rules is not None:
            for name in (AGENT, *AI_AGENTS):
                asked = rules.crawl_delay(name)
                try:
                    delay = max(delay, float(asked)) if asked is not None else delay
                except (TypeError, ValueError):
                    continue
        self.delays[target.host] = min(CRAWL_DELAY_MOST, delay)
        return rules

    def _pace(self, host: str) -> float:
        """Seconds to wait before asking `host` again: PACE, more where the site asks (SLOW, robots.txt's Crawl-delay)."""
        last = self.last_at.get(host)
        gap = max(SLOW.get(host, PACE), self.delays.get(host, 0.0))
        return 0.0 if last is None else max(0.0, gap - (self.clock() - last))

    async def _wait_turn(self, host: str) -> None:
        wait = self._pace(host)
        if wait:
            await asyncio.sleep(wait)

    async def fetch(self, url: object, *, accept: tuple[str, ...] = TEXT_TYPES, retry: bool = True) -> Fetched:
        """A text page by GET, under every rule above; Refused says why when it isn't read. A "too many requests"
        answer is asked once more after waiting when `retry`, else (or the second time) raised as TooMany at once, so
        the caller can wait without holding up other reads."""
        target = check_url(url)
        if self._count() >= DAILY_FETCHES:
            raise Refused(f"Today's limit of {DAILY_FETCHES} pages is read; more tomorrow.")
        async with self.lock:  # one request at a time: pacing and robots stay simple and polite
            deadline = time.monotonic() + DEADLINE + SLOW.get(target.host, 0.0)
            current = target
            retried = False
            for _ in range(MAX_REDIRECTS + 2):
                if is_sec(current.host) and not sec_contact():
                    raise Refused(SEC_UNSET)
                origin = f"{current.scheme}://{current.host}"
                kept = self.robots.get(origin)
                if not kept or self.clock() - kept[0] >= ROBOTS_KEEP:
                    await self._wait_turn(current.host)  # robots.txt is a request to the site like any other
                    rules = await asyncio.to_thread(self._robots, current, deadline)
                    self.last_at[current.host] = self.clock()
                else:
                    rules = kept[1]
                if rules is not None and not all(rules.can_fetch(name, current.url) for name in (AGENT, *AI_AGENTS)):
                    raise Refused(f"{current.host}'s robots.txt asks readers like this one not to read that page.")
                await self._wait_turn(current.host)
                self._count(1)
                answer = await asyncio.to_thread(self._get, current, deadline)
                self.last_at[current.host] = self.clock()
                if answer.status in (301, 302, 303, 307, 308):
                    location = answer.headers.get("location", "")
                    if not location:
                        raise Refused(f"{current.host} redirected nowhere.")
                    current = check_url(urllib.parse.urljoin(current.url, location))
                    continue
                if answer.status in (429, 503):
                    try:
                        asked = float(answer.headers.get("retry-after", ""))
                    except ValueError:
                        asked = 0.0
                    if retried or not retry:
                        raise TooMany(f"{current.host} answered HTTP {answer.status} (too many requests; try again in "
                                      "a minute).", max(0.0, min(RETRY_MOST, asked)))
                    # "Too many requests": wait as asked (within RETRY_MOST) and ask once more, never again.
                    retried = True
                    await asyncio.sleep(max(0.0, min(RETRY_MOST, asked or RETRY_WAIT)))
                    continue
                if answer.status != 200:
                    raise SiteFailed(f"{current.host} answered HTTP {answer.status}"
                                  + (" (too many requests; try again in a minute)." if answer.status == 429 else "."))
                kind = answer.headers.get("content-type", "").split(";")[0].strip().lower()
                if kind and kind not in accept:
                    raise Refused(f"That page is {kind}, not text, so it isn't read.")
                return Fetched(target.url, current.url, kind, text_of(answer, size_limit(current.host)), now_iso(),
                               answer.truncated)
            raise Refused("Too many redirects.")


# ---- what a page says ----------------------------------------------------------------------------------------------

SKIP = {"script", "style", "noscript", "svg", "template", "iframe", "form", "nav", "footer", "header", "aside",
        "button", "select", "canvas", "object", "embed", "ix:header"}  # ix:header: a filing's hidden XBRL contexts
BLOCKS = {"p", "h1", "h2", "h3", "h4", "h5", "li", "blockquote", "pre", "td", "th", "dd", "dt", "figcaption",
          "article", "section", "div", "br", "tr"}


class _Text(HTMLParser):
    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.skip = 0
        self.title = ""
        self.in_title = False
        self.meta: dict[str, str] = {}
        self.parts: list[str] = []
        self.times: list[str] = []

    def handle_starttag(self, tag, attrs):
        attributes = {key.lower(): (value or "") for key, value in attrs}
        if tag in SKIP:
            self.skip += 1
        elif tag == "title":
            self.in_title = True
        elif tag == "meta":
            key = (attributes.get("property") or attributes.get("name") or "").lower()
            if key in ("description", "og:description", "og:title", "article:published_time", "og:site_name",
                       "date", "pubdate", "dc.date") and attributes.get("content"):
                self.meta.setdefault(key, attributes["content"].strip())
        elif tag == "time" and attributes.get("datetime"):
            self.times.append(attributes["datetime"])
        if tag in BLOCKS:
            self.parts.append("\n")

    def handle_endtag(self, tag):
        if tag in SKIP and self.skip:
            self.skip -= 1
        elif tag == "title":
            self.in_title = False
        if tag in BLOCKS:
            self.parts.append("\n")

    def handle_data(self, data):
        if self.in_title:
            self.title += data
        elif not self.skip:
            self.parts.append(data)


@dataclass
class Page:
    url: str
    title: str
    description: str
    published: str
    site: str
    text: str
    fetched_at: str
    truncated: bool = False

    def as_text(self, limit: int = PAGE_CHARS, find: str = "") -> str:
        head = [f"Title: {self.title}" if self.title else "", f"Site: {self.site}" if self.site else "",
                f"Published: {self.published}" if self.published else "", f"Address: {self.url}"]
        if find and len(self.text) > limit:
            body = focused(self.text, find, limit)
        else:
            body = self.text if len(self.text) <= limit else self.text[:limit] + "\n[… the rest of the page isn't shown]"
        return "\n".join(line for line in head if line) + "\n\n" + body


WINDOW = 1500  # characters either side of a match in a long document's excerpts


def focused(text: str, find: str, limit: int = PAGE_CHARS) -> str:
    """A long document (a 10-K, a long report) cut down to the passages around `find`: the phrase where it occurs,
    else its words, in document order, within `limit` characters; the opening if nothing matches."""
    lowered = text.lower()
    phrase = " ".join(find.lower().split())
    spots = [m.start() for m in re.finditer(re.escape(phrase), lowered)] if len(phrase) >= 3 else []
    if not spots:
        words = [w for w in re.findall(r"[a-z0-9][a-z0-9.&'-]{2,}", phrase) if w not in ("the", "and", "for", "with")]
        for word in words[:6]:
            spots += [m.start() for m in re.finditer(r"\b" + re.escape(word), lowered)][:12]
    if not spots:
        return (text[:limit] + f"\n[… “{find}” isn't in this document; its opening is shown]")
    windows: list[list[int]] = []
    for spot in sorted(set(spots)):
        start, end = max(0, spot - WINDOW // 2), min(len(text), spot + WINDOW)
        if windows and start <= windows[-1][1]:
            windows[-1][1] = max(windows[-1][1], end)
        else:
            windows.append([start, end])
    parts, used = [f"[Passages around “{find}”, in document order; the rest isn't shown]"], 0
    for start, end in windows:
        if used >= limit:
            break
        piece = text[start:min(end, start + limit - used)]
        parts.append("[…] " + piece.strip() + " […]")
        used += len(piece)
    return "\n\n".join(parts)


def clean_lines(text: str) -> str:
    lines = [" ".join(line.split()) for line in text.splitlines()]
    kept, blank = [], False
    for line in lines:
        if not line:
            if not blank and kept:
                kept.append("")
            blank = True
            continue
        kept.append(line)
        blank = False
    return "\n".join(kept).strip()


def extract(fetched: Fetched) -> Page:
    """A page's readable text, title, description and date (HTML), or the text itself (plain text)."""
    if fetched.content_type in ("text/plain", ""):
        if not fetched.text.lstrip().startswith("<"):
            return Page(fetched.final_url, "", "", "", urllib.parse.urlsplit(fetched.final_url).hostname or "",
                        clean_lines(fetched.text), fetched.fetched_at, fetched.truncated)
    parser = _Text()
    try:
        parser.feed(fetched.text)
        parser.close()
    except Exception:  # a broken page still gives what was read of it
        pass
    title = " ".join((parser.meta.get("og:title") or parser.title).split())[:300]
    published = parser.meta.get("article:published_time") or parser.meta.get("date") or parser.meta.get("pubdate") \
        or parser.meta.get("dc.date") or (parser.times[0] if parser.times else "")
    site = parser.meta.get("og:site_name") or urllib.parse.urlsplit(fetched.final_url).hostname or ""
    description = " ".join((parser.meta.get("description") or parser.meta.get("og:description") or "").split())[:600]
    return Page(fetched.final_url, title, description, published[:40], site[:80], clean_lines("".join(parser.parts)),
                fetched.fetched_at, fetched.truncated)


# ---- search results and feeds ------------------------------------------------------------------------------------

@dataclass
class Hit:
    title: str
    url: str
    snippet: str = ""
    published: str = ""
    source: str = ""  # "search" or the feed's address


# GDELT refuses words shorter than three letters ("Your search contained a keyword that was too short"): the short
# ones that matter here are spelled out as phrases, the rest left out.
SPELLED = {"ai": '"artificial intelligence"', "a.i.": '"artificial intelligence"', "ml": '"machine learning"',
           "vc": '"venture capital"', "uk": '"United Kingdom"', "us": '"United States"', "eu": '"European Union"'}


def _gdelt_term(word: str) -> str:
    """One search term as GDELT takes it: a phrase or an operator (sourcelang:, domain:, -word) as it is, a word of
    three letters or more as it is, a short one spelled out (SPELLED) or left out ("")."""
    if word.startswith('"') or ":" in word or (word.startswith("-") and len(word) > 3) or len(word) >= 3:
        return word
    return SPELLED.get(word.lower(), "")


def gdelt_query(query: str) -> str:
    """The query GDELT takes: phrases in quotes as they are, short words spelled out or left out, and alternatives
    joined by OR always inside one pair of parentheses, which GDELT allows around OR'd terms only ("Parentheses may only
    be used around OR'd statements"): "(OpenAI OR Anthropic) announces" stays so, "OpenAI OR Anthropic" gains them,
    "(chip earnings)" loses them, and an OR left with one term after short words drop is that term alone."""
    tokens = re.findall(r'"[^"]+"|\(|\)|[^\s()"]+', query)
    items: list = []  # terms, "OR", and groups (lists of the same, flattened)
    group: list | None = None
    for token in tokens:
        if token == "(":
            group = [] if group is None else group  # nested parentheses are flattened into the open group
        elif token == ")":
            if group is not None:
                items.append(group)
            group = None
        else:
            (items if group is None else group).append(token)
    if group is not None:
        items.append(group)
    units: list[list[str]] = []  # each unit: its alternatives (one term, or several joined by OR)
    joining = False
    for item in items:
        if item == "OR":
            joining = bool(units)
            continue
        if isinstance(item, list):
            if "OR" in item:
                alternatives = [term for term in item if term != "OR"]
                if joining:
                    units[-1] += alternatives
                else:
                    units.append(alternatives)
            else:  # parentheses around plain words mean nothing to GDELT but an error: the words, each on its own
                for term in item:
                    units.append([term])
                    joining = False
                continue
        elif joining:
            units[-1].append(item)
        else:
            units.append([item])
        joining = False
    out = []
    for unit in units:
        alternatives = list(dict.fromkeys(t for t in (_gdelt_term(term) for term in unit) if t))
        if len(alternatives) == 1:
            out.append(alternatives[0])
        elif alternatives:
            out.append("(" + " OR ".join(alternatives) + ")")
    return " ".join(out) or " ".join(word for word in re.findall(r'"[^"]+"|[^\s()"]+', query) if word != "OR")


def parse_gdelt(text: str, limit: int = 10) -> list[Hit]:
    """GDELT's article list: each article's title, address, date and site. Anything that isn't a public page is
    left out; one site at most twice, so a single outlet can't fill the results."""
    try:
        data = json.loads(text) if text.strip() else {}
    except ValueError:
        message = " ".join(text.split())[:160]
        raise Refused(f"The news search said: {message}" if message else "The news search answered nothing.") \
            from None
    hits, per_site = [], {}
    for article in data.get("articles", []) if isinstance(data, dict) else []:
        if not isinstance(article, dict):
            continue
        url, title = str(article.get("url", "")), " ".join(str(article.get("title", "")).split())
        try:
            target = check_url(url)
        except Refused:
            continue
        if not title or per_site.get(target.host, 0) >= 2:
            continue
        per_site[target.host] = per_site.get(target.host, 0) + 1
        seen = str(article.get("seendate", ""))
        published = f"{seen[:4]}-{seen[4:6]}-{seen[6:8]}" if re.match(r"^\d{8}", seen) else ""
        hits.append(Hit(title[:300], target.url, str(article.get("domain", ""))[:80], published, "search"))
        if len(hits) >= limit:
            break
    return hits


def _local(tag: str) -> str:
    return tag.rsplit("}", 1)[-1].lower()


def parse_feed(text: str, source: str, limit: int = 30) -> list[Hit]:
    """RSS 2.0, RSS 1.0 (RDF) or Atom entries: title, link, date and summary. A feed that declares entities is refused
    (entity expansion is how a small feed becomes a huge one)."""
    if re.search(r"<!ENTITY", text[:5000], re.I):
        raise Refused("That feed declares entities, so it isn't read.")
    try:
        root = ElementTree.fromstring(text.encode("utf-8", errors="replace"))
    except ElementTree.ParseError:
        raise Refused("That feed isn't valid XML.") from None
    hits = []
    for element in root.iter():
        if _local(element.tag) not in ("item", "entry"):
            continue
        fields: dict[str, str] = {}
        for child in element:
            name = _local(child.tag)
            if name == "link":
                href = child.get("href") or (child.text or "")
                if href and (child.get("rel") in (None, "alternate")) and "link" not in fields:
                    fields["link"] = href.strip()
            elif name in ("title", "pubdate", "published", "updated", "date", "description", "summary"):
                fields.setdefault(name, " ".join("".join(child.itertext()).split()))
        url = fields.get("link", "")
        title = fields.get("title", "")
        if not url or not title:
            continue
        summary = re.sub(r"<[^>]+>", " ", fields.get("description") or fields.get("summary") or "")
        hits.append(Hit(title[:300], url, " ".join(summary.split())[:400],
                        fields.get("pubdate") or fields.get("published") or fields.get("updated") or
                        fields.get("date") or "", source))
        if len(hits) >= limit:
            break
    return hits


# ---- the web, as a reader sees it -------------------------------------------------------------------------------

class Web:
    """Search, read a page, read a feed: each through the Reader's rules."""

    sample = False
    claude = None  # Claude's web search and fetch (claude_web.ClaudeWeb), set by web_tools.WebTools (DECISIONS 226)

    def __init__(self, reader: Reader | None = None, sleep: Callable | None = None) -> None:
        self.reader = reader or Reader()
        self.sleep = sleep or asyncio.sleep
        self.news_lock = asyncio.Lock()
        self.news_kept: dict[str, tuple[float, list[Hit]]] = {}

    async def _news(self, params: dict, limit: int) -> list[Hit]:
        """One GDELT search: from memory if the same one ran within NEWS_KEEP; else one at a time, retried after a
        "too many requests" with backoff (NEWS_BACKOFF), the Reader's spacing for the site applying to each try."""
        url = SEARCH + "?" + urllib.parse.urlencode(params)
        clock = self.reader.clock
        kept = self.news_kept.get(url)
        if kept and clock() - kept[0] < NEWS_KEEP:
            return list(kept[1][:limit])
        async with self.news_lock:
            kept = self.news_kept.get(url)  # another search may have fetched it while this one waited its turn
            if kept and clock() - kept[0] < NEWS_KEEP:
                return list(kept[1][:limit])
            for attempt in range(len(NEWS_BACKOFF) + 1):
                try:
                    fetched = await self.reader.fetch(url, retry=False)
                    break
                except TooMany as busy:
                    if attempt == len(NEWS_BACKOFF):
                        raise TooMany("The news search (GDELT) is busy: it answered “too many requests” "
                                      f"{attempt + 1} times. Try another source, or again in a few minutes.",
                                      busy.wait) from None
                    await self.sleep(max(NEWS_BACKOFF[attempt], busy.wait))
            hits = parse_gdelt(fetched.text, limit)
            if len(self.news_kept) >= NEWS_KEPT:
                self.news_kept = {key: value for key, value in self.news_kept.items() if clock() - value[0] < NEWS_KEEP}
            self.news_kept[url] = (clock(), hits)
            return hits

    async def search(self, query: str, recent: str = "", limit: int = 8) -> list[Hit]:
        query = " ".join(str(query).split())[:200]
        if not query:
            raise Refused("Search for what?")
        params = {"query": f"{gdelt_query(query)} sourcelang:english", "mode": "artlist", "format": "json",
                  "maxrecords": str(max(1, min(limit * 2, 50))), "sort": "datedesc",
                  "timespan": RECENT.get(recent, "3m")}
        hits = await self._news(params, limit)
        words = [w for w in re.findall(r'"[^"]+"|\S+', query) if not w.startswith('"')]
        if not hits and len(words) > 3 and not re.search(r"\bOR\b|[()]", query):
            # GDELT matches every word: a long question finds nothing. Once more with its first three words.
            params["query"] = f"{gdelt_query(' '.join(words[:3]))} sourcelang:english"
            hits = await self._news(params, limit)
        return hits

    async def read(self, url: str) -> Page:
        return extract(await self.reader.fetch(url))

    async def get(self, url: str) -> Fetched:
        """The raw text at `url` (JSON, a feed, a page), under the same rules: what sources.py parses."""
        return await self.reader.fetch(url)

    async def feed(self, url: str, limit: int = 30) -> list[Hit]:
        fetched = await self.reader.fetch(url)
        return parse_feed(fetched.text, url, limit)

    def fetches_today(self) -> int:
        return self.reader.fetches_today()


# ---- the offline test server's web ---------------------------------------------------------------------------------

SAMPLE_HOST = "sample.invalid"


@dataclass
class SamplePage:
    title: str
    path: str
    published: str
    paragraphs: list[str] = field(default_factory=list)


SAMPLE_PAGES = [
    SamplePage("Sample: a lab releases a smaller reasoning model", "/ai/small-reasoning-model", "2026-10-08",
               ["A research lab released a smaller reasoning model that it says matches its larger model on coding "
                "benchmarks at a third of the cost.",
                "The lab said the model will be available to developers next week.",
                "Independent evaluations have not been published yet."]),
    SamplePage("Sample: open-source agent framework reaches 1.0", "/ai/agent-framework-1-0", "2026-10-07",
               ["An open-source framework for building software agents reached version 1.0.",
                "The release adds sandboxed tool execution and a plugin system.",
                "The maintainers said the API is now stable."]),
    SamplePage("Sample: a weather service reports a record wet October", "/weather/record-rainfall", "2026-10-08",
               ["A regional weather service reported the wettest October in its 80-year record.",
                "The service said 9 of 12 stations recorded more than double their usual rainfall for the month.",
                "A fuller report is planned for next month, once every station's readings have been checked."]),
    SamplePage("Sample: a freight company opens a new rail terminal", "/business/rail-terminal", "2026-10-08",
               ["A freight company opened a new rail terminal to move containers between the port and inland "
                "warehouses.",
                "The company said the first trains run in the first quarter of next year.",
                "It expects the terminal to take about 400 trucks a day off the roads."]),
    SamplePage("Sample: a furniture maker raises money to open a new workshop", "/business/workshop-funding",
               "2026-10-06",
               ["A furniture maker that builds tables from reclaimed timber raised 12 million dollars to open a new "
                "workshop.",
                "The round was led by a regional fund; existing backers also took part.",
                "The company said it will use the money to hire and to train apprentices."]),
]
SAMPLE_TOPICS = {"ai": ["/ai/small-reasoning-model", "/ai/agent-framework-1-0"],
                 "weather": ["/weather/record-rainfall"],
                 "business": ["/business/rail-terminal", "/business/workshop-funding"]}


def sample_topic(text: str) -> str:
    lowered = text.lower()
    if any(word in lowered for word in ("weather", "rain", "storm", "climate", "forecast", "flood")):
        return "weather"
    if any(word in lowered for word in ("business", "company", "funding", "freight", "furniture", "market", "filing",
                                        "earnings")):
        return "business"
    return "ai"


class FakeWeb(Web):
    """The offline test server's web: five made-up pages at https://sample.invalid/, every one titled "Sample:". No
    socket is opened."""

    sample = True

    def __init__(self) -> None:  # noqa: D401 - no reader: nothing is fetched
        self.reads = 0

    def _page(self, path: str) -> SamplePage | None:
        return next((page for page in SAMPLE_PAGES if page.path == path), None)

    async def search(self, query: str, recent: str = "", limit: int = 8) -> list[Hit]:
        await asyncio.sleep(0)
        query = " ".join(str(query).split())
        if not query:
            raise Refused("Search for what?")
        hits = []
        for path in SAMPLE_TOPICS[sample_topic(query)]:
            page = self._page(path)
            hits.append(Hit(page.title, f"https://{SAMPLE_HOST}{page.path}", page.paragraphs[0], page.published,
                            "search"))
        return hits[:limit]

    async def read(self, url: str) -> Page:
        # A read takes no time unless a film or a demo asks it to look like reading (store.sample_pace,
        # tools/review_motion.sh --server); the pages stay the made-up ones.
        from .store import sample_pace
        await asyncio.sleep(sample_pace())
        target = urllib.parse.urlsplit(str(url))
        if target.hostname != SAMPLE_HOST:
            raise Refused("The offline test server reads only its made-up sample pages.")
        page = self._page(target.path)
        if page is None:
            raise Refused(f"{SAMPLE_HOST} answered HTTP 404.")
        self.reads += 1
        return Page(f"https://{SAMPLE_HOST}{page.path}", page.title, page.paragraphs[0], page.published,
                    "Sample news (offline test)", "\n\n".join(page.paragraphs), now_iso())

    async def feed(self, url: str, limit: int = 30) -> list[Hit]:
        return await self.search(url, limit=limit)

    async def get(self, url: str) -> Fetched:
        """The other sources' answers, made up (sources.py's sample data): nothing is fetched, and every address it
        answers for is moved to sample.invalid, so nothing made up is ever shown as from a real site."""
        await asyncio.sleep(0)
        from .sources import sample_fetch
        self.reads += 1
        return sample_fetch(url)

    def fetches_today(self) -> int:
        return self.reads
