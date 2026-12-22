#!/usr/bin/env python3
"""Builds the generated parts of site/: the changelog, guides, docs, feed, sitemap and robots.txt.

    Scripts/build-site.py            write everything
    Scripts/build-site.py --check    fail if anything is out of date

CHANGELOG.md and docs/ are the sources. Scripts/sync-site-docs.sh runs this, and
Scripts/release.sh runs that, so a release cannot leave the site behind. In site/index.html only
the parts between "generated:" comments are touched. Standard library only.
"""
import datetime, html, json, pathlib, re, subprocess, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SITE, URL = ROOT / "site", "https://codexremote.io"
REPO = "https://github.com/PandelisZ/codex-remote"
NAME = "Codex Remote"

# source, address, name in lists, title for search results, description
GUIDES = [
    ("docs/guides/claude-code-on-a-server.md", "/guides/claude-code-on-a-server/", "Run Claude Code on a server",
     "How to run Claude Code on a VPS",
     "Keep Claude Code running on a VPS and reach it from your phone: install, sign-in, Remote Control as a service, and the mistakes to avoid."),
    ("docs/guides/codex-on-a-remote-server.md", "/guides/codex-on-a-remote-server/", "Run Codex on a server",
     "How to run Codex on a remote server over SSH",
     "Connect the Codex app to a remote server over SSH: the SSH config it reads, installing and signing in to Codex, and what to check when the host does not appear."),
]
DOCS = [
    ("docs/agents.md", "/docs/agents/", "Codex and Claude Code", "How Codex and Claude Code connect to a remote machine",
     "Codex connects in over SSH and Claude Code dials out. What each one needs on a server, how sign-in works, and which MCP servers can travel."),
    ("docs/projects.md", "/docs/projects/", "Sending a project", "Send a project and its .env files to a server",
     "How codex-remote push clones or copies a project to a machine, carries the .env files Git leaves behind, and gives the machine access to GitHub."),
    ("docs/mcp.md", "/docs/mcp/", "Agent access (MCP)", "Let an AI agent manage its own servers over MCP",
     "Connect Claude Code or Codex to the Codex Remote MCP server. Every tool, what each permission allows, and what the limits do not protect you from."),
    ("docs/adding-a-provider.md", "/docs/adding-a-provider/", "Adding a cloud", "Add a cloud provider to Codex Remote",
     "Reference for provider folders: provider.json, the OpenTofu files, catalogues, custom Swift providers, and what the checker refuses."),
    ("docs/registry.md", "/docs/registry/", "Hosting a registry", "Host your own provider registry",
     "The format of the Codex Remote provider registry, how remote OpenTofu files are pinned to a hash, and how to host a private list."),
    ("docs/architecture.md", "/docs/architecture/", "Architecture", "How Codex Remote works",
     "How Codex Remote creates servers with OpenTofu, keeps SSH tunnels private, stores credentials, and avoids changing files it does not own."),
]
# as above, then the day it was published and what its picture shows. The picture is site/img/blog/<last part of the address>.webp
POSTS = [
    ("docs/blog/claude-code-remote-control.md", "/blog/claude-code-remote-control/", "Claude Code Remote Control",
     "Claude Code Remote Control: setup, phone and fixes",
     "Control Claude Code from your phone or browser. The three ways to turn it on, what stops it, how it differs from the web version, and fixes for common errors.",
     "2026-12-22", "A cream server slab pulled out of a dark red wall, with a blank phone standing on it"),
    ("docs/blog/codex-vs-claude-code-remote.md", "/blog/codex-vs-claude-code-remote/", "Codex vs Claude Code, remotely",
     "Codex vs Claude Code on a remote machine",
     "Codex connects in over SSH. Claude Code dials out. What that means for your phone, your sign-in, your ports and whether your Mac can be off.",
     "2026-12-22", "Two cream server slabs side by side in a dark red wall, one cable going in and one going out"),
    ("docs/blog/claude-code-worktrees.md", "/blog/claude-code-worktrees/", "Claude Code worktrees",
     "Claude Code worktrees: run parallel sessions",
     "Run several Claude Code sessions in one repository with git worktrees. How to start them, bring your .env files along, and what they still share.",
     "2026-12-22", "Three thin cream slabs fanning out of one slot in a dark red wall"),
    ("docs/blog/codex-remote-control.md", "/blog/codex-remote-control/", "Codex remote control",
     "Codex remote control: phone, SSH and Linux",
     "Use Codex from your phone, connect it to a server over SSH, or try the experimental Linux command. What each one does, and what to check when it fails.",
     "2026-12-22", "A cream server slab joined by cables to a blank laptop and a blank phone"),
    ("docs/blog/claude-code-ssh-tmux.md", "/blog/claude-code-ssh-tmux/", "Claude Code over SSH",
     "Claude Code over SSH: keep it running with tmux",
     "Use Claude Code on a server over SSH and keep it going when the connection drops. The tmux commands, signing in without a browser, and when to use a service.",
     "2026-12-22", "An unplugged cable in front of a cream server slab whose green light is still on"),
    ("docs/blog/claude-code-sandbox.md", "/blog/claude-code-sandbox/", "Claude Code sandbox",
     "Claude Code sandbox, container or separate machine",
     "What Claude Code's sandbox limits, what it leaves open, what --dangerously-skip-permissions really does, and when a separate machine is the better answer.",
     "2026-12-22", "A cream server slab alone in a clear glass box, away from a dark red wall"),
    ("docs/blog/install-claude-code-ubuntu.md", "/blog/install-claude-code-ubuntu/", "Install on Ubuntu",
     "How to install Claude Code on Ubuntu",
     "Install Claude Code on Ubuntu Desktop, Ubuntu Server or WSL with one command, sign in without a browser, and fix command not found and root errors.",
     "2026-12-22", "A cream server slab about to slide into the one empty slot in a dark red wall"),
]
PAGES = GUIDES + DOCS + [p[:5] for p in POSTS]
ADDRESS = {src: url for src, url, *_ in PAGES}

