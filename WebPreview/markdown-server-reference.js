import sanitizeHtml from 'sanitize-html';
import { createMarkdownParser, MARKDOWN_ALLOWED_TAGS, MARKDOWN_ALLOWED_ATTRS } from './markdown-parser.js';

const LENGTH = /^-?(?:\d+(?:\.\d+)?|\.\d+)(?:em|ex|ch|rem|px|%|pt|pc|in|cm|mm)?$/;
const COLOR = /^(?:#[0-9a-f]{3,8}|[a-z]+|rgba?\([^)]*\))$/i;

// KaTeX positions its HTML spans with these numeric values. Anything outside
// this property/value allowlist is discarded by sanitize-html.
const KATEX_STYLES = {
  height: [LENGTH], width: [LENGTH], 'min-width': [LENGTH], 'max-width': [LENGTH],
  top: [LENGTH], bottom: [LENGTH], left: [LENGTH], right: [LENGTH],
  'margin-left': [LENGTH], 'margin-right': [LENGTH], 'margin-top': [LENGTH], 'margin-bottom': [LENGTH],
  'padding-left': [LENGTH], 'padding-right': [LENGTH], 'padding-top': [LENGTH], 'padding-bottom': [LENGTH],
  'border-left-width': [LENGTH], 'border-right-width': [LENGTH], 'border-top-width': [LENGTH], 'border-bottom-width': [LENGTH],
  'vertical-align': [LENGTH], 'font-size': [LENGTH], 'line-height': [LENGTH, /^normal$/],
  position: [/^(?:relative|absolute)$/],
  color: [COLOR], 'background-color': [COLOR],
  'border-color': [COLOR], 'border-top-color': [COLOR], 'border-right-color': [COLOR], 'border-bottom-color': [COLOR], 'border-left-color': [COLOR],
  'border-style': [/^(?:solid|dashed|dotted|none)$/],
};

/**
 * Render model Markdown for the chat transcript. Raw HTML emitted by the model
 * (or by a malicious upstream) is sanitized: only formatting tags survive, and
 * links may use only http(s)/mailto (no javascript:, data:, etc.).
 * @param {string} source Markdown text.
 * @param {{footnotePrefix?: string}} [options]
 * @returns {string} Safe HTML.
 */
export function renderMarkdown(source, { footnotePrefix = 'fn-' } = {}) {
  const text = String(source ?? '');
  if (!text) return '';
  const raw = createMarkdownParser({ footnotePrefix }).parse(text);
  return sanitizeHtml(raw, {
    allowedTags: MARKDOWN_ALLOWED_TAGS,
    allowedAttributes: { '*': MARKDOWN_ALLOWED_ATTRS },
    allowedStyles: { '*': KATEX_STYLES },
    allowedSchemes: ['http', 'https', 'mailto'],
    allowProtocolRelative: false,
    transformTags: {
      a: (tagName, attribs) => {
        const external = typeof attribs.href === 'string' && /^https?:/i.test(attribs.href);
        return {
          tagName,
          attribs: {
            ...attribs,
            ...(external ? { target: '_blank', rel: 'noopener noreferrer nofollow' } : {}),
          },
        };
      },
    },
  });
}
