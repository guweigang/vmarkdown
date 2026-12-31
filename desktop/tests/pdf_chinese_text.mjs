// Run with Node and pdfjs-dist on the same six-page fixture as pdf_chinese_text.py.
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { getDocument } from "pdfjs-dist/legacy/build/pdf.mjs";

const paths = process.argv.slice(2);
assert(paths.length, "Pass the procurement PDF export(s)");
for (const path of paths) {
  const job = getDocument({ data: new Uint8Array(await readFile(path)), useSystemFonts: false });
  try {
    const pdf = await job.promise;
    assert.equal(pdf.numPages, 6);
    const items = [];
    for (let i = 1; i <= pdf.numPages; i++) {
      const page = await pdf.getPage(i);
      const content = await page.getTextContent();
      items.push(...content.items.map(item => item.str || ""));
    }
    // Browser find must not need whitespace removal or crossing positioned spans.
    for (const phrase of ["单价（元）", "金额（元）", "工作日", "送货计划，标明品名、数量", "封箱胶带"]) {
      assert.equal(items.filter(text => text.includes(phrase)).length, 6, phrase);
    }
    assert(items.join("").includes("封箱胶带 14 17 238"));
  } finally {
    await job.destroy();
  }
}
