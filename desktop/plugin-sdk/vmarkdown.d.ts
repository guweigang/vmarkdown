// VMarkdown Desktop plugin API v3. These declarations do not create runtime globals.
declare namespace VMarkdown {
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

  interface Context<Query extends string = string> {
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

  type Result = { readonly message?: string } & (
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

declare namespace VMarkdown {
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
    /** Run-only answers from the visual macro form. */
    readonly inputs: Readonly<Record<string, string>>;
    readonly command: string;
    /** Requires document.text. */
    readonly document: Document;
    /** Null without document.selection or when no selection is available. */
    readonly selection: Range | null;
  }
}
