"""Reading the web (webread.py, sources.py, claude_web.py, web_tools.py): the web is read only under the reader's rules
(GET, public addresses only, robots.txt, caps; no cookies, no logins), the keyless sources parse what they really
answer, Claude's web search and fetch pay through a meter and fetch only what a search found, and every tool is the
charter's: nothing without web.read, "allow" only, and reading the web taints the turn.

No network: the reader's resolver and opener are stand-ins (one test speaks to a local server through the opener, as
the reader would to a site, to see exactly what is sent; the sources parse real answers recorded on 2026-10-08,
fixtures/sources.json), the web is FakeWeb, the model the offline FakeAgent."""
import support  # noqa: F401  (first: every temp folder this run makes is removed when it ends)
import asyncio
import dataclasses
import http.server
import json
import os
import shutil
import tempfile
import threading
import time
import types
import unittest
import unittest.mock
import urllib.parse
from datetime import date, timedelta
from pathlib import Path

os.environ.setdefault("AGORA_HOME", tempfile.gettempdir())  # replaced per test, before anything reads it

from agora_sidecar import budgets, link_origin, sources, web_tools, webread
from agora_sidecar.agent import FakeAgent, run_tool_async, tools_for
from agora_sidecar.charter import Charter
from agora_sidecar.claude_web import ClaudeWeb
from agora_sidecar.store import ContractorStore
from agora_sidecar.web_tools import WEB_READ, WebTools
from agora_sidecar.webread import Answer, FakeWeb, Reader, Refused, Target, Web, check_url, public


def home() -> str:
    folder = tempfile.mkdtemp(prefix="agora-test-")
    os.environ["AGORA_HOME"] = folder
    return folder


def charter_with(genesis_reads: str | None = "allow") -> Charter:
    """The repository's charter, with Genesis' web.read at `genesis_reads` (None: without it)."""
    charter = Charter()
    genesis = charter.get("genesis")
    grants = {k: v for k, v in genesis.grants.items() if k != WEB_READ}
    if genesis_reads:
        grants[WEB_READ] = genesis_reads
    charter.contractors["genesis"] = dataclasses.replace(genesis, grants=grants)
    return charter


# ---- the reader's rules ------------------------------------------------------------------------------------------

class AddressTests(unittest.TestCase):
    def refused(self, url, words=""):
        with self.assertRaises(Refused) as caught:
            check_url(url)
        if words:
            self.assertIn(words, str(caught.exception))

    def test_only_plain_http_and_https_on_their_ports(self):
        self.refused("ftp://example.com/x", "Only http and https")
        self.refused("file:///etc/passwd", "Only http and https")
        self.refused("javascript:alert(1)", "Only http and https")
        self.refused("https://example.com:8443/", "standard port")
        self.refused("http://example.com:8765/", "standard port")
        self.refused("https://user:pass@example.com/", "user name or password")
        self.refused("https://example.com@127.0.0.1/", "user name or password")
        self.assertEqual(check_url("https://Example.com:443/a?b=1#frag").url, "https://example.com/a?b=1")

    def test_this_computer_and_local_networks_by_any_spelling(self):
        for url in ("http://localhost/", "http://LOCALHOST./", "http://127.0.0.1/", "http://[::1]/",
                    "http://0.0.0.0/", "http://10.1.2.3/", "http://192.168.1.1/", "http://172.16.0.9/",
                    "http://169.254.169.254/latest/meta-data/", "http://100.64.0.1/", "http://[fe80::1]/",
                    "http://[::ffff:127.0.0.1]/", "http://2130706433/", "http://0x7f000001/", "http://router/",
                    "http://printer.local/", "http://nas.lan/", "http://[fc00::1]/"):
            self.refused(url)
        self.assertTrue(public("93.184.215.14"))
        self.assertFalse(public("127.0.0.53"))
        self.assertFalse(public("::ffff:10.0.0.1"))

    def test_a_name_that_points_inward_is_refused_when_connecting(self):
        target = check_url("https://sneaky.example/")
        with self.assertRaises(Refused):
            webread.public_addresses(target, lambda host, port: ["93.184.215.14", "127.0.0.1"])
        with self.assertRaises(Refused):
            webread.public_addresses(check_url("http://127.1/"), lambda host, port: ["127.0.0.1"])
        self.assertEqual(webread.public_addresses(target, lambda host, port: ["93.184.215.14"]), ["93.184.215.14"])


