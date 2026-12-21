import { Marked } from 'marked';
import markedKatex from 'marked-katex-extension';
import markedFootnote from 'marked-footnote';
import { markedHighlight } from 'marked-highlight';
import hljs from 'highlight.js/lib/common';

// Tags and attributes emitted by the Markdown features plus KaTeX's HTML
// output. This parser supports a full Markdown document, including images and
// GFM task-list checkboxes. Raw HTML is restricted to this allowlist.
export const MARKDOWN_ALLOWED_TAGS = [
  'p', 'br', 'hr', 'strong', 'em', 'del', 's', 'blockquote',
  'ul', 'ol', 'li', 'code', 'pre', 'a',
  'img', 'input',
  'h1', 'h2', 'h3', 'h4', 'h5', 'h6',
  'table', 'thead', 'tbody', 'tr', 'th', 'td',
  'span', 'section', 'sup', 'sub',
  'math', 'semantics', 'mrow', 'mi', 'mn', 'mo', 'mtext', 'mspace',
  'mfrac', 'msup', 'msub', 'msubsup', 'mtable', 'mtr', 'mtd',
  'mover', 'munder', 'munderover', 'msqrt', 'mroot', 'mpadded',
  'menclose', 'mstyle', 'mglyph', 'annotation',
];

export const MARKDOWN_ALLOWED_ATTRS = [
  'href', 'title', 'target', 'rel', 'class', 'id',
  'src', 'alt', 'width', 'height', 'loading', 'decoding',
  'type', 'checked', 'disabled',
  'aria-hidden', 'aria-label', 'aria-describedby',
  'data-footnote-ref', 'data-footnote-backref', 'data-footnotes',
  'style', 'xmlns', 'display', 'encoding', 'align', 'start',
];

const ALERT_LABELS = {
  note: 'Note',
  tip: 'Tip',
  important: 'Important',
  warning: 'Warning',
  caution: 'Caution',
};
const ALERT_KINDS = Object.keys(ALERT_LABELS).join('|');
const ALERT_START = new RegExp(`^\\[!(?:${ALERT_KINDS})\\](?:\\r?\\n|$)`, 'i');
const ALERT_HTML_START = new RegExp(`^<p>\\s*\\[!(?:${ALERT_KINDS})\\]\\s*(?:<br\\s*\\/?>\\s*)?`, 'i');

function escapeHtml(value) {
  return String(value ?? '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}

/** Add the blank line CommonMark expects before block math / footnote defs. */
function normalizeBlockSpacing(markdown) {
  const lines = String(markdown ?? '').split('\n');
  const out = [];
  let inDisplayMath = false;
  for (const line of lines) {
    const mathFence = /^\s*\$\$\s*$/.test(line);
    if (mathFence) {
      if (!inDisplayMath && out.length && out[out.length - 1].trim() !== '') out.push('');
      inDisplayMath = !inDisplayMath;
    } else if (!inDisplayMath && /^\s{0,3}\[\^[^\]]+\]:/.test(line)
      && out.length && out[out.length - 1].trim() !== '') {
      out.push('');
    }
    out.push(line);
  }
  return out.join('\n');
}

/**
 * Build one marked instance with the same extensions used for saved replies
 * and live streaming. A per-message footnote prefix prevents duplicate IDs
 * when two assistant messages both contain footnotes.
 */
export function createMarkdownParser({ footnotePrefix = 'fn-' } = {}) {
  const md = new Marked({ gfm: true, breaks: true });

  md.use({ hooks: { preprocess: normalizeBlockSpacing } });
  md.use(markedKatex({ throwOnError: false }));
  md.use(markedFootnote({
    prefixId: footnotePrefix,
    description: 'Footnotes',
    headingClass: 'md-sr-only',
    backRefLabel: 'Back to reference {0}',
  }));
  md.use(markedHighlight({
    langPrefix: 'hljs language-',
    highlight(code, lang) {
      const language = String(lang || '').trim().split(/\s+/)[0];
      if (language.toLowerCase() === 'mermaid') return code;
      if (language && hljs.getLanguage(language)) {
        return hljs.highlight(code, { language, ignoreIllegals: true }).value;
      }
      return escapeHtml(code);
    },
  }));
  md.use({
    renderer: {
      code(token) {
        const language = String(token.lang || '').trim().split(/\s+/)[0].toLowerCase();
        if (language === 'mermaid') return `<pre class="mermaid">${escapeHtml(token.text)}</pre>\n`;
        return false;
      },
      blockquote(token) {
        if (!ALERT_START.test(String(token.text || '').trimStart())) return false;
        const match = new RegExp(`^\\s*\\[!(${ALERT_KINDS})\\]`, 'i').exec(String(token.text || '').trimStart());
        if (!match) return false;
        const kind = match[1].toLowerCase();
        let inner = this.parser.parse(token.tokens);
        inner = inner.replace(ALERT_HTML_START, '<p>');
        inner = inner.replace(/^<p>\s*<\/p>\s*/, '');
        return `<blockquote class="markdown-alert markdown-alert-${kind}">\n<p class="markdown-alert-title">${ALERT_LABELS[kind]}</p>\n${inner}</blockquote>\n`;
      },
    },
  });

  return md;
}
