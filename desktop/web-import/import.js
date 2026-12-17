(() => {
  // Defuddle's Markdown converter detects DOMParser when its bundle loads.
  const page = JSON.parse(__vmd_input);
  const window = parseHTML(page.html);
  const document = window.document;
  const location = new URL(page.url);
  document.URL = page.url;
  document.styleSheets ??= [];
  document.implementation ??= {
    createHTMLDocument() {
      // Turndown's fallback fills an inert document via open/write/close.
      const temporary = new DOMParser().parseFromString('', 'text/html');
      temporary.open = temporary.close = () => {};
      temporary.write = html => {
        const parsed = new DOMParser().parseFromString(html, 'text/html');
        temporary.appendChild(temporary.importNode(parsed.documentElement, true));
      };
      return temporary;
    },
  };
  globalThis.getComputedStyle ??= () => ({ display: '' });
  Object.assign(globalThis, { window: globalThis, document, location, DOMParser: window.DOMParser,
    Node: window.Node, NodeFilter: window.NodeFilter, Element: window.Element,
    HTMLElement: window.HTMLElement, Text: window.Text, DocumentFragment: window.DocumentFragment });

  // The helper's stdout is reserved for its response.
  let conversionError = '';
  globalThis.console = {
    log() {}, info() {}, warn() {}, debug() {},
    error(message, detail) { conversionError = String(detail || message); },
  };

  function articleDocument() {
    if (location.hostname !== 'mp.weixin.qq.com') return document;
    const content = document.querySelector('#js_content');
    if (!content) return document;

    // WeChat serves the article alongside large script bundles and page chrome.
    // Pass its article subtree and metadata through the same Defuddle converter.
    const article = new DOMParser().parseFromString(
      '<html><head></head><body><article></article></body></html>', 'text/html');
    article.URL = page.url;
    for (const metadata of document.head.querySelectorAll('title, meta')) {
      article.head.appendChild(article.importNode(metadata, true));
    }
    article.querySelector('article').appendChild(article.importNode(content, true));
    return article;
  }

  globalThis.run = function () {
    const heading = document.querySelector('.weui-msg__title')?.textContent.trim();
    const message = document.querySelector('.weui-msg__desc')?.textContent || '';
    if (heading === '环境异常' && /完成验证后即可继续访问/.test(message)) {
      return { verification_required: true };
    }
    const article = new Defuddle(articleDocument(), { url: page.url, markdown: true }).parse();
    if (article.content?.startsWith('Partial conversion completed with errors.')) {
      throw new Error(conversionError || 'Defuddle could not convert this page to Markdown.');
    }
    if (!article.content?.trim()) throw new Error('No article text was found.');
    return { title: article.title || '', markdown: article.content };
  };
})();