esc = html.escape


def link(target, src):
    """A link in a Markdown file, as an address that works on the site."""
    if re.match(r"[a-z]+:|#", target):
        return target.replace(URL, "") or "/" if target.startswith(URL + "/") else target
    path, _, frag = target.partition("#")
    full = (ROOT / src).parent.joinpath(path).resolve().relative_to(ROOT).as_posix()
    return (ADDRESS.get(full) or f"{REPO}/blob/main/{full}") + ("#" + frag if frag else "")


def inline(text, src):
    kept = []
    def keep(value):
        kept.append(value); return f"\0{len(kept) - 1}\0"
    text = re.sub(r"`([^`]+)`", lambda m: keep(f"<code>{esc(m[1], False)}</code>"), text)
    text = re.sub(r"<(https?://[^>]+)>", lambda m: keep(f'<a href="{esc(link(m[1], src))}">{esc(m[1])}</a>'), text)
    text = esc(text, False)
    text = re.sub(r"\[([^\]]+)\]\(([^)\s]+)\)", lambda m: f'<a href="{esc(link(m[2], src))}">{m[1]}</a>', text)
    text = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", text)
    text = re.sub(r"(?<![\w*])\*([^*\s][^*]*)\*", r"<em>\1</em>", text)
    while "\0" in text:
        text = re.sub(r"\0(\d+)\0", lambda m: kept[int(m[1])], text)
    return text


def slug(text):
    return re.sub(r"[^\w\- ]", "", re.sub(r"[`*]", "", text).lower()).strip().replace(" ", "-")


ITEM = re.compile(r"(?:- |\d+\. )")


