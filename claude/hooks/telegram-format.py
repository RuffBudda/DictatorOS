#!/usr/bin/env python3
"""Convert Claude's Markdown (stdin) to Telegram-flavoured HTML (stdout).

Telegram only understands a few tags (b, i, s, code, pre, a, blockquote) and
has no headings, lists or tables, so those are rewritten as plain text shapes.

Telegram caps a message at 4096 characters, so long replies are split into
several messages on paragraph boundaries. Chunks are written separated by the
ASCII record separator (0x1e).
Usage: telegram-format.py [chunk_chars] [max_chunks]
"""
import html
import re
import sys

CHUNK = int(sys.argv[1]) if len(sys.argv) > 1 else 3500
MAX_CHUNKS = int(sys.argv[2]) if len(sys.argv) > 2 else 4


def split(src):
    """Split Markdown into pieces of at most CHUNK chars, keeping code fences balanced."""
    pieces, cur = [], ""
    for para in re.split(r"(\n\s*\n)", src):
        while len(para) > CHUNK:  # one oversized paragraph: cut on a line or word
            room = CHUNK - len(cur)
            cut = max(para.rfind("\n", 0, room), para.rfind(" ", 0, room))
            if cut <= 0:
                if cur:
                    pieces.append(cur)
                    cur = ""
                    continue
                cut = CHUNK
            pieces.append(cur + para[:cut])
            cur, para = "", para[cut:].lstrip()
        if len(cur) + len(para) > CHUNK and cur.strip():
            pieces.append(cur)
            cur = para.lstrip()
        else:
            cur += para
    if cur.strip():
        pieces.append(cur)

    out, carry = [], False
    for p in pieces:
        p = p.strip("\n")
        if carry:  # previous piece ended inside a code block
            p = "```\n" + p
        carry = p.count("```") % 2 == 1
        if carry:
            p += "\n```"
        out.append(p)
    if len(out) > MAX_CHUNKS:
        out = out[:MAX_CHUNKS]
        out[-1] += "\n\n… (cut off here; the full reply is in T3 Code)"
    return out


def convert(src):
    stash = []

    def keep(rendered):
        stash.append(rendered)
        return f"\x00{len(stash) - 1}\x00"

    def fence(m):
        return keep("<pre>" + html.escape(m.group(2).strip("\n"), quote=False) + "</pre>")

    # Fenced code blocks; an unclosed fence runs to the end.
    src = re.sub(r"```([^\n`]*)\n(.*?)(?:```|\Z)", fence, src, flags=re.S)
    src = re.sub(r"`([^`\n]+)`", lambda m: keep("<code>" + html.escape(m.group(1), quote=False) + "</code>"), src)

    out = []
    for line in src.split("\n"):
        s = line.rstrip()
        if re.fullmatch(r"\s*([-*_])\s*(\1\s*){2,}", s):  # horizontal rule
            continue
        if re.fullmatch(r"\s*\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)*\|?\s*", s) and "-" in s and "|" in s:
            continue  # table separator row
        if s.strip().startswith("|") and s.strip().endswith("|") and s.count("|") >= 2:
            cells = [c.strip() for c in s.strip().strip("|").split("|")]
            s = " — ".join(c for c in cells if c)
        quote = re.match(r"\s*>\s?(.*)", s)
        if quote:
            s = "▎ " + quote.group(1)
        heading = re.match(r"\s*#{1,6}\s+(.*)", s)
        if heading:
            s = "**" + heading.group(1).strip().strip("*") + "**"
        s = re.sub(r"^(\s*)[-*+]\s+\[[ xX]\]\s+", r"\1☐ ", s)
        s = re.sub(r"^(\s*)[-*+]\s+", r"\1• ", s)
        out.append(s)
    text = "\n".join(out)

    # Images and links: keep the label, link only real web addresses.
    text = re.sub(r"!\[([^\]]*)\]\([^)]*\)", r"\1", text)
    links = []

    def link(m):
        label, url = m.group(1), m.group(2).strip()
        if re.match(r"https?://", url):
            links.append((label, url))
            return f"\x01{len(links) - 1}\x01"
        return label

    text = re.sub(r"\[([^\]]+)\]\(([^)\s]+)\)", link, text)

    text = html.escape(text, quote=False)
    text = re.sub(r"\*\*(?=\S)(.+?)(?<=\S)\*\*", r"<b>\1</b>", text)
    text = re.sub(r"__(?=\S)(.+?)(?<=\S)__", r"<b>\1</b>", text)
    text = re.sub(r"(?<![\w*])\*(?=[^\s*])([^*\n]+?)(?<=[^\s*])\*(?![\w*])", r"<i>\1</i>", text)
    text = re.sub(r"~~(?=\S)(.+?)(?<=\S)~~", r"<s>\1</s>", text)

    text = re.sub(
        r"\x01(\d+)\x01",
        lambda m: '<a href="{}">{}</a>'.format(
            html.escape(links[int(m.group(1))][1], quote=True),
            html.escape(links[int(m.group(1))][0], quote=False),
        ),
        text,
    )
    text = re.sub(r"\x00(\d+)\x00", lambda m: stash[int(m.group(1))], text)
    return re.sub(r"\n{3,}", "\n\n", text).strip()


source = sys.stdin.read().strip()
sys.stdout.write("\x1e".join(convert(p) for p in split(source)) if source else "")