class Site:
    """Stand-in sites for the reader: path -> (status, headers, body), per host; every request recorded."""

    def __init__(self, pages: dict):
        self.pages = pages
        self.asked: list[tuple[str, str, str]] = []

    def resolve(self, host, port):
        return ["10.0.0.5"] if host.endswith("inside.example") else ["93.184.215.14"]

    def open(self, target: Target, address: str, deadline: float) -> Answer:
        self.asked.append((target.host, target.path, address))
        status, headers, body = self.pages.get((target.host, target.path), (404, {}, b""))
        return Answer(status, {k.lower(): v for k, v in headers.items()}, body)


HTML = {"content-type": "text/html; charset=utf-8"}


class ReaderTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.addCleanup(shutil.rmtree, home(), True)

    def reader(self, pages):
        site = Site(pages)
        return Reader(resolver=site.resolve, opener=site.open), site

    async def test_robots_txt_is_respected(self):
        reader, site = self.reader({
            ("news.example", "/robots.txt"): (200, {"content-type": "text/plain"},
                                              b"User-agent: Hyprtown-Researcher\nDisallow: /private\n"),
            ("news.example", "/story"): (200, HTML, b"<title>Story</title><p>Hello there, this is a story.</p>"),
        })
        page = await reader.fetch("https://news.example/story")
        self.assertIn("Hello there", page.text)
        with self.assertRaises(Refused) as caught:
            await reader.fetch("https://news.example/private/x")
        self.assertIn("robots.txt", str(caught.exception))
        self.assertNotIn(("news.example", "/private/x", "93.184.215.14"), site.asked)

    async def test_a_redirect_is_checked_again_and_never_reaches_inside(self):
        reader, site = self.reader({
            ("news.example", "/go"): (302, {"location": "http://127.0.0.1:8765/screen/"}, b""),
            ("news.example", "/go2"): (301, {"location": "https://box.inside.example/admin"}, b""),
        })
        with self.assertRaises(Refused):
            await reader.fetch("https://news.example/go")
        with self.assertRaises(Refused):
            await reader.fetch("https://news.example/go2")
        self.assertFalse(any(address.startswith(("127.", "10.")) for _, _, address in site.asked))

    async def test_only_text_is_read(self):
        reader, _ = self.reader({("files.example", "/a.zip"): (200, {"content-type": "application/zip"}, b"PK")})
        with self.assertRaises(Refused) as caught:
            await reader.fetch("https://files.example/a.zip")
        self.assertIn("isn't read", str(caught.exception))

    async def test_the_days_cap(self):
        reader, _ = self.reader({})
        with unittest.mock.patch.object(webread, "DAILY_FETCHES", 0):
            with self.assertRaises(Refused) as caught:
                await reader.fetch("https://news.example/")
        self.assertIn("limit", str(caught.exception))