def markdown(text, src):
    """The Markdown this repository uses: headings, lists, tables, code and paragraphs."""
    lines, out, i = re.sub(r"<!--.*?-->", "", text, flags=re.S).split("\n"), [], 0
    while i < len(lines):
        line = lines[i]
        if not line.strip():
            i += 1
        elif line.startswith("```"):
            end = next(k for k in range(i + 1, len(lines)) if lines[k].startswith("```"))
            out.append('<pre tabindex="0"><code>' + esc("\n".join(lines[i + 1:end]), False) + "</code></pre>"); i = end + 1
        elif m := re.match(r"(#{1,4}) (.+)", line):
            n = len(m[1]); out.append(f'<h{n} id="{slug(m[2])}">{inline(m[2], src)}</h{n}>'); i += 1
        elif line.startswith("> "):
            quote = []
            while i < len(lines) and lines[i].startswith(">"):
                quote.append(lines[i].lstrip("> ").strip()); i += 1
            out.append("<blockquote><p>" + inline(" ".join(quote), src) + "</p></blockquote>")
        elif line.startswith("|"):
            rows = []
            while i < len(lines) and lines[i].startswith("|"):
                rows.append([c.strip() for c in re.split(r"(?<!\\)\|", lines[i].strip().strip("|"))]); i += 1
            head = "".join(f'<th scope="col">{inline(c, src)}</th>' if c else "<td></td>" for c in rows[0])
            body = "".join("<tr>" + "".join(f"<td>{inline(c, src)}</td>" for c in r) + "</tr>" for r in rows[2:])
            out.append(f'<div class="table" tabindex="0"><table><thead><tr>{head}</tr></thead><tbody>{body}</tbody></table></div>')
        elif ITEM.match(line):
            tag, items = ("ul" if line[0] == "-" else "ol"), []
            while i < len(lines) and (ITEM.match(lines[i]) or lines[i].startswith("  ")):
                if ITEM.match(lines[i]): items.append(ITEM.sub("", lines[i], count=1))
                else: items[-1] += " " + lines[i].strip()
                i += 1
            out.append(f"<{tag}>" + "".join(f"<li>{inline(t, src)}</li>" for t in items) + f"</{tag}>")
        else:
            para = []
            while i < len(lines) and lines[i].strip() and not re.match(r"```|#{1,4} |\||> ", lines[i]) and not (para and ITEM.match(lines[i])):
                para.append(lines[i].strip()); i += 1
            out.append("<p>" + inline(" ".join(para), src) + "</p>")
    return "\n".join(out)


def changed(*sources):
    """The day a source last changed, for the sitemap."""
    git = lambda *a: subprocess.run(["git", "-C", str(ROOT), *a], capture_output=True, text=True).stdout.strip()
    if git("status", "--porcelain", "--", *sources):
        return datetime.date.today().isoformat()
    return git("log", "-1", "--format=%cs", "--", *sources) or datetime.date.today().isoformat()


def ld(*things):
    data = {"@context": "https://schema.org", "@graph": list(things)}
    return '<script type="application/ld+json">' + json.dumps(data, ensure_ascii=False).replace("</", "<\\/") + "</script>"


def crumbs(*steps):
    return {"@type": "BreadcrumbList", "itemListElement": [
        {"@type": "ListItem", "position": n, "name": name, "item": URL + path} for n, (name, path) in enumerate(steps, 1)]}


