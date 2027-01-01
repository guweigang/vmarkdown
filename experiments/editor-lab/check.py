from pathlib import Path
from statistics import median
import re
for engine in ("CodeEdit","Scintilla"):
    logs = [(Path(f"round{i}")/(engine+".log")).read_text() for i in (1,2,3)]
    for text in logs:
        assert "DONE" in text and "=false" not in text.replace("key=false",""),text[:1600]
        for phrase,n in [('both=true',12),('intact=true',8),('found=true',2),('document=true',1),('cancelSelection=true selected=2',1),('undoReplace=true',1),('undo=true',1),('fold 1 then 0',1),('commit=true',1),('cancel=true',1)]:
            assert text.count(phrase)==n,(engine,phrase,text.count(phrase))
    print(engine)
    for field in ('load=', 'p50=', 'p95=', 'ms=', 'RSS'):
        pattern = r'(\d+)\s+maximum resident' if field=='RSS' else field+r'([\d.]+)'
        rows=[list(map(float,re.findall(pattern,t))) for t in logs]
        print(field, [round(median(v)/(1048576 if field=='RSS' else 1),2) for v in zip(*rows)])
