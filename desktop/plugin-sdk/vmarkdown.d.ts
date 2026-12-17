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