def page(path, title, description, body, data="", extra="", current="", image="/img/og.png"):
    nav = "".join(f'<a href="{p}"{" aria-current=" + chr(34) + "page" + chr(34) if p == current else ""}>{n}</a>'
                  for n, p in [("Guides", GUIDES[0][1]), ("Docs", "/docs/"), ("Blog", "/blog/"), ("Changelog", "/changelog/"), ("GitHub", REPO)])
    canonical = f'<link rel="canonical" href="{URL}{path}">\n<meta property="og:url" content="{URL}{path}">' if path else '<meta name="robots" content="noindex">'
    return f"""<!DOCTYPE html>
<!-- Generated by Scripts/build-site.py. Edit the source, not this file. -->
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{esc(title)}</title>
<meta name="description" content="{esc(description)}">
<meta name="theme-color" content="#2a060e">
{canonical}
<link rel="icon" type="image/png" href="/img/app-icon.png">
<link rel="apple-touch-icon" href="/img/app-icon.png">
<meta property="og:site_name" content="{NAME}">
<meta property="og:type" content="article">
<meta property="og:title" content="{esc(title)}">
<meta property="og:description" content="{esc(description)}">
<meta property="og:image" content="{URL}{image}">
<meta name="twitter:card" content="summary_large_image">
{extra}<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Host+Grotesk:wght@400;500;700;800&display=swap">
<link rel="stylesheet" href="/css/page.css">
{data}
</head>
<body>
<nav class="bar" aria-label="Main"><div class="in"><a class="home" href="/"><img src="/img/app-icon.png" width="34" height="34" alt="">{NAME}</a>{nav}</div></nav>
{body}
<footer><div class="in"><div><b>One click to a working machine</b><pre><code>brew install --cask pandelisz/tap/codex-remote</code></pre>
<p>Free and open source, for Apple silicon Macs on macOS 15 or later.</p>
<p>{NAME} is an independent project. It is not affiliated with, endorsed by or supported by OpenAI or Anthropic. Codex, ChatGPT, Claude and Claude Code are trademarks of their owners.</p></div>
<nav aria-label="Project"><a href="/">Home</a><a href="/docs/">Docs</a><a href="/blog/">Blog</a><a href="/changelog/">Changelog</a><a href="{REPO}">GitHub</a><a href="{REPO}/issues">Issues</a></nav></div></footer>
</body>
</html>
"""


def side(current):
    group = lambda name, pages: f"<b>{name}</b><ul>" + "".join(
        f'<li><a href="{u}"{" aria-current=" + chr(34) + "page" + chr(34) if u == current else ""}>{esc(n)}</a></li>' for _, u, n, *_ in pages) + "</ul>"
    return f'<nav class="side" aria-label="Guides and docs">{group("Guides", GUIDES)}{group("Blog", POSTS) if current.startswith("/blog/") else group("Docs", DOCS)}</nav>'


def day(iso):
    d = datetime.date.fromisoformat(iso)
    return f'<time datetime="{iso}">{d.day} {d:%B %Y}</time>'


ORG = {"@type": "Organization", "@id": URL + "/#org", "name": NAME, "url": URL + "/", "logo": URL + "/img/app-icon.png", "sameAs": [REPO],
       "description": "An independent open-source project. Not affiliated with OpenAI or Anthropic."}


def art(url, alt, eager=False):
    name = url.strip("/").split("/")[-1]
    return f'<img src="/img/blog/{name}.webp" width="1536" height="864" alt="{esc(alt)}"{"" if eager else chr(32) + "loading=" + chr(34) + "lazy" + chr(34)}>'