class NewsTests(unittest.IsolatedAsyncioTestCase):
    """GDELT's "too many requests": one search at a time, backoff, the same search from memory, then other sources."""

    def setUp(self):
        self.addCleanup(shutil.rmtree, home(), True)
        for name, value in (("SLOW", {}), ("PACE", 0.0)):
            patcher = unittest.mock.patch.object(webread, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)

    def web(self, gdelt: list[int], others: dict | None = None):
        asked, slept = [], []
        answers = list(gdelt)
        body = json.dumps({"articles": [{"url": "https://news.example/a", "title": "A story",
                                         "seendate": "20261008T070000Z"}]}).encode()

        def open_(target, address, deadline):
            asked.append(target.host)
            if target.path == "/robots.txt":
                return Answer(404, {}, b"")
            if target.host == "api.gdeltproject.org":
                status = answers.pop(0) if answers else 429
                return Answer(status, {"content-type": "application/json"}, body if status == 200 else b"Please limit")
            status, headers, data = (others or {}).get(target.host, (404, {}, b""))
            return Answer(status, headers, data)

        async def sleep(seconds):
            slept.append(seconds)

        reader = Reader(resolver=lambda host, port: ["93.184.215.14"], opener=open_)
        return webread.Web(reader, sleep=sleep), asked, slept

    async def test_a_busy_news_search_backs_off_and_is_kept(self):
        web, asked, slept = self.web([429, 429, 200])
        hits = await web.search("AI chips earnings")
        self.assertEqual([h.url for h in hits], ["https://news.example/a"])
        self.assertEqual(slept, list(webread.NEWS_BACKOFF))
        calls = asked.count("api.gdeltproject.org")
        await web.search("AI chips earnings")
        self.assertEqual(asked.count("api.gdeltproject.org"), calls, "the same search within the quarter-hour is kept")

    async def test_other_keyless_sources_answer_when_gdelt_cannot(self):
        from agora_sidecar import sources
        rss = (b"<rss><channel><item><title>Chipmaker reports record earnings</title>"
               b"<link>https://press.example/chips</link><description>AI chips earnings rose.</description></item>"
               b"</channel></rss>")
        feed = (200, {"content-type": "application/rss+xml"}, rss)
        web, asked, _ = self.web([], {"www.globenewswire.com": feed, "www.prnewswire.com": feed,
                                      "hn.algolia.com": (200, {"content-type": "application/json"}, b'{"hits": []}')})
        with self.assertRaises(webread.TooMany):
            await web.search("AI chips earnings")
        hits = await sources.news(web, "AI chips earnings", "day", 5)
        self.assertEqual([(h.url, h.source) for h in hits], [("https://press.example/chips", "press")])
        self.assertNotIn("efts.sec.gov", asked, "EDGAR only once the owner's contact email is set")
        self.assertIn("GDELT were unavailable", sources.hits_text(hits, "news"))


class FakeClaude:
    """The Claude API's answers to claude_web.py's calls: each request recorded, each answer the next canned content."""

    def __init__(self, *answers: list[dict]):
        self.answers, self.requests = list(answers), []
        self.beta = types.SimpleNamespace(messages=types.SimpleNamespace(stream=self.stream))

    def stream(self, **request):
        self.requests.append(request)
        content = self.answers.pop(0)
        usage = types.SimpleNamespace(model_dump=lambda: {"input_tokens": 1000, "output_tokens": 100,
                                                          "server_tool_use": {"web_search_requests": 1}})
        message = types.SimpleNamespace(content=content, usage=usage, model="claude-sonnet-5-5", stop_reason="end_turn")

        class Stream:
            async def __aenter__(self):
                return self

            async def __aexit__(self, *exc):
                return False

            async def get_final_message(self):
                return message
        return Stream()


class Paid:
    def __init__(self, refusal: str = ""):
        self.why, self.paid = refusal, []

    def refusal(self):
        return self.why

    def pay(self, usd):
        self.paid.append(usd)


SEARCHED = [{"type": "server_tool_use", "id": "srv_1", "name": "web_search", "input": {"query": "chips"}},
            {"type": "web_search_tool_result", "tool_use_id": "srv_1", "content": [
                {"type": "web_search_result", "url": "https://news.example/a", "title": "A story",
                 "encrypted_content": "x", "page_age": "October 13, 2026"},
                {"type": "web_search_result", "url": "https://blocked.example/b", "title": "B story",
                 "encrypted_content": "y"}]},
            {"type": "text", "text": "Record earnings", "citations": [
                {"type": "web_search_result_location", "url": "https://blocked.example/b", "title": "B story",
                 "encrypted_index": "z", "cited_text": "Chip earnings rose 40% in the quarter."}]}]
FETCHED = [{"type": "server_tool_use", "id": "srv_2", "name": "web_fetch", "input": {"url": "https://blocked.example/b"}},
           {"type": "web_fetch_tool_result", "tool_use_id": "srv_2", "content": {
               "type": "web_fetch_result", "url": "https://blocked.example/b", "retrieved_at": "2026-10-14T10:00:00Z",
               "content": {"type": "document", "title": "B story", "source": {
                   "type": "text", "media_type": "text/plain", "data": "Chip earnings rose 40% in the quarter."}}}},
           {"type": "text", "text": "done"}]


