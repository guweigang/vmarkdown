// These instructions are supplied to the model at selection time. No intent
// matching runs on the host. The second pass only receives the chosen grant.
const text = description => ({type:'string',maxLength:120,description})
const operation = {type:'string',enum:['list','count'],description:'list = return the actual items, including all or filtered results. count = only the number, when explicitly requested.'}
const analysis = {type:'string',enum:['list','count','analyze'],description:'list 返回每项明细（默认），count 只返回数量，analyze 按相关性取证并解释。'}
const section = text('Exact section title without #. Empty for the whole document.')
const keyword = text('Literal substring, empty unless the user explicitly asks for a text filter.')
const query = text('Search terms copied from the request, without formatting instructions.')
import objectLabels from './object-kinds.json' with {type:'json'}
const kinds = Object.keys(objectLabels).filter(k=>!['heading','formula'].includes(k))
export const skills = [
  {
    instruction:'Inventory: enumerate or count ALL matching objects, never estimate from sample passages. For pictures use list_objects kind image. Level is a heading filter, not a chapter number.',
    tools:{
      list_headings:['Document structure and chapter titles only. Not output formatting.',{
        level:{type:'integer',minimum:0,maximum:6,description:'Exact heading level. 0 means all.'},
        operation:analysis,keyword,section,
      }],
      list_objects:['Inventory content by type and source location. Includes Markdown and HTML images, links, tables, table cells (cell), declared charts and bindings (chart), explicit paragraph styles (style), fenced code, math, footnotes, quotes, lists, tasks and paragraphs. For spreadsheet formulas use list_formulas and for headings use list_headings. No image recognition.',{
        kind:{type:'string',enum:kinds,description:kinds.map(k=>k+' = '+objectLabels[k]).join(', ')},state:{type:'string',enum:['all','open','done'],description:'Tasks only.'},operation,section,keyword,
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
    instruction:'Data: distinguish stored amounts from formula definitions. Use analyze_table for computations on tables and formula dependencies, check_consistency for auditing existing totals.',
    tools:{
      document_data:['Request interactive local data preview for current document. check linked changes, refresh existing link, compare another file without writing, change to a new source, generate a copy from current template. Never provide a path.',{operation:{type:'string',enum:['check','refresh','compare','change','generate'],description:'按来源与目标选择。generate 从当前模板另存新稿。compare 只比较另一份文件。check 只检查已绑定来源。更新现有报告时，指定要用的月份文件、报价单、Excel、CSV 或 JSON 表示需要选文件，用 change。refresh 仅限复用当前已连接文件，不会提示选择文件。'}},['operation']],
      analyze_table:['对表内、跨表的数据做任何推导或比较，如 A 比 B 高多少、相差多少、涨幅、均值、合计。Compute table totals, averages, differences, changes and ratios. Trace cell dependencies and explain how a formula value is derived. Select this tool alone even for missing fields.',{}],
      calculate:['Arithmetic on prose or supplied numbers only (never table data), difference, ratio, total, average or growth, including between chapters. Use question scope only when the user supplied all operands. For document requests use exact section titles when specified.',{scope:{type:'string',enum:['question','document']},section,compare:text('Second title if comparing two sections')},['scope']],
      read_table:['Only quote already written cell values verbatim. For any comparison between rows or tables use analyze_table instead.',{query}],
      list_formulas:['仅枚举表格公式和地址，追踪依赖用 analyze_table。默认 list 返回完整表达式及单元格值。文稿数学公式、LaTeX 表达式由 list_objects 的 math 提供。',{operation:analysis,keyword,section,query}],
      check_consistency:['Recalculate quotes and check amounts against contract terms.',{}],
    },
  },
  {
    instruction:'Review: only retrieve private reviews on explicit request. For writing, propose changes in the review workflow. Never apply edits.',
    tools:{
      read_reviews:['Find tracked changes or review comments. Scope is anchored review records.',{operation:analysis,keyword,section,query,kind:{type:'string',enum:['all','comment','replacement']},state:{type:'string',enum:['all','pending','accepted','rejected']}}],
      unsupported:['Use for unsupported requests including editing image pixels, visual recognition, external actions, executing scripts and changing files. Do not substitute an inventory.',{}],
      propose_changes:['计算并填入某个单元格、跨表回填、调整图表或修改原文都用此工具。Plan user-confirmed changes to numeric table cells, existing charts, prose or a combination. Includes calculating and writing back results, updating a sentence, changing a chart type/theme/series. Never applies automatically.',{}],
      suggest_edits:['Prepare reviewable text-only prose changes or proofreading suggestions.',{operation:{type:'string',enum:['rewrite','proofread']}},['operation']],
    },
  },
]
const definitions = Object.assign({},...skills.map(s=>s.tools))
export const tools = Object.entries(definitions).map(([name,[description,properties,required=[]]])=>({
  type:'function',function:{name,description,parameters:{type:'object',additionalProperties:false,properties,required}},
}))
export const instructions = [
  '涉及外部数据连接、文件比较、换源或模板填报时单独选择 document_data。更新文稿时先判断是否指明了输入文件，例如用某月的表格更新报告应选择 change 让用户选文件，不能假定已绑定该文件。明确要求复用现有连接或直接刷新时才选 refresh。以下编辑和计算规则仅适用于文稿内部。若要求改动文稿中的数值、某句正文、图表，或计算后写入文稿，单独使用 propose_changes，它会自行查表、核算并检查缺失字段。只要最终目标是提出改动，即使还不知道文稿中是否有数据，也直接调用 propose_changes，不能先选 list_objects 或 read_table。仅查询时使用下面的读取和计算工具。纯润色校对使用 suggest_edits。',
  '表格、单元格、供应商报价等数据的运算、比较、来源追溯和依赖分析统一调用 analyze_table，无需先读取。例如询问某供应商比另一家高多少，直接用 analyze_table 选两行并求差，read_table 只能复述原值。仅列出现有公式使用 list_formulas。问题自带全部数字或章节正文中的数字运算使用 calculate，分别选 question 或 document。核对已写合计是否正确才用 check_consistency。',
  '按用户请求的输出选择最少的工具调用。清单列举具体内容（operation=list），只有明确只需要数量时才用 count。每个对象只选其对应的工具。数学公式 math 与电子表格计算公式 list_formulas 独立。chart 已含图表的来源表、分类列和系列列，不必为绑定信息追加表格清单。代码示例和图表分开。只有用户要求多种不同的输出时才组合。',
  'Choose tools only for the CURRENT question. For multiple independent inventory requests, emit one tool call per requested list or count, in order (max 6). Only list_headings, list_objects, find_text and list_formulas may be combined. Never use kind all for a subset. For analysis, review, arithmetic or edits use a single tool. Never carry over a previous task or infer a filter from the document topic.',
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

// A batch grants no more than the union of its individually validated reads.
export function parseSelection(calls) {
  if (!Array.isArray(calls) || !calls.length) return {error:'unsupported'}
  if (calls.length > 6) return {error:'split'}
  const plan = calls.map(parseCall)
  if (plan.length === 1) return plan[0]
  const seen = new Set()
  for (const item of plan) {
    if (!['list_headings','list_objects','find_text','list_formulas'].includes(item.tool)
        || !['list','count'].includes(item.operation)) return {error:'split'}
    const key = JSON.stringify(item, Object.keys(item).sort())
    if (seen.has(key)) return {error:'split'}
    seen.add(key)
  }
  return {calls:plan}
}
