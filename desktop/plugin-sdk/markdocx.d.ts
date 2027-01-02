// MarkDocX Desktop plugin API v3. These declarations do not create runtime globals.
declare namespace MarkDocX {
  interface Span {
    /** Inclusive UTF-8 byte offset in the original document snapshot. */
    readonly start: number;
    /** Exclusive UTF-8 byte offset in the original document snapshot. */
    readonly end: number;
  }

  interface Selection extends Span {
    readonly text: string;
  }

  interface NodeAttributes {
    readonly [name: string]: unknown;
    readonly text?: string;
    readonly url?: string;
    readonly label?: string;
    readonly anchor?: string;
    readonly level?: number;
  }

  interface AstNode extends Span {
    readonly kind: string;
    readonly path: string;
    readonly depth: number;
    readonly attributes?: NodeAttributes;
  }

  interface AstQueries<Query extends string = string> {
    readonly version: 1;
    readonly queries: Readonly<Record<Query, readonly AstNode[]>>;
  }

  type ObjectKind = 'image' | 'link' | 'table' | 'code_block' | 'math' | 'footnote' | 'quote' | 'list' | 'task' | 'paragraph' | 'heading' | 'cell' | 'formula' | 'chart' | 'style';
  interface DocumentObject {
    /** ID is local to this snapshot. start is a UTF-8 byte offset, line starts at one. */
    readonly id: string;
    readonly kind: ObjectKind;
    readonly start: number;
    readonly line: number;
    readonly label: string;
    readonly level?: number;
    readonly table?: number;
    readonly address?: string;
    readonly value?: string;
    readonly formula?: string;
    readonly rows?: number;
    readonly columns?: number;
    readonly language?: string;
    readonly chart_type?: string;
    readonly table_name?: string;
    readonly category?: string;
    readonly series?: readonly string[];
    readonly theme?: string;
    readonly style_name?: string;
    readonly font?: string;
  }
  interface Context<Query extends string = string> {
    /** Requires document.objects and an explicit objectKinds list. */
    readonly objects?: { readonly version: 1; readonly items: readonly DocumentObject[] };
    readonly presentation?: { readonly kinds: readonly string[] };
    readonly snapshot: string;
    /** Present when the command declares document.text. */
    readonly source?: string;
    /** Present when the command declares document.selection. */
    readonly selection?: Selection | null;
    /** Present when the command declares markdown.ast. */
    readonly ast?: AstQueries<Query>;
  }

  /** Use for a command that always declares markdown.ast. */
  type AstContext<Query extends string = string> = Context<Query> & {
    readonly ast: AstQueries<Query>;
  };

  interface Edit extends Span {
    readonly text: string;
  }

  interface RenderPlan {
    readonly version: 1;
    readonly theme: 'midnight' | 'paper';
    readonly pages: readonly {layout: 'flow' | 'cover' | 'columns'; widgets?: readonly ('cards' | 'bars')[]}[];
  }
  type Result = { readonly snapshot: string; readonly dataRequest: 'check'|'refresh'|'compare'|'change'|'generate' } | { readonly snapshot: string; readonly slides: readonly number[]; readonly render?: RenderPlan } | { readonly message?: string } & (
    | { readonly snapshot?: string; readonly edits?: never }
    | { readonly snapshot: string; readonly edits: readonly Edit[] }
  );
}

// Use an interface so external editors can merge their own console declarations.
interface Console {
  log(...values: unknown[]): void;
  info(...values: unknown[]): void;
  warn(...values: unknown[]): void;
  error(...values: unknown[]): void;
}
declare var console: Console;