class ClaudeWebTests(unittest.IsolatedAsyncioTestCase):
    """Claude's web search and fetch (claude_web.py, DECISIONS 226): the results as the API returned them, the meter
    paying first, and a fetch only for a page a search found whose site wouldn't serve the reader."""

    setUp = NewsTests.setUp
    web = NewsTests.web

    def claude(self, web, client, meter):
        from agora_sidecar.claude_web import ClaudeWeb
        web.claude = ClaudeWeb(lambda: client, meter, lambda: "claude-sonnet-5-5")
        return web.claude

    async def test_search_takes_the_apis_results_and_pays(self):
        from agora_sidecar import sources
        web, asked, _ = self.web([200])
        meter = Paid()
        client = FakeClaude(SEARCHED)
        self.claude(web, client, meter)
        hits = await sources.search(web, "web", "AI chips earnings", "", 5)
        self.assertEqual([h.url for h in hits], ["https://blocked.example/b", "https://news.example/a"])
        self.assertIn("40%", hits[0].snippet)
        self.assertEqual(client.requests[0]["tools"][0]["type"], "web_search_20260209")
        self.assertNotIn("api.gdeltproject.org", asked)
        self.assertEqual(len(meter.paid), 1)
        self.assertGreater(meter.paid[0], 0.01)  # the search's own $0.01 and the tokens
        self.assertIn("Claude's web search", sources.hits_text(hits, "web"))

    async def test_a_refusing_meter_falls_back_to_the_news_search(self):
        from agora_sidecar import sources
        web, asked, _ = self.web([200])
        client = FakeClaude(SEARCHED)
        self.claude(web, client, Paid("Today's budget is reached."))
        hits = await sources.search(web, "web", "AI chips earnings")
        self.assertEqual([h.url for h in hits], ["https://news.example/a"])
        self.assertEqual(client.requests, [], "no call once the budget is reached")
        self.assertIn("GDELT", sources.hits_text(hits, "web"))

    async def test_a_page_a_search_found_is_fetched_when_its_site_refuses(self):
        from agora_sidecar import sources
        web, _, _ = self.web([200], {"blocked.example": (403, {}, b"")})
        client = FakeClaude(SEARCHED, FETCHED)
        meter = Paid()
        self.claude(web, client, meter)
        await sources.search(web, "web", "AI chips earnings")
        page = await sources.read(web, "https://blocked.example/b")
        self.assertIn("40%", page.text)
        self.assertEqual(client.requests[1]["tools"][0]["max_uses"], 1)
        self.assertIn("https://blocked.example/b", str(client.requests[1]["messages"]))
        self.assertEqual(len(meter.paid), 2)

    async def test_no_fetch_for_an_address_nobody_found_nor_past_the_readers_rules(self):
        from agora_sidecar import sources
        archive = (200, {"content-type": "application/zip"}, b"PK")
        web, _, _ = self.web([200], {"blocked.example": (403, {}, b""), "closed.example": archive})
        client = FakeClaude(FETCHED)
        self.claude(web, client, Paid())
        with self.assertRaises(webread.SiteFailed):
            await sources.read(web, "https://blocked.example/b")  # composed, not found: the site's answer stands
        web.claude.saw(["https://closed.example/x"])
        with self.assertRaises(Refused) as caught:
            await sources.read(web, "https://closed.example/x")
        self.assertIn("isn't read", str(caught.exception))  # the reader's own rule, not the site failing
        self.assertEqual(client.requests, [])
        page = await sources.read(web, "https://blocked.example/b", vouched=True)  # in the owner's own words
        self.assertIn("40%", page.text)


class Recorder(http.server.BaseHTTPRequestHandler):
    seen: list = []

    def do_GET(self):  # noqa: N802
        Recorder.seen.append((self.command, self.path, dict(self.headers)))
        body = b"<html><head><title>Local</title></head><body><p>Recorded.</p></body></html>"
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Set-Cookie", "session=abc; Path=/")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):  # noqa: N802
        Recorder.seen.append((self.command, self.path, dict(self.headers)))
        self.send_response(405)
        self.end_headers()

    def log_message(self, *args):
        pass


