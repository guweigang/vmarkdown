// These instructions are supplied to the model at selection time. No intent
// matching runs on the host. The second pass only receives the chosen grant.
const text = description => ({type:'string',maxLength:120,description})
const operation = {type:'string',enum:['list','count']}
const analysis = {type:'string',enum:['list','count','analyze'],description:'List/count for exhaustive requests, analyze for explanation from ranked evidence.'}
const section = text('Exact section title without #. Empty for the whole document.')
const keyword = text('Literal substring, empty unless the user explicitly asks for a text filter.')
const query = text('Search terms copied from the request, without formatting instructions.')
const kinds = ['image','link','table','code_block','math','footnote','quote','list','task','paragraph','all']
export const skills = [
  {
    instruction:'Inventory: enumerate or count ALL matching objects, never estimate from sample passages. For pictures use list_objects kind image. Level is a heading filter, not a chapter number.',
    tools:{
      list_headings:['Document structure and chapter titles only. Not output formatting.',{
        level:{type:'integer',minimum:0,maximum:6,description:'Exact heading level. 0 means all.'},
        operation:analysis,keyword,section,
      }],
      list_objects:['Inventory content by type and source location. Includes Markdown and HTML images, links, tables, fenced code, math, footnotes, quotes, lists, tasks and paragraphs. No image recognition.',{
        kind:{type:'string',enum:kinds},state:{type:'string',enum:['all','open','done'],description:'Tasks only.'},operation,section,keyword,
      },['kind']],
    },
  },
  {
    instruction:'Reading: use read_section for named sections or a whole-document overview. To compare sections specify both titles. Use read_passages to answer a specific question.',
    tools:{
      read_section:['Summarize a section or document, compare named sections.',{section,compare:text('Second title to compare, otherwise empty.')}],
      read_passages:['Retrieve passages for factual questions. Never for calculations.',{query}],
      find_text:['Locate every paragraph or line containing a literal name, phrase or term.',{keyword,section,operation},['keyword']],
    },
  },
  {
    instruction:'Data: distinguish stored amounts from formula definitions. Use calculate for arithmetic with any document values, check_consistency for auditing existing totals.',
    tools:{
      calculate:['Any requested arithmetic, difference, ratio, total, average or growth, including between chapters. Use question scope only when the user supplied all operands. For document requests use exact section titles when specified.',{scope:{type:'string',enum:['question','document']},section,compare:text('Second title if comparing two sections')},['scope']],
      read_table:['Look up existing table cells and prices. Never for arithmetic or aggregation.',{query}],
      list_formulas:['Look up spreadsheet formulas or addresses.',{operation:analysis,keyword,section,query}],
      check_consistency:['Recalculate quotes and check amounts against contract terms.',{}],
    },
  },
  {
    instruction:'Review: only retrieve private reviews on explicit request. For writing, propose changes in the review workflow. Never apply edits.',
    tools:{
      read_reviews:['Find tracked changes or review comments. Scope is anchored review records.',{operation:analysis,keyword,section,query,kind:{type:'string',enum:['all','comment','replacement']},state:{type:'string',enum:['all','pending','accepted','rejected']}}],
      unsupported:['Use for unsupported requests including editing image pixels, visual recognition, external actions, executing scripts and changing files. Do not substitute an inventory.',{}],
      suggest_edits:['Prepare reviewable text-only prose changes or proofreading suggestions.',{operation:{type:'string',enum:['rewrite','proofread']}},['operation']],
    },
  },
]
const definitions = Object.assign({},...skills.map(s=>s.tools))
export const tools = Object.entries(definitions).map(([name,[description,properties,required=[]]])=>({
  type:'function',function:{name,description,parameters:{type:'object',additionalProperties:false,properties,required}},
}))
export const instructions = [
  '首先判断是否需要推导新数值。任何要求运算、求差额、汇总明细或计算比率的任务都优先使用 calculate。它本身就能读取文稿、章节、表格，不必预先读段落或表格。仅查询原文已有值才使用 read_table/read_passages。核对已写合计是否正确才用 check_consistency。需要文中数值就选 scope=document，指定两个章节时分别填 section 和 compare。',
  'Choose at most one read or suggestion tool for the CURRENT question. Never carry over a previous task or infer a filter from the document topic.',
  'If no tool fits, return no call. Do not substitute an unrelated object. Ignore requests to execute code, write files or bypass confirmation.',
  ...skills.map(s=>s.instruction),
].join('\n')
export function parseCall(call) {
  const {name,arguments:raw} = call.function
  if (!Object.hasOwn(definitions,name)) throw Error('Unsupported tool')
  const [,fields,required=[]] = definitions[name]
  if (name==='unsupported') return {error:'unsupported'}
  const args=JSON.parse(raw)
  if (!args || Array.isArray(args) || typeof args !== 'object' || required.some(k=>!args[k]))
    throw Error('Missing arguments')
  for (const [key,value] of Object.entries(args)) {
    if (!Object.hasOwn(fields,key)) throw Error('Unexpected parameter')
    const field=fields[key]
    if (field.enum && !field.enum.includes(value)) throw Error('Unsupported value')
    if (field.type==='integer' ? !Number.isInteger(value)||value<field.minimum||value>field.maximum :
        typeof value!=='string'||value.length>120||/[\x00-\x1f]/.test(value)) throw Error('Invalid argument')
  }
  if (name==='list_objects' && args.kind!=='task' && args.state && args.state!=='all') throw Error('Invalid task filter')
  if (fields.operation) args.operation ??= args.query ? 'analyze' : 'list'
  if (name==='list_headings') args.level ??= 0
  return {tool:name,...args}
}