def blog(files):
    for src, url, name, title, description, published, alt in POSTS:
        photo = "/img/blog/" + url.strip("/").split("/")[-1] + ".jpg"
        post = {"@type": "BlogPosting", "headline": title, "description": description, "url": URL + url, "mainEntityOfPage": URL + url, "image": URL + photo,
                "datePublished": published, "dateModified": max(published, changed(src)), "author": ORG, "publisher": {"@id": ORG["@id"]}, "isPartOf": {"@id": URL + "/#site"}}
        text = markdown((ROOT / src).read_text(), src)
        text = text.replace("</h1>", f'</h1><p class="when">{day(published)}</p><figure>{art(url, alt, True)}</figure>', 1)
        body = f'<div class="in read">{side(url)}<main><article class="post">{text}<p class="source"><a href="{REPO}/blob/main/{src}">Improve this page on GitHub</a></p></article></main></div>'
        files[url.strip("/") + "/index.html"] = page(url, f"{title} | {NAME}", description, body, ld(post, crumbs(("Home", "/"), ("Blog", "/blog/"), (name, url))), FEED, "/blog/", photo)
    first, *rest = POSTS
    card = lambda p, eager=False: f'<li><a href="{p[1]}">{art(p[1], p[6], eager)}<span><strong>{esc(p[3])}</strong><em>{esc(p[4])}</em>{day(p[5])}</span></a></li>'
    files["blog/index.html"] = page("/blog/", f"Blog: Codex and Claude Code on remote machines | {NAME}",
        "Tutorials for running Codex and Claude Code away from your laptop: Remote Control, SSH, tmux, worktrees, sandboxes and servers.",
        f'<header class="top"><div class="in"><h1>Work from anywhere</h1><p>Tutorials for running Codex and Claude Code on machines that stay on.</p></div></header><main class="in"><ul class="posts">{card(first, True)}{"".join(map(card, rest))}</ul></main>',
        ld({"@type": "Blog", "name": f"{NAME} blog", "url": URL + "/blog/", "publisher": ORG, "blogPost": [{"@type": "BlogPosting", "headline": p[3], "url": URL + p[1], "datePublished": p[5]} for p in POSTS]}, crumbs(("Home", "/"), ("Blog", "/blog/"))), FEED, "/blog/")
    entries = "".join(f'  <entry>\n    <title>{esc(p[3])}</title>\n    <id>{URL}{p[1]}</id>\n    <link href="{URL}{p[1]}"/>\n    <updated>{p[5]}T12:00:00Z</updated>\n    <summary>{esc(p[4])}</summary>\n  </entry>\n' for p in POSTS)
    files["blog/feed.xml"] = f'<?xml version="1.0" encoding="utf-8"?>\n<feed xmlns="http://www.w3.org/2005/Atom">\n  <title>{NAME} blog</title>\n  <id>{URL}/blog/</id>\n  <link href="{URL}/blog/"/>\n  <link rel="self" href="{URL}/blog/feed.xml"/>\n  <updated>{max(p[5] for p in POSTS)}T12:00:00Z</updated>\n  <author><name>{NAME}</name></author>\n{entries}</feed>\n'


FEED = f'<link rel="alternate" type="application/atom+xml" title="{NAME} blog" href="/blog/feed.xml">\n'


def releases():
    found = []
    for block in re.split(r"\n## ", (ROOT / "CHANGELOG.md").read_text())[1:]:
        head, body = block.split("\n", 1)
        m = re.match(r"(\d+\.\d+\.\d+) \((\d+ \w+ \d{4})\)$", head.strip())
        if not m:
            sys.exit(f'CHANGELOG.md: write "{head}" as "1.2.3 (4 May 2026)"')
        found.append((m[1], m[2], datetime.datetime.strptime(m[2], "%d %B %Y").date(), body.strip()))
    return found


SHOTS = {"0.6.0": '<figure class="shots"><img src="/img/05-empty-state.png" width="768" height="1104" alt="The first-run window asks where your machine should run and shows a button for each cloud with its logo."><img src="/img/06-setup.png" width="1000" height="564" alt="The New Machine window shows each step while a sample machine is set up."></figure>'}