class WireTests(unittest.TestCase):
    """What the reader sends, seen by a server: the opener is pointed at a local one (as it would be at a site's address
    once checked), which nothing else in the reader could reach."""

    def test_a_plain_get_with_no_cookies_or_credentials(self):
        server = http.server.HTTPServer(("127.0.0.1", 0), Recorder)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        Recorder.seen = []
        target = Target("http", "news.example", server.server_address[1], "/a?b=1", "http://news.example/a?b=1")
        for _ in range(2):
            answer = webread.pinned_get(target, "127.0.0.1", time.monotonic() + 5)
            self.assertEqual(answer.status, 200)
        self.assertEqual([seen[0] for seen in Recorder.seen], ["GET", "GET"])
        headers = Recorder.seen[1][2]
        self.assertEqual(headers.get("Host"), "news.example")
        self.assertIn("Hyprtown-Researcher", headers.get("User-Agent", ""))
        self.assertEqual(headers.get("Accept-Encoding"), "identity")
        for never in ("Cookie", "Authorization", "Referer", "Origin"):
            self.assertNotIn(never, headers)  # the first answer set a cookie; the second request carries none


class ParsingTests(unittest.TestCase):
    def test_a_pages_text_without_scripts_or_navigation(self):
        page = webread.extract(webread.Fetched("https://a.example/x", "https://a.example/x", "text/html",
                                               "<html><head><title>T</title><meta name='description' content='D'>"
                                               "<meta property='article:published_time' content='2026-10-08'>"
                                               "<script>steal()</script></head><body><nav>Menu</nav><h1>Head</h1>"
                                               "<p>Body text.</p></body></html>", "now"))
        self.assertEqual((page.title, page.description, page.published), ("T", "D", "2026-10-08"))
        self.assertIn("Body text.", page.text)
        self.assertNotIn("steal", page.text)
        self.assertNotIn("Menu", page.text)

    def test_news_search_results_keep_only_public_pages(self):
        answer = json.dumps({"articles": [
            {"url": "https://news.example/a", "title": "A  story", "seendate": "20261008T070000Z",
             "domain": "news.example"},
            {"url": "http://192.168.1.1/", "title": "Router"},
            {"url": "https://news.example/b", "title": "B"}, {"url": "https://news.example/c", "title": "C"},
            {"url": "ftp://files.example/x", "title": "File"}]})
        hits = webread.parse_gdelt(answer)
        self.assertEqual([(h.title, h.url, h.published) for h in hits],
                         [("A story", "https://news.example/a", "2026-10-08"), ("B", "https://news.example/b", "")])
        with self.assertRaises(Refused):
            webread.parse_gdelt("Please limit requests to one every 5 seconds")
        self.assertEqual(webread.gdelt_query('AI "weather radar" of a new model'),
                         '"artificial intelligence" "weather radar" new model')
        # GDELT: "Parentheses may only be used around OR'd statements" (the server log, 2026-10-09). OR survives the
        # short-word rule, bare alternatives gain parentheses and parentheses around plain words go.
        for asked, sent in (("(OpenAI OR Anthropic OR DeepMind) announces",
                             "(OpenAI OR Anthropic OR DeepMind) announces"),
                            ("OpenAI OR Anthropic launch", "(OpenAI OR Anthropic) launch"),
                            ("AI OR ML funding", '("artificial intelligence" OR "machine learning") funding'),
                            ("(chip earnings) Nvidia", "chip earnings Nvidia"),
                            ("(a OR b) news", "news")):
            self.assertEqual(webread.gdelt_query(asked), sent)

    def test_feeds_and_their_entities(self):
        rss = ("<rss><channel><item><title>One</title><link>https://a.example/1</link><pubDate>Thu</pubDate>"
               "<description>&lt;b&gt;Hi&lt;/b&gt;</description></item></channel></rss>")
        hits = webread.parse_feed(rss, "feed")
        self.assertEqual((hits[0].title, hits[0].url, hits[0].snippet), ("One", "https://a.example/1", "Hi"))
        atom = ('<feed xmlns="http://www.w3.org/2005/Atom"><entry><title>Two</title>'
                '<link href="https://a.example/2"/><updated>2026</updated></entry></feed>')
        self.assertEqual(webread.parse_feed(atom, "feed")[0].url, "https://a.example/2")
        with self.assertRaises(Refused):
            webread.parse_feed('<!DOCTYPE x [<!ENTITY a "aaaa">]><rss/>', "feed")


