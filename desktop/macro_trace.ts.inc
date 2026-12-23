// Embedded only in a temporary Studio debug run.
  const frames: {row: number, turn: number, status: string, changed: boolean, before: string, after: string, subject: string, argument: string}[] = [];
  let truncated = false;
  let current = 0;
  let prior = "";
  const clip = (s: string) => s.length <= 300 ? s : s.slice(0, 150).replace(/[\uD800-\uDBFF]$/, "") + " … " + s.slice(-150).replace(/^[\uDC00-\uDFFF]/, "");
  function record(row: number, status: string, before: string, after: string, turn = 0, subject = "", argument = "") {
    if (frames.length >= 200) { truncated = true; return; }
    const changed = before !== after;
    // Show the first difference even when a substitution is in the middle of a long selection.
    if (changed && before.length > 300 && after.length > 300) {
      let start = 0;
      while (start < before.length && before[start] === after[start]) start++;
      if (start > 145) {
        const nearby = (s: string) => "… " + s.slice(start-100, start+180).replace(/^[\uDC00-\uDFFF]/, "").replace(/[\uD800-\uDBFF]$/, "") + (start+180 < s.length ? " …" : "");
        before = nearby(before);
        after = nearby(after);
      }
    }
    frames.push({row, turn, status, changed, before: clip(before), after: clip(after), subject: clip(subject), argument: clip(argument)});
  }
  function result(failure = "") {
    return JSON.stringify({frames, truncated, failure});
  }
  try {