def changelog_page(items):
    parts = []
    for version, day, iso, body in items:
        says = re.match(r"\*\*(.+?)\*\*\n", body + "\n")
        lead = f'<p class="says">{inline(says[1], "CHANGELOG.md")}</p>' if says else ""
        rest = markdown(body[says.end():] if says else body, "CHANGELOG.md")
        rest = re.sub(r'<h3 id="([^"]+)">', rf'<h3 id="v{version}-\1">', rest)
        parts.append(f'<section class="release" id="v{version}"><header><h2><a href="#v{version}">{version}</a></h2><p><time datetime="{iso}">{day}</time></p><p><a href="{REPO}/releases/tag/v{version}">Download</a></p></header>\n<div class="body">{lead}{SHOTS.get(version, "")}{rest}</div></section>')
    body = f'<main><header class="top"><div class="in"><h1>Changelog</h1><p>What changed in each release of {NAME}, newest first. The latest is {items[0][0]}, from {items[0][1]}. <a href="/changelog/feed.xml">Follow the feed</a>.</p></div></header>\n<div class="in">' + "\n".join(parts) + "</div></main>"
    return page("/changelog/", f"{NAME} changelog: what is new in {items[0][0]}",
                f"Every {NAME} release, newest first. Version {items[0][0]} ({items[0][1]}): " + re.sub(r"[*`]", "", items[0][3].split("\n")[0]),
                body, ld(crumbs(("Home", "/"), ("Changelog", "/changelog/"))),
                f'<link rel="alternate" type="application/atom+xml" title="{NAME} releases" href="/changelog/feed.xml">\n', "/changelog/")


def feed(items):
    entries = "".join(f"""  <entry>
    <title>{NAME} {v}</title>
    <id>{URL}/changelog/#v{v}</id>
    <link href="{URL}/changelog/#v{v}"/>
    <updated>{iso}T12:00:00Z</updated>
    <content type="html">{esc(re.sub(r'href="/', f'href="{URL}/', markdown(body, "CHANGELOG.md")))}</content>
  </entry>
""" for v, _, iso, body in items)
    return f"""<?xml version="1.0" encoding="utf-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <title>{NAME} releases</title>
  <id>{URL}/changelog/</id>
  <link href="{URL}/changelog/"/>
  <link rel="self" href="{URL}/changelog/feed.xml"/>
  <updated>{items[0][2]}T12:00:00Z</updated>
  <author><name>{NAME}</name></author>
{entries}</feed>
"""


def home(items):
    text = (SITE / "index.html").read_text()
    plus = '<svg viewBox="0 0 18 18" aria-hidden="true"><path d="M9 2v14M2 9h14" stroke="currentColor" stroke-width="2" stroke-linecap="round"/></svg>'
    older = "\n".join(f"<details><summary>{v} <span>{day}</span>{plus}</summary>{markdown(body, 'CHANGELOG.md')}</details>" for v, day, _, body in items[1:])
    app = {"@type": "SoftwareApplication", "@id": URL + "/#app", "name": NAME, "url": URL + "/",
           "description": "A Mac menu bar app that creates a server on your own cloud account and sets up Codex and Claude Code on it.",
           "applicationCategory": "DeveloperApplication", "operatingSystem": "macOS 15 or later, Apple silicon",
           "softwareVersion": items[0][0], "datePublished": str(items[-1][2]), "dateModified": str(items[0][2]),
           "downloadUrl": REPO + "/releases/latest", "releaseNotes": URL + "/changelog/", "license": "https://opensource.org/license/mit",
           "image": URL + "/img/app-icon.png", "screenshot": URL + "/img/02-expanded.png", "isAccessibleForFree": True,
           "offers": {"@type": "Offer", "price": "0", "priceCurrency": "USD"}, "sameAs": [REPO]}
    site = {"@type": "WebSite", "@id": URL + "/#site", "name": NAME, "alternateName": "codexremote.io", "url": URL + "/", "publisher": {"@id": ORG["@id"]}}
    for name, value in (("older", older), ("data", ld(ORG, site, app))):
        text, n = re.subn(rf"(<!-- generated:{name} -->).*?(<!-- /generated:{name} -->)", lambda m: f"{m[1]}\n{value}\n{m[2]}", text, flags=re.S)
        if n != 1:
            sys.exit(f"site/index.html: expected one generated:{name} block")
    return text