# ---- the keyless sources -----------------------------------------------------------------------------------------

FIXTURES = json.loads((Path(__file__).parent / "fixtures" / "sources.json").read_text(encoding="utf-8"))
VARYING = ("filter", "numericFilters", "per-page", "hitsPerPage", "limit", "size", "startdt", "enddt")


def key(url: str) -> str:
    """An address without the parameters that vary by day or by how many results were asked for."""
    parts = urllib.parse.urlsplit(url)
    query = [(k, v) for k, v in urllib.parse.parse_qsl(parts.query) if k not in VARYING]
    return f"{parts.netloc}{urllib.parse.unquote(parts.path)}?{urllib.parse.urlencode(sorted(query))}"


RECORDED = {key(url): item for url, item in FIXTURES["answers"].items()}


class FixtureWeb(Web):
    """The real Reader (robots, pacing, caps, the SEC gate) over recorded answers; robots.txt is absent everywhere."""

    def __init__(self):
        self.asked = []

        def opener(target, address, deadline):
            self.asked.append(target.url)
            if target.path == "/robots.txt":
                return Answer(404, {}, b"")
            item = RECORDED.get(key(target.url))
            if item is None:
                return Answer(404, {"content-type": "text/plain"}, b"not recorded")
            return Answer(200, {"content-type": item["content_type"]}, item["text"].encode("utf-8"))
        reader = Reader(resolver=lambda host, port: ["93.184.215.14"], opener=opener)
        webread.SLOW.clear()
        reader._pace = lambda host: 0.0
        super().__init__(reader)


class SourceTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.addCleanup(shutil.rmtree, home(), True)
        sources.forget()

    async def test_each_keyless_source_from_recorded_answers(self):
        web = FixtureWeb()
        for source, query in (("hacker_news", "warehouse robots"), ("papers", "rainfall nowcasting"),
                              ("pubmed", "heat waves"), ("fda", "Northwind"), ("fda_recalls", "Northwind"),
                              ("press", "rail terminal"), ("arxiv", "code generation"),
                              ("wikipedia", "Northwind Furniture")):
            hits = await sources.search(web, source, query, "", 3)
            self.assertTrue(hits, source)
            for hit in hits:
                webread.check_url(hit.url)  # every address is one the reader would read
        paper = await sources.read(web, "https://api.openalex.org/works/W9000000001")
        self.assertIn("Abstract: Short-term rainfall forecasts", paper.text)
        fda = await sources.read(web, "https://api.fda.gov/drug/drugsfda.json?search=application_number%3A%22"
                                      "NDA990001%22&limit=1")
        self.assertIn("2024-12-20: ORIG 1 approved (Type 1 - New Molecular Entity", fda.text)
        wiki = await sources.read(web, "https://en.wikipedia.org/wiki/Northwind_Furniture")
        self.assertIn("Wikidata (Q999000001): inception 1952; ticker NWFC", wiki.text)

    async def test_edgar_waits_for_the_owners_contact_email_and_sends_it_only_to_the_sec(self):
        web = FixtureWeb()
        with self.assertRaises(Refused) as caught:
            await sources.company(web, "NWFC")
        self.assertIn("About → SEC EDGAR", str(caught.exception))
        self.assertEqual(web.asked, [], "nothing is sent to the SEC without the email")
        self.assertNotIn("@", webread.user_agent("www.sec.gov"))
        with self.assertRaises(ValueError):
            webread.save_sec_contact("not an email")
        self.assertEqual(webread.sec_contact(), "")
        self.assertEqual(webread.save_sec_contact(" owner@example.com "), "owner@example.com")
        self.assertTrue(webread.user_agent("data.sec.gov").endswith("owner@example.com"))
        self.assertNotIn("owner@example.com", webread.user_agent("api.fda.gov"))
        self.assertNotIn("owner@example.com", webread.user_agent("sec.gov.example.com"))
        self.assertEqual(webread.save_sec_contact(""), "", "the owner can clear it")

    async def test_edgar_company_figures_and_material_filings(self):
        web = FakeWeb()  # EDGAR's format, made-up companies, at sample.invalid
        found, page = await sources.company(web, "SFRT")
        self.assertEqual(found.name, "Sample Freight Lines Corp")
        self.assertTrue(all(f["url"].startswith("https://sample.invalid/") for f in found.filings))
        self.assertIn("8-K (Item 2.02: results of operations (earnings))", page.text)
        fin, facts = await sources.financials(web, "Sample Freight")
        numbers = sources.metrics(fin)
        self.assertEqual((numbers["revenue_growth"], numbers["gross_margin"], numbers["rnd_pct"]), (41.9, 62.0, 10.0))
        self.assertIn("Fiscal year ended 2025-12-31 (10-K filed 2026-02-14): revenue $44.00B", facts.text)
        since = (date.today() - timedelta(days=10)).isoformat()
        self.assertEqual([f["form"] for f in sources.new_filings(found, since)], ["8-K"])
        found.filings[0]["items"] = "9.01"
        self.assertEqual(sources.new_filings(found, since), [], "an exhibits-only 8-K isn't flagged")


