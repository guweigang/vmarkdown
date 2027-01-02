"""Create the purchase example and a workbook with a missing formula cache."""
import csv
from pathlib import Path
from xml.sax.saxutils import escape
from zipfile import ZipFile, ZIP_DEFLATED
import sys

ns = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main'
rel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'
pkg = 'http://schemas.openxmlformats.org/package/2006/relationships'
with Path(__file__).with_name('purchase.csv').open(encoding='utf8') as f:
    data = list(csv.reader(f))
for broken in (False, True):
    name = 'uncached.xlsx' if broken else 'purchase.xlsx'
    with ZipFile(Path(sys.argv[1]) / name, 'w', ZIP_DEFLATED) as book:
        book.writestr('[Content_Types].xml', '''<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
        <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
        <Default Extension="xml" ContentType="application/xml"/>
        <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
        <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
        </Types>''')
        book.writestr('_rels/.rels', f'<Relationships xmlns="{pkg}"><Relationship Id="rId1" Type="{rel}/officeDocument" Target="xl/workbook.xml"/></Relationships>')
        book.writestr('xl/workbook.xml', f'<workbook xmlns="{ns}" xmlns:r="{rel}"><sheets><sheet name="采购明细" sheetId="1" r:id="rId1"/></sheets></workbook>')
        book.writestr('xl/_rels/workbook.xml.rels', f'<Relationships xmlns="{pkg}"><Relationship Id="rId1" Type="{rel}/worksheet" Target="worksheets/sheet1.xml"/></Relationships>')
        rows = []
        for i, row in enumerate(data, 1):
            cells = []
            for j, value in enumerate(row):
                addr = chr(65+j)+str(i)
                if addr == 'C2':
                    cache = '' if broken else '<v>150</v>'
                    cells.append(f'<c r="{addr}"><f>3*50</f>{cache}</c>')
                elif value.isdigit():
                    cells.append(f'<c r="{addr}"><v>{value}</v></c>')
                else:
                    cells.append(f'<c r="{addr}" t="inlineStr"><is><t>{escape(value)}</t></is></c>')
            rows.append(f'<row r="{i}">{"".join(cells)}</row>')
        book.writestr('xl/worksheets/sheet1.xml', f'<worksheet xmlns="{ns}"><cols><col min="1" max="8" width="18" customWidth="1"/></cols><sheetData>{"".join(rows)}</sheetData></worksheet>')