def build():
    items, files = releases(), {}
    if (version := (ROOT / "VERSION").read_text().strip()) != items[0][0]:
        sys.exit(f"CHANGELOG.md starts at {items[0][0]} but VERSION is {version}. Add an entry for {version} first.")
    files["index.html"] = home(items)
    files["changelog/index.html"], files["changelog/feed.xml"] = changelog_page(items), feed(items)
    for src, url, name, title, description in GUIDES + DOCS:
        guide = url.startswith("/guides/")
        article = {"@type": "Article" if guide else "TechArticle", "datePublished": "2026-12-22", "image": URL + "/img/og.png", "headline": title, "description": description, "url": URL + url, "dateModified": changed(src),
                   "author": ORG, "publisher": {"@id": ORG["@id"]}, "isPartOf": {"@id": URL + "/#site"}, "about": {"@id": URL + "/#app"}}
        trail = crumbs(("Home", "/"), (name, url)) if guide else crumbs(("Home", "/"), ("Docs", "/docs/"), (name, url))
        body = f'<div class="in read">{side(url)}<main><article>{markdown((ROOT / src).read_text(), src)}<p class="source"><a href="{REPO}/blob/main/{src}">Improve this page on GitHub</a></p></article></main></div>'
        files[url.strip("/") + "/index.html"] = page(url, f"{title} | {NAME}", description, body, ld(article, trail), current=GUIDES[0][1] if guide else "/docs/")
    rows = lambda pages: '<ul class="links">' + "".join(f'<li><a href="{u}">{esc(t)}</a><p>{esc(d)}</p></li>' for _, u, _, t, d in pages) + "</ul>"
    files["docs/index.html"] = page("/docs/", f"Documentation | {NAME}", f"Guides and reference for {NAME}: running Codex and Claude Code on your own servers, sending projects, agent access over MCP, and adding clouds.",
        f'<div class="in read">{side("/docs/")}<main><article><h1>Documentation</h1><p>How to put Codex and Claude Code on your own servers, with {NAME} or by hand.</p><h2 id="guides">Guides</h2>{rows(GUIDES)}<h2 id="reference">Reference</h2>{rows(DOCS)}</article></main></div>',
        ld(crumbs(("Home", "/"), ("Docs", "/docs/"))), current="/docs/")
    blog(files)
    files["404.html"] = page("", f"Page not found | {NAME}", "This page does not exist.",
        '<div class="in read"><main><article><h1>There is no machine here</h1><p>This page does not exist, or it has moved. Try the <a href="/">homepage</a>, the <a href="/docs/">docs</a> or the <a href="/changelog/">changelog</a>.</p></article></main></div>')
    dated = [("/", changed("site/index.html", "CHANGELOG.md")), ("/changelog/", changed("CHANGELOG.md")), ("/docs/", changed("docs")), ("/blog/", changed("docs/blog"))] + [(u, changed(s)) for s, u, *_ in PAGES]
    files["sitemap.xml"] = '<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n' + "".join(f"  <url><loc>{URL}{u}</loc><lastmod>{d}</lastmod></url>\n" for u, d in dated) + "</urlset>\n"
    files["robots.txt"] = f"# Everyone is welcome, AI assistants included. A summary for them is at {URL}/llms.txt\nUser-agent: *\nAllow: /\n\nSitemap: {URL}/sitemap.xml\n"
    return files


if __name__ == "__main__":
    files, stale = build(), []
    undated = lambda t: re.sub(r'<lastmod>[^<]*|"dateModified": "[^"]*"', "", t)
    for name, text in files.items():
        path = SITE / name
        if "--check" in sys.argv:
            if not path.exists() or undated(path.read_text()) != undated(text): stale.append(name)
        else:
            path.parent.mkdir(parents=True, exist_ok=True); path.write_text(text)
    if stale:
        sys.exit("Out of date, run Scripts/sync-site-docs.sh: " + ", ".join(stale))
    print(f"✓ {len(files)} generated site files {'are up to date' if '--check' in sys.argv else 'written'}")