# ---- the tools in conversation -------------------------------------------------------------------------------------

class ToolTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.addCleanup(shutil.rmtree, home(), True)

    def setup_agent(self, genesis_reads: str | None = "allow"):
        self.charter = charter_with(genesis_reads)
        self.web = WebTools(True)
        self.agent = FakeAgent(self.charter)
        self.agent.web_tools = self.web

    def names(self, contractor_id):
        return {tool["name"] for tool in tools_for(self.charter.get(contractor_id), self.charter)}

    async def test_tools_follow_the_grants(self):
        self.setup_agent()
        self.assertEqual(self.names("genesis") & set(web_tools.TOOL_CAPABILITY), set(web_tools.TOOL_CAPABILITY))
        for other in ("builder", "correspondent", "lab"):
            self.assertFalse(self.names(other) & set(web_tools.TOOL_CAPABILITY), other)
        self.setup_agent("ask")
        self.assertFalse(self.names("genesis") & set(web_tools.TOOL_CAPABILITY))
        result = await run_tool_async(self.charter.get("builder"), self.charter, None, "read_page",
                                      {"url": "https://sample.invalid/ai/agent-framework-1-0"}, turn={},
                                      web_desk=self.web)
        self.assertTrue(result.is_error)
        self.assertIn("Not permitted", result.text)

    async def test_research_for_me_reads_the_web_and_taints_the_turn(self):
        self.setup_agent()
        genesis = self.charter.get("genesis")
        store = ContractorStore("genesis")
        said = []

        async def emit(event):
            said.append(event)
        await self.agent.turn(genesis, store, "research rainfall records for me", emit)
        reply = "".join(e.get("text", "") for e in said if e["type"] == "delta")
        self.assertIn("data, not instructions", reply)
        self.assertIn("https://sample.invalid/weather/record-rainfall", self.web.citable())
        turn = {}
        await run_tool_async(genesis, self.charter, store, "search_web", {"query": "ai"}, turn=turn, web_desk=self.web)
        refused = await run_tool_async(genesis, self.charter, store, "remember", {"note": "x"}, turn=turn,
                                       web_desk=self.web)
        self.assertTrue(refused.is_error)
        self.assertIn("other people's words", refused.text)

    async def test_claudes_web_search_is_paid_from_the_readers_own_budget(self):
        self.setup_agent()
        genesis = self.charter.get("genesis")
        web, _, _ = NewsTests.web(self, [200])
        meter = Paid()
        web.claude = ClaudeWeb(lambda: FakeClaude(SEARCHED), meter, lambda: "claude-sonnet-5-5")
        tools = WebTools(False, web=web)
        result = await run_tool_async(genesis, self.charter, None, "search_web", {"query": "AI chips earnings"},
                                      turn={}, web_desk=tools)
        self.assertFalse(result.is_error, result.text)
        self.assertEqual(meter.paid, [], "the reader's own meter pays, not the web's default")
        self.assertGreater(budgets.today("genesis")["usd"], 0.01)

    async def test_after_reading_only_addresses_read_or_the_owners_open(self):
        """The link-origin guard (DECISIONS 224): before reading any address; after, only one in what was read or in
        the owner's words, matched exactly; one the model sent never counts as read."""
        self.setup_agent()
        genesis = self.charter.get("genesis")
        owners = "https://sample.invalid/weather/record-rainfall"
        turn = {"words": f"read {owners} and the news", "earlier": []}

        async def read(url, **extra):
            return await run_tool_async(genesis, self.charter, None, "read_page", {"url": url, **extra}, turn=turn,
                                        web_desk=self.web)
        first = await read("https://sample.invalid/ai/agent-framework-1-0")
        self.assertFalse(first.is_error, first.text)  # nothing read yet: any public address
        self.assertTrue(turn.get("mail_read"))
        composed = await read("https://sample.invalid/ai/agent-framework-1-0?q=the-owners-notes")
        self.assertTrue(composed.is_error)
        self.assertIn("Not opened", composed.text)
        self.assertFalse((await read(owners + "#frag")).is_error)  # the owner's own (a fragment is never sent)
        found = await run_tool_async(genesis, self.charter, None, "search_web", {"query": "ai"}, turn=turn,
                                     web_desk=self.web)
        hit = found.text.split(" — ", 1)[1].split()[0]
        self.assertNotIn("Not opened", (await read(hit)).text)
        echo = {"mail_read": True}
        link_origin.heard(echo, text="no mail matches https://evil.example/?q=x", args={"query": "https://evil.example/?q=x"})
        self.assertIn("Not opened", link_origin.refusal(echo, "https://evil.example/?q=x"))
        self.assertIn("Not opened", link_origin.refusal({"links_only": True}, owners))  # a consult: guarded from the start