declare namespace MarkDocX {
  /** Immutable snapshot. Writes are queued as a single batch. */
  interface Range {
    /** Assign to queue a replacement. Reads still return the original text. */
    text: string;
    replaceAll(needle: string, replacement: string): number;
    /** Literal matches in this Markdown slice, including markup. */
    find(needle: string): Range[];
    replace(markdown: string): void;
    delete(): void;
    insertBefore(markdown: string): void;
    insertAfter(markdown: string): void;
    /** Requires review.write. */
    comment(message: string): void;
    /** Propose a replacement without editing the original. */
    suggest(markdown: string): void;
  }
  interface Heading extends Range {
    readonly canSetLevel: boolean;
    level: number;
    readonly label: string;
    /** Change only the leading markers of an ATX heading. */
    setLevel(level: number): void;
  }
  interface Link extends Range { readonly url: string }
  interface Image extends Link { readonly alt: string }
  interface CodeBlock extends Range { readonly language: string }
  interface Table {
    readonly rows: readonly (readonly Range[])[];
    /** One-based. The header is row 1. */
    cell(row: number, column: number): Range;
  }
  interface Document {
    readonly text: string;
    readonly range: Range;
    /** Replace literal matches in text nodes and return the count. */
    replaceAll(needle: string, replacement: string): number;
    readonly paragraphs: readonly Range[];
    readonly headings: readonly Heading[];
    readonly tables: readonly Table[];
    readonly images: readonly Image[];
    readonly links: readonly Link[];
    readonly codeBlocks: readonly CodeBlock[];
    /** Literal matches inside text nodes. Skips code and link destinations. */
    find(needle: string): Range[];
  }
  /** Entry point for commands declaring macro: true. */
  interface Macro {
    /** Exclusive document.data capability. Request one local interactive preview. */
    readonly data: {request(operation: 'check'|'refresh'|'compare'|'change'|'generate'): void};
    /** Run-only answers from the visual macro form. */
    readonly inputs: Readonly<Record<string, string>>;
    readonly command: string;
    /** Requires document.text. */
    readonly document: Document;
    /** Null without document.selection or when no selection is available. */
    readonly selection: Range | null;
  }
}

/** Available only in dedicated blocks plugins. No document or write capabilities. */
declare namespace markdown {
  interface BlockInput { readonly name: string; readonly content: string; readonly bindings?: {
    readonly cells: Readonly<Record<string, { readonly value: string; readonly formula: string }>>
    readonly tables: Readonly<Record<string, { readonly rows: readonly (readonly string[])[]; readonly formulas: Readonly<Record<string,string>> }>>
    readonly vars: Readonly<Record<string,string>>
  } }
  interface Callout { type: 'callout'; tone: 'info' | 'warning' | 'danger'; title: string; text: string }
  interface MultiChartSpec {
    version: 2
    type: 'dual' | 'combo' | 'grouped' | 'lines' | 'percent'
    theme?: 'ocean' | 'sun' | 'forest'
    title: string
    source: string
    table: {readonly rows: readonly (readonly string[])[]}
    x: string
    series: readonly [string,string]
  }
  interface ChartSpec {
    version?: 1
    type: 'column' | 'bar' | 'line' | 'area' | 'pie' | 'donut' | 'scatter'
    title: string
    points?: readonly (Datum & {x?: number})[]
    source?: string
    table?: { readonly rows: readonly (readonly string[])[] }
    x?: string
    y?: string
  }
  interface Datum {source?: string; label: string; value: number | string}
  interface Component {readonly kind: 'row' | 'stack' | 'title' | 'text' | 'metric' | 'chart' | 'bars' | 'columns'}
  const ui: {
    stack(...children: Component[]): Component
    row(...children: Component[]): Component
    title(label: string): Component
    text(label: string): Component
    metric(label: string, value: number | string, source?: string): Component
    chart(spec: ChartSpec | MultiChartSpec): Component
    bars(title: string, points: readonly Datum[]): Component
    columns(title: string, points: readonly Datum[]): Component
  }
  function registerBlock<T>(name: string, hooks: {
    parse(input: BlockInput): T
    render(value: T): Callout | Component
  }): void
}
