import {strict as assert} from 'node:assert'
import {readFileSync} from 'node:fs'
import {unzipSync,zipSync} from 'fflate'
import {project} from './worker-core.mjs'

const bytes=readFileSync(process.argv[2])
const {raw}=await project(new File([bytes],'报告.mdocx'))
assert.equal(raw.blocks[0].text,'采购报告')
assert.equal(Object.keys(raw.assets).length,1)
const parts=unzipSync(bytes)
parts['document.md'][0]^=1
await assert.rejects(project(new File([zipSync(parts)],'篡改.mdocx')),/校验失败/)
await assert.rejects(project(new File(['x'.repeat(2000001)],'大.md')),/正文超过 2 MB/)
await assert.rejects(project(new File([new Uint8Array([255,254])],'坏.md')))
const image=Object.entries(parts).find(([name])=>name.startsWith('assets/'))[1]
const local=new File([image],'报价 图.png')
const nested=new File([image],local.name)
Object.defineProperty(nested,'webkitRelativePath',{value:'报告/附件/报价 图.png'})
const file=new File(['# 采购报告🙂\r\n\r\n![a](附件/报价%20图.png)\n\n![b](../报价%20图.png)\n\n![c](https://example.org/remote.png)'],'报告.md')
const incomplete=await project(file,[nested])
assert.equal(incomplete.raw.missing,2)
assert.deepEqual(incomplete.unresolved,['../报价%20图.png'])
const assigned=await project(file,[nested],new Map([[incomplete.unresolved[0],local]]))
assert.equal(assigned.raw.missing,1)
assert.equal(assigned.raw.blocks.filter(b=>b.kind==='img').length,2)
assert.equal(Object.keys(assigned.raw.assets).length,1)
assert.equal((await project(file,[nested,nested])).raw.missing,3)
const long=await project(new File(['# 标题🙂\n\n'+'段落 **1200** &amp; 中文。\n\n'.repeat(1000)],'长文.md'))
assert.equal(long.raw.blocks.length,1001)
assert.equal(long.raw.blocks.at(-1).text,'段落 1200 & 中文。')
console.log('PASS manifest, limits, nested/ambiguous paths, explicit mapping, remote exclusion, 1000 paragraphs')