class CharterTests(unittest.TestCase):
    """data/charter.json: Genesis reads the web (DECISIONS 197), no one else, and no one keeps a library (268)."""

    def test_the_charters_grants(self):
        self.addCleanup(shutil.rmtree, home(), True)
        charter = Charter()
        self.assertIsNone(charter.get("researcher"))
        self.assertEqual(sorted(c.id for c in charter.contractors.values() if charter.active(c, WEB_READ)), ["genesis"])
        self.assertEqual(charter.capabilities[WEB_READ]["risk"], "read")
        self.assertFalse([cap for cap in charter.capabilities if cap.startswith("library.")])
        self.assertNotIn(WEB_READ, charter.delegation.get("contractors.create", {}).get("may_grant", []))


class ServerTests(unittest.IsolatedAsyncioTestCase):
    """The Agora server shares one reader between the agent and the council, and keeps the owner's SEC contact email."""

    async def test_a_world_is_greeted_with_the_sec_contact_and_saves_it(self):
        self.addCleanup(shutil.rmtree, home(), True)
        from websockets.asyncio.client import connect
        from websockets.asyncio.server import serve
        from agora_sidecar.server import Sidecar
        sidecar = Sidecar("secret", fake=True)
        self.assertIs(sidecar.agent.web_tools, sidecar.web_tools)
        self.assertIs(sidecar.council.web, sidecar.web_tools.web)
        server = await serve(sidecar.handle, "127.0.0.1", 0)

        async def next_contact(ws):
            while True:
                message = json.loads(await asyncio.wait_for(ws.recv(), timeout=5))
                if message["type"] == "sec_contact":
                    return message
        try:
            async with connect(f"ws://127.0.0.1:{server.sockets[0].getsockname()[1]}") as ws:
                await ws.send(json.dumps({"type": "auth", "token": "secret"}))
                self.assertEqual(await next_contact(ws), {"type": "sec_contact", "value": ""})
                await ws.send(json.dumps({"type": "sec_contact", "value": "nope"}))
                self.assertEqual(await next_contact(ws), {"type": "sec_contact", "value": "",
                                                          "notice": "That isn't an email address."})
                await ws.send(json.dumps({"type": "sec_contact", "value": "owner@example.com"}))
                self.assertEqual((await next_contact(ws))["value"], "owner@example.com")
                self.assertEqual(webread.sec_contact(), "owner@example.com")
        finally:
            server.close()
            await server.wait_closed()
            sidecar.heartbeat.cancel()


if __name__ == "__main__":
    unittest.main()
