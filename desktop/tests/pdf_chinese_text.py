"""Check the six-page procurement fixture exported by MarkDocX.

Run with Python and pypdf, passing one or both theme exports. The fixture
contains six regional tables and uses full-width punctuation in the terms.
"""
import re
from pathlib import Path
import sys

from pypdf import PdfReader


def verify(path):
    # Check the actual xref before any reader can silently repair offsets.
    data = Path(path).read_bytes()
    start = int(data.rsplit(b"startxref", 1)[1].split()[0])
    rows = data[start:].splitlines()
    assert rows[0] == b"xref"
    count = int(rows[1].split()[1])
    assert rows[count + 2] == b"trailer"
    for number, row in enumerate(rows[2:count + 2]):
        offset, generation, kind = row.split()
        if kind == b"n":
            assert data.startswith(f"{number} {int(generation)} obj".encode(), int(offset)), number
    pdf = PdfReader(path, strict=True)
    assert len(pdf.pages) == 6, path
    raw = [page.extract_text() for page in pdf.pages]
    for phrase in ("单价（元） 金额（元）", "送货计划，标明品名、数量", "封箱胶带 "):
        assert sum(page.count(phrase) for page in raw) == 6, (path, phrase)
    pages = [re.sub(r"\s+", "", page) for page in raw]
    for number, page in enumerate(pages, 1):
        assert "采购部" in page and f"内部审阅{number}" in page, (path, number)
        assert "/gid" not in page and "\ufffd" not in page, (path, number)
    text = "".join(pages)
    for phrase in ("单价（元）", "金额（元）", "工作日", "送货计划，标明品名、数量", "付款安排"):
        assert text.count(phrase) == 6, (path, phrase, text.count(phrase))
    for region in ("华东", "华南", "华北", "华中", "西南", "西北"):
        assert text.count(region + "小计") == 1, (path, region)
    return pages


if __name__ == "__main__":
    if len(sys.argv) < 2:
        raise SystemExit("Pass the procurement report PDF export(s)")
    expected = verify(sys.argv[1])
    for filename in sys.argv[2:]:
        assert verify(filename) == expected, filename
